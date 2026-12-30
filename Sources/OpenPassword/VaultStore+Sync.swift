import Foundation
import CryptoKit

/// Folder sync between Macs (for example through iCloud Drive or Dropbox).
/// The sync folder holds the same encrypted vault file and sealed attachment files as the
/// data folder. Nothing in it is readable without the master password and Secret Key.
///
/// Merge rules:
/// - Items: the copy with the newer `updatedAt` wins (equal: higher `version`). Items deleted
///   for good leave a tombstone, so another Mac does not bring them back.
/// - Vaults and folders: union by ID. A vault key comes from the side with the newer key epoch.
/// - Agent tokens, rules, leases, settings and the activity log stay on each Mac.
/// - If the other Mac changed the master password or rotated keys, this Mac adopts the newer
///   keys at the next unlock with the (new) master password.
extension VaultStore {
    private static let syncFolderDefaultsPrefix = "OpenPassword.syncFolder."
    private static let syncSeenDefaultsPrefix = "OpenPassword.syncSeen."

    enum SyncError: LocalizedError {
        case notUnlocked, otherVault, keysChanged, unreadable, travelMode, unverifiedKeys, folderUnavailable
        var errorDescription: String? {
            switch self {
            case .notUnlocked: return "Unlock the vault to sync."
            case .otherVault: return "The sync folder holds a different vault."
            case .keysChanged: return "The master password changed on another Mac. Lock and unlock with the new master password to continue syncing."
            case .unreadable: return "The vault file in the sync folder could not be read."
            case .travelMode: return "Sync is paused while Travel Mode is on."
            case .folderUnavailable: return "The sync folder's drive could not be identified, so nothing was written."
            case .unverifiedKeys: return "The synced copy has a key change that could not be checked. Sync is paused; nothing was changed."
            }
        }
    }

    /// Per Mac and per data folder, so two data folders on one Mac do not share sync state.
    private func syncKey(_ prefix: String, vault: String? = nil) -> String { prefix + (vault ?? vaultID) + "|" + dataDir.path }

    /// The sync folder is a setting of this Mac (UserDefaults), not of the vault.
    var syncFolderURL: URL? {
        guard !vaultID.isEmpty, let path = UserDefaults.standard.string(forKey: syncKey(Self.syncFolderDefaultsPrefix)) else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    var syncVaultURL: URL? { syncFolderURL?.appendingPathComponent("vault.opv") }

    private var syncSeenHash: String? {
        get { UserDefaults.standard.string(forKey: syncKey(Self.syncSeenDefaultsPrefix)) }
        set { UserDefaults.standard.set(newValue, forKey: syncKey(Self.syncSeenDefaultsPrefix)) }
    }

    /// Suggested folder: iCloud Drive when it is turned on.
    static var suggestedSyncFolder: URL? {
        let cloud = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        guard FileManager.default.fileExists(atPath: cloud.path) else { return nil }
        return cloud.appendingPathComponent("OpenPassword", isDirectory: true)
    }

    /// Turns sync on for this Mac. Merges with a vault that is already in the folder.
    func enableSync(folder: URL) throws {
        guard isUnlocked else { throw SyncError.notUnlocked }
        guard state?.travelMode == nil else { throw SyncError.travelMode }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let remote = folder.appendingPathComponent("vault.opv")
        if FileManager.default.fileExists(atPath: remote.path) {
            let envelope = try Self.readEnvelope(at: remote)
            guard envelope.vaultID == vaultID else { throw SyncError.otherVault }
        }
        UserDefaults.standard.set(folder.path, forKey: syncKey(Self.syncFolderDefaultsPrefix))
        rememberSyncFolder(folder)
        syncSeenHash = nil
        syncStatus = "Connecting"
        try syncNow()
        addAudit(.settingsChanged, title: "Turned on sync", detail: folder.lastPathComponent)
        persist()
    }

    /// Every folder this vault was ever synced to on this Mac. Travel Mode checks each one for a
    /// leftover copy. An entry goes away only when its copy is confirmed gone.
    var knownSyncFolders: [URL] {
        var paths = UserDefaults.standard.stringArray(forKey: syncKey("OpenPassword.syncFolders.")) ?? []
        // Value from an earlier build that kept only the last folder.
        if let legacy = UserDefaults.standard.string(forKey: syncKey("OpenPassword.lastSyncFolder.")), !paths.contains(legacy) { paths.append(legacy) }
        if let current = syncFolderURL?.path, !paths.contains(current) { paths.append(current) }
        return paths.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    func rememberSyncFolder(_ folder: URL, vault: String? = nil) {
        let key = syncKey("OpenPassword.syncFolders.", vault: vault)
        var list = UserDefaults.standard.stringArray(forKey: key) ?? []
        if !list.contains(folder.path) { list.append(folder.path) }
        UserDefaults.standard.set(list, forKey: key)
        // Remember which volume the folder was on, so a different drive at the same path
        // cannot confirm that the copy is gone.
        if !Self.recordSyncVolume(folder) {
            // The drive is not known: mark it so Travel Mode treats the folder as unknown.
            var volumes = UserDefaults.standard.dictionary(forKey: Self.syncVolumesKey) ?? [:]
            var list = Self.syncVolumes(forPath: folder.standardizedFileURL.path) ?? []
            if !list.contains("unreadable") { list.append("unreadable") }
            volumes[folder.standardizedFileURL.path] = list
            UserDefaults.standard.set(volumes, forKey: Self.syncVolumesKey)
        }
    }

    /// Adds the folder's current volume to its list. False when the volume is not known.
    @discardableResult
    static func recordSyncVolume(_ folder: URL) -> Bool {
        guard let uuid = volumeUUID(of: folder) else { return false }
        var volumes = UserDefaults.standard.dictionary(forKey: syncVolumesKey) ?? [:]
        var list = syncVolumes(forPath: folder.standardizedFileURL.path) ?? []
        if !list.contains(uuid) { list.append(uuid) }
        volumes[folder.standardizedFileURL.path] = list
        UserDefaults.standard.set(volumes, forKey: syncVolumesKey)
        return true
    }

    /// Recorded volumes for a path: nil when none, [] never. A value in an unknown format
    /// returns ["unreadable"], which matches no volume and so keeps the state unknown.
    static func syncVolumes(forPath path: String) -> [String]? {
        guard let raw = UserDefaults.standard.dictionary(forKey: syncVolumesKey)?[path] else { return nil }
        if let list = raw as? [String], !list.isEmpty { return list }
        if let single = raw as? String { return [single] }
        return ["unreadable"]
    }

    static let syncVolumesKey = "OpenPassword.syncFolderVolumes"

    /// The volume of an existing path, or nil. Never climbs to a parent: a missing mount
    /// point would otherwise report the boot volume.
    static func volumeUUID(of url: URL) -> String? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString
    }

    /// The path with symlinks resolved on its deepest existing ancestor.
    static func canonicalPath(_ url: URL) -> String {
        var probe = url.standardizedFileURL
        var missing: [String] = []
        while !FileManager.default.fileExists(atPath: probe.path), probe.pathComponents.count > 1 {
            missing.insert(probe.lastPathComponent, at: 0)
            probe.deleteLastPathComponent()
        }
        var resolved = probe.resolvingSymlinksInPath()
        for part in missing { resolved.appendPathComponent(part) }
        return resolved.standardizedFileURL.path
    }

    func forgetSyncFolder(_ folder: URL) {
        if UserDefaults.standard.string(forKey: syncKey("OpenPassword.lastSyncFolder.")) == folder.path {
            UserDefaults.standard.removeObject(forKey: syncKey("OpenPassword.lastSyncFolder."))
        }
        let key = syncKey("OpenPassword.syncFolders.")
        UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: key) ?? []).filter { $0 != folder.path }, forKey: key)
    }

    func disableSync() {
        guard !vaultID.isEmpty else { return }
        if let folder = syncFolderURL { rememberSyncFolder(folder) }
        UserDefaults.standard.removeObject(forKey: syncKey(Self.syncFolderDefaultsPrefix))
        UserDefaults.standard.removeObject(forKey: syncKey(Self.syncSeenDefaultsPrefix))
        syncStatus = ""
        syncError = nil
        addAudit(.settingsChanged, title: "Turned off sync", detail: "The copy in the sync folder stays")
        persist()
    }

    /// Called after every local save. Pushes shortly after, so a burst of edits is one write.
    func scheduleSyncPush() {
        guard syncFolderURL != nil, isUnlocked, !isSyncing, state?.travelMode == nil else { return }
        syncPushTask?.cancel()
        syncPushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, !Task.isCancelled else { return }
            try? self.syncNow()
        }
    }

    /// Polls the sync folder for changes from other Macs.
    func startSyncWatcher() {
        syncWatchTimer?.invalidate()
        syncWatchTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isUnlocked, let url = self.syncVaultURL,
                      let data = try? Data(contentsOf: url), VaultCrypto.sha256Hex(data: data) != self.syncSeenHash else { return }
                try? self.syncNow()
            }
        }
    }

    /// Merges the folder copy into this Mac, saves, and writes the merged vault back.
    func syncNow() throws {
        guard isUnlocked, let folder = syncFolderURL, let remoteURL = syncVaultURL else { throw SyncError.notUnlocked }
        guard state?.travelMode == nil else { throw SyncError.travelMode }
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            if let data = try? Data(contentsOf: remoteURL) {
                let hash = VaultCrypto.sha256Hex(data: data)
                if hash != syncSeenHash {
                    guard let envelope = try? JSONDecoder().decode(VaultEnvelope.self, from: data) else { throw SyncError.unreadable }
                    guard envelope.vaultID == vaultID else { throw SyncError.otherVault }
                    try merge(remote: envelope, folder: folder)
                }
            }
            persist()
            try pushToFolder(folder)
            syncError = nil
            syncStatus = "Up to date"
            lastSyncedAt = Date()
        } catch {
            syncError = error.localizedDescription
            syncStatus = "Paused"
            throw error
        }
    }

    /// After an unlock with the master password: adopt newer keys from the folder, then sync.
    func syncAfterUnlock(password: String?, secretKey: String?) {
        guard isUnlocked, let remoteURL = syncVaultURL, let envelope = try? Self.readEnvelope(at: remoteURL), envelope.vaultID == vaultID else {
            if syncFolderURL != nil { try? syncNow() }
            startSyncWatcher()
            return
        }
        if let rootKey, (try? VaultCrypto.openMeta(envelope.meta, rootKey: rootKey, header: VaultCrypto.headerString(envelope))) == nil,
           let password, let secretKey, let salt = Data(base64Encoded: envelope.salt),
           let masterKey = try? VaultCrypto.deriveMasterKey(password: password, salt: salt, iterations: envelope.iterations, secretKey: secretKey, vaultID: vaultID),
           let remoteRoot = try? VaultCrypto.unwrapRootKey(envelope.wrappedRoot, masterKey: masterKey, header: VaultCrypto.headerString(envelope)),
           let meta = try? VaultCrypto.openMeta(envelope.meta, rootKey: remoteRoot, header: VaultCrypto.headerString(envelope)),
           meta.state.wrapDigest == Self.wrapDigest(wrappedRoot: envelope.wrappedRoot, recovery: envelope.recovery),
           (meta.state.keyEpoch ?? 0) > (state?.keyEpoch ?? 0) {
            // The other Mac has newer keys (password change or key rotation): use them here too.
            // The merge below takes the new vault keys and the new wrapping.
            previousRootKeys = Array(([rootKey] + previousRootKeys).prefix(5))
            self.rootKey = remoteRoot
            sealedItemCache = [:]
            refreshBiometricRootCopy(remoteRoot)
            addAudit(.masterPasswordChanged, title: "Took new vault keys from another Mac", detail: "Through the sync folder")
        }
        try? syncNow()
        startSyncWatcher()
    }

    // MARK: - Merge

    private func merge(remote envelope: VaultEnvelope, folder: URL) throws {
        guard let rootKey, var current = state else { throw SyncError.notUnlocked }
        let header = VaultCrypto.headerString(envelope)
        // The folder copy may be written with the current root key, or with an older one by a
        // Mac that has not seen the latest rotation yet.
        guard let meta = try? VaultCrypto.openMeta(envelope.meta, rootKey: rootKey, header: header) else {
            if previousRootKeys.contains(where: { (try? VaultCrypto.openMeta(envelope.meta, rootKey: $0, header: header)) != nil }) {
                // An older copy, written by a Mac that had not seen the last key change yet.
                // A retired key is no authority: nothing is taken from it. The push that follows
                // replaces it with the current copy.
                addAudit(.settingsChanged, title: "Replaced an older synced copy", detail: "It was written with retired keys. Changes in it that this Mac did not have are not merged.")
                return
            }
            throw SyncError.keysChanged
        }
        var remoteKeys: [UUID: SymmetricKey] = [:]
        for (id, raw) in meta.vaultKeys {
            if let uuid = UUID(uuidString: id), let data = Data(base64Encoded: raw), data.count == 32 { remoteKeys[uuid] = SymmetricKey(data: data) }
        }
        let remoteNewer = (meta.state.keyEpoch ?? 0) > (current.keyEpoch ?? 0)
        let wrappingVerified = meta.state.wrapDigest != nil && meta.state.wrapDigest == Self.wrapDigest(wrappedRoot: envelope.wrappedRoot, recovery: envelope.recovery)
        if remoteNewer && !wrappingVerified { throw SyncError.unverifiedKeys }

        // Vaults, folders and their keys.
        for vault in meta.state.vaults where !current.vaults.contains(where: { $0.id == vault.id }) {
            current.vaults.append(vault)
        }
        for folderEntry in meta.state.folders where !current.folders.contains(where: { $0.id == folderEntry.id }) {
            current.folders.append(folderEntry)
        }
        for (id, key) in remoteKeys where vaultKeys[id] == nil || remoteNewer {
            vaultKeys[id] = key
        }

        // Tombstones from both sides.
        var stones = current.purgedItemIDs ?? [:]
        for (id, date) in meta.state.purgedItemIDs ?? [:] { stones[id] = max(stones[id] ?? date, date) }

        // Items.
        var byID: [UUID: Int] = [:]
        for (index, item) in current.items.enumerated() { byID[item.id] = index }
        var pulledFiles: [ItemAttachment] = []
        var changed = 0
        for (idString, entry) in envelope.items {
            guard let vaultUUID = UUID(uuidString: entry.vaultID), let key = remoteKeys[vaultUUID],
                  let remoteItem = try? VaultCrypto.openItem(entry, itemID: idString, vaultKey: key, header: header) else { continue }
            if let index = byID[remoteItem.id] {
                let local = current.items[index]
                let remoteWins = remoteItem.updatedAt > local.updatedAt || (remoteItem.updatedAt == local.updatedAt && remoteItem.version > local.version)
                if remoteWins && remoteItem != local {
                    current.items[index] = remoteItem
                    pulledFiles += remoteItem.attachments ?? []
                    changed += 1
                }
            } else {
                if let gone = stones[remoteItem.id.uuidString], gone >= remoteItem.updatedAt { continue }
                current.items.append(remoteItem)
                byID[remoteItem.id] = current.items.count - 1
                pulledFiles += remoteItem.attachments ?? []
                changed += 1
            }
        }
        // Remove items the other Mac deleted for good.
        let before = current.items.count
        current.items.removeAll { item in
            guard let gone = stones[item.id.uuidString] else { return false }
            return gone >= item.updatedAt
        }
        changed += before - current.items.count
        current.purgedItemIDs = stones.isEmpty ? nil : stones
        if remoteNewer, let remoteSalt = Data(base64Encoded: envelope.salt) {
            // Same root key, newer wrapping (master password changed on the other Mac, or a
            // new recovery code): take it, so the old password stops working here too and this
            // Mac does not push the old wrapping back.
            current.keyEpoch = meta.state.keyEpoch
            wrappedRoot = envelope.wrappedRoot
            wrappedRecovery = envelope.recovery
            saltData = remoteSalt
            iterations = envelope.iterations
            sealedItemCache = [:]
        }
        state = current

        // Files the merged items need but this Mac does not have yet.
        let remoteFiles = folder.appendingPathComponent("files", isDirectory: true)
        try? FileManager.default.createDirectory(at: attachmentsDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for attachment in pulledFiles {
            let local = attachmentURL(attachment.id)
            guard !FileManager.default.fileExists(atPath: local.path) else { continue }
            let source = remoteFiles.appendingPathComponent(local.lastPathComponent)
            if let data = try? Data(contentsOf: source) { try? writePrivate(data, to: local) }
        }
        if changed > 0 {
            addAudit(.importItems, title: "Synced \(changed) change\(changed == 1 ? "" : "s") from another Mac", detail: folder.lastPathComponent)
        }
    }

    private func pushToFolder(_ folder: URL) throws {
        let data = try Data(contentsOf: vaultFileURL)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Record this drive before a copy lands on it, so Travel Mode knows where copies are.
        guard Self.recordSyncVolume(folder) else { throw SyncError.folderUnavailable }
        let remoteFiles = folder.appendingPathComponent("files", isDirectory: true)
        try FileManager.default.createDirectory(at: remoteFiles, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var referenced = Set<String>()
        for item in state?.items ?? [] {
            for attachment in item.attachments ?? [] {
                let name = attachmentURL(attachment.id).lastPathComponent
                referenced.insert(name)
                let target = remoteFiles.appendingPathComponent(name)
                if !FileManager.default.fileExists(atPath: target.path), let bytes = try? Data(contentsOf: attachmentURL(attachment.id)) {
                    try writePrivate(bytes, to: target)
                }
            }
        }
        try writePrivate(data, to: folder.appendingPathComponent("vault.opv"))
        syncSeenHash = VaultCrypto.sha256Hex(data: data)
        // Sealed files no item refers to any more (removed on this or another Mac, already merged).
        if let names = try? FileManager.default.contentsOfDirectory(atPath: remoteFiles.path) {
            for name in names where name.hasSuffix(".opf") && !referenced.contains(name) {
                try? FileManager.default.removeItem(at: remoteFiles.appendingPathComponent(name))
            }
        }
    }

    /// Setup on a second Mac: copies the vault from a sync folder into the data folder.
    /// The lock screen then asks for the master password and the Secret Key.
    func adoptVault(fromSyncFolder folder: URL) throws {
        let remote = folder.appendingPathComponent("vault.opv")
        let envelope = try Self.readEnvelope(at: remote)
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try writePrivate(try Data(contentsOf: remote), to: vaultFileURL)
        let remoteFiles = folder.appendingPathComponent("files", isDirectory: true)
        if let names = try? FileManager.default.contentsOfDirectory(atPath: remoteFiles.path) {
            try FileManager.default.createDirectory(at: attachmentsDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            for name in names where name.hasSuffix(".opf") {
                if let bytes = try? Data(contentsOf: remoteFiles.appendingPathComponent(name)) { try? writePrivate(bytes, to: attachmentsDir.appendingPathComponent(name)) }
            }
        }
        reloadVaultHeader(envelope)
        UserDefaults.standard.set(true, forKey: Self.adoptedResetKey(dataDir))
        UserDefaults.standard.set(folder.path, forKey: syncKey(Self.syncFolderDefaultsPrefix, vault: envelope.vaultID))
        rememberSyncFolder(folder, vault: envelope.vaultID)
        // Not marked as seen: the first sync after unlock merges the folder copy.
    }
}
