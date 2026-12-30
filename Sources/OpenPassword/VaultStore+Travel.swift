import Foundation
import CryptoKit

/// Travel Mode: vaults that are not marked "safe for travel" leave this Mac.
/// They go into one encrypted archive file that the user stores somewhere else (a USB stick,
/// another computer). The archive opens only with a travel code that is shown once and never
/// stored on this Mac. Someone who makes you unlock the Mac at a border sees only the safe vaults.
struct TravelArchive: Codable {
    var format = "openpassword-travel"
    var version = 1
    var vaultID: String
    var archiveID: String
    var createdAt: Date
    var data: String
}

struct TravelPayload: Codable {
    var vaults: [Vault]
    var folders: [Folder]
    var items: [Item]
    var vaultKeys: [String: String]
    var files: [String: String]
    /// Activity, leases, breach results and generator history that name hidden items.
    var auditEvents: [AuditEvent]?
    var agentLeases: [AgentLease]?
    var breachMatches: [String: Int]?
    var generatorHistory: [GeneratedPasswordEntry]?
}

extension VaultStore {
    enum TravelError: LocalizedError {
        case syncCopy(String), syncUnreachable(String), syncOn, locked, badPassword, alreadyOn, notOn, nothingToHide, nothingStays, badCode, wrongArchive, writeFailed
        var errorDescription: String? {
            switch self {
            case .syncCopy(let path): return "A synced copy of this vault is still in \(path). Delete vault.opv there first, or Travel Mode would leave every vault on this Mac."
            case .syncUnreachable(let path): return "OpenPassword cannot check \(path) for a synced copy. Connect that drive or folder again, then try once more."
            case .syncOn: return "Turn off sync first. A synced copy on this Mac would still hold every vault."
            case .locked: return "Unlock the vault first."
            case .badPassword: return "The master password is not correct."
            case .alreadyOn: return "Travel Mode is already on."
            case .notOn: return "Travel Mode is not on."
            case .nothingToHide: return "All vaults are marked safe for travel, so nothing would leave this Mac."
            case .nothingStays: return "Mark at least one vault as safe for travel."
            case .badCode: return "The travel code is not correct."
            case .wrongArchive: return "This archive is from a different vault or an older trip."
            case .writeFailed: return "The archive could not be saved. Travel Mode stays off."
            }
        }
    }

    enum SyncCopyState { case present, absent, unknown }

    /// Present: a copy of this vault (or an iCloud placeholder) is there. Absent: confirmed
    /// gone. Unknown: the location cannot be read (for example a drive that is not connected).
    /// `rememberedPath` is the path as it was recorded (kept through symlinks). For a folder
    /// this vault synced to (`known`), absence counts only when every drive the folder was ever
    /// on is the one checked now.
    static func syncCopyState(folder: URL, vaultID: String, known: Bool = true, rememberedPath: String? = nil) -> SyncCopyState {
        let fm = FileManager.default
        let recordedPath = rememberedPath ?? folder.standardizedFileURL.path
        func absentIfSameVolume(_ checked: URL) -> SyncCopyState {
            guard let remembered = VaultStore.syncVolumes(forPath: recordedPath) else { return known ? .unknown : .absent }
            guard let current = VaultStore.volumeUUID(of: checked) else { return .unknown }
            return Set(remembered) == [current] ? .absent : .unknown
        }
        // A link whose target is gone (an unmounted drive, a moved folder) proves nothing.
        if let attributes = try? fm.attributesOfItem(atPath: folder.path), attributes[.type] as? FileAttributeType == .typeSymbolicLink {
            guard let target = try? folder.resolvingSymlinksInPath(), fm.fileExists(atPath: target.path), target.path != folder.path else { return .unknown }
            return syncCopyState(folder: target, vaultID: vaultID, known: known, rememberedPath: recordedPath)
        }
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: folder.path, isDirectory: &isDir) {
            guard isDir.boolValue, let names = try? fm.contentsOfDirectory(atPath: folder.path) else { return .unknown }
            if names.contains(".vault.opv.icloud") { return .present }
            guard names.contains("vault.opv") else { return absentIfSameVolume(folder) }
            guard let envelope = try? readEnvelope(at: folder.appendingPathComponent("vault.opv")) else { return .present }
            return envelope.vaultID == vaultID ? .present : absentIfSameVolume(folder)
        }
        // The folder is missing. Cloud folders can hide files that are not downloaded, so a
        // missing folder there proves nothing.
        let path = recordedPath
        let canonical = VaultStore.canonicalPath(folder)
        let home = URL(fileURLWithPath: fm.homeDirectoryForCurrentUser.path).resolvingSymlinksInPath().path
        let cloudRoots = [home + "/Library/CloudStorage", home + "/Library/Mobile Documents"]
        for candidate in [path, canonical] {
            let parts = URL(fileURLWithPath: candidate).pathComponents
            if cloudRoots.contains(where: { root in Array(parts.prefix(URL(fileURLWithPath: root).pathComponents.count)) == URL(fileURLWithPath: root).pathComponents }) { return .unknown }
            // A drive path whose mount point is missing tells nothing.
            if parts.count > 2, parts[1] == "Volumes" {
                let mount = "/Volumes/" + parts[2]
                guard fm.fileExists(atPath: mount),
                      let values = try? URL(fileURLWithPath: mount).resourceValues(forKeys: [.volumeIsRootFileSystemKey, .volumeURLKey]),
                      values.volume?.path == mount else { return .unknown }
            }
        }
        let parent = folder.deletingLastPathComponent()
        guard fm.fileExists(atPath: parent.path) else { return .unknown }
        // Absent only on the same drive(s) the folder was on when it was remembered.
        if !known, canonical.hasPrefix("/Volumes/") { return .unknown }
        return absentIfSameVolume(parent)
    }

    static func travelAAD(vaultID: String, archiveID: String) -> Data {
        Data("openpassword-travel-v1|\(vaultID)|\(archiveID)".utf8)
    }

    var travelModeState: TravelModeState? { state?.travelMode }

    func setVaultSafeForTravel(_ id: UUID, _ safe: Bool) {
        guard var current = state, travelModeState == nil, let index = current.vaults.firstIndex(where: { $0.id == id }) else { return }
        current.vaults[index].safeForTravel = safe ? true : nil
        state = current
        addAudit(.settingsChanged, title: safe ? "Marked \(current.vaults[index].name) safe for travel" : "Unmarked \(current.vaults[index].name) for travel")
        persist()
    }

    /// Writes the archive to `url`, checks that it opens, then removes the hidden vaults
    /// (items, folders, keys, files) from this Mac. Returns the travel code (shown once).
    func enableTravelMode(masterPassword: String, archiveURL url: URL) throws -> String {
        guard isUnlocked, var current = state else { throw TravelError.locked }
        guard current.travelMode == nil else { throw TravelError.alreadyOn }
        guard syncFolderURL == nil else { throw TravelError.syncOn }
        // Fail closed: a vault file (or an iCloud placeholder for one) that cannot be shown to
        // belong to another vault counts as a leftover copy.
        var confirmedGone: [URL] = []
        // The suggested iCloud folder counts only when it exists; a folder this vault never
        // used and that is not there holds no copy.
        let suggested = VaultStore.suggestedSyncFolder.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        let known = knownSyncFolders
        for folder in known + [suggested].compactMap({ $0 }).filter({ !known.contains($0) }) {
            switch Self.syncCopyState(folder: folder, vaultID: vaultID, known: known.contains(folder)) {
            case .present: throw TravelError.syncCopy(folder.path)
            case .unknown: throw TravelError.syncUnreachable(folder.path)
            case .absent: confirmedGone.append(folder)
            }
        }
        guard verifyMasterPassword(masterPassword) else { throw TravelError.badPassword }
        for folder in confirmedGone { forgetSyncFolder(folder) }
        let hidden = current.vaults.filter { $0.safeForTravel != true }
        guard !hidden.isEmpty else { throw TravelError.nothingToHide }
        guard hidden.count < current.vaults.count else { throw TravelError.nothingStays }
        let hiddenIDs = Set(hidden.map(\.id))
        let items = current.items.filter { hiddenIDs.contains($0.vaultID) }
        var files: [String: String] = [:]
        for item in items {
            for attachment in item.attachments ?? [] {
                if let bytes = try? Data(contentsOf: attachmentURL(attachment.id)) { files[attachment.id.uuidString] = bytes.base64EncodedString() }
            }
        }
        var keys: [String: String] = [:]
        for id in hiddenIDs { if let key = vaultKeys[id] { keys[id.uuidString] = VaultCrypto.keyBytes(key).base64EncodedString() } }
        let hiddenItemIDs = Set(items.map(\.id))
        let hiddenNames = (items.map(\.title) + hidden.map(\.name)).filter { $0.count >= 3 }
        func namesHidden(_ event: AuditEvent) -> Bool {
            if let v = event.vaultID, hiddenIDs.contains(v) { return true }
            if let i = event.itemID, hiddenItemIDs.contains(i) { return true }
            if (event.relatedItemIDs ?? []).contains(where: { hiddenItemIDs.contains($0) }) { return true }
            // Older entries without IDs can still name a hidden item or vault in their text.
            return hiddenNames.contains { event.title.contains($0) || event.detail.contains($0) }
        }
        let hiddenEvents = current.auditEvents.filter(namesHidden)
        var hiddenLeases = current.agentLeases.filter { lease in lease.itemIDs.contains { hiddenItemIDs.contains($0) } }
        for index in hiddenLeases.indices {
            hiddenLeases[index].secrets = [:]
            if hiddenLeases[index].revokedAt == nil { hiddenLeases[index].revokedAt = Date() }
        }
        let hiddenBreaches = current.breachMatches.filter { hiddenItemIDs.contains(UUID(uuidString: $0.key) ?? UUID()) }
        let payload = TravelPayload(vaults: hidden, folders: current.folders.filter { hiddenIDs.contains($0.vaultID) }, items: items, vaultKeys: keys, files: files,
                                    auditEvents: hiddenEvents, agentLeases: hiddenLeases, breachMatches: hiddenBreaches, generatorHistory: current.generatorHistory)
        let code = ShareCode.generate()
        let archiveID = UUID().uuidString.lowercased()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let sealed = try AES.GCM.seal(try encoder.encode(payload), using: code.key(shareID: archiveID), authenticating: Self.travelAAD(vaultID: vaultID, archiveID: archiveID))
        guard let combined = sealed.combined else { throw TravelError.writeFailed }
        let archive = TravelArchive(vaultID: vaultID, archiveID: archiveID, createdAt: Date(), data: combined.base64EncodedString())
        do {
            try? FileManager.default.removeItem(at: url)
            guard FileManager.default.createFile(atPath: url.path, contents: try encoder.encode(archive), attributes: [.posixPermissions: 0o600]) else { throw TravelError.writeFailed }
            // Read the archive back before anything is removed from the Mac.
            let check = try Self.openTravelArchive(Data(contentsOf: url), code: code.display(prefix: "T1"), vaultID: vaultID)
            guard check.items.count == items.count, check.files.count == files.count else { throw TravelError.writeFailed }
        } catch {
            throw TravelError.writeFailed
        }

        let rollback = (state: state, vaultKeys: vaultKeys)
        // Leases may hold secrets of hidden items: end them all.
        revokeAllLeasesInternal()
        current = state ?? current
        current.agentLeases.removeAll { lease in lease.itemIDs.contains { hiddenItemIDs.contains($0) } }
        current.auditEvents.removeAll(where: namesHidden)
        Self.rechain(&current.auditEvents)
        for key in hiddenBreaches.keys { current.breachMatches[key] = nil }
        current.generatorHistory = nil
        current.items.removeAll { hiddenIDs.contains($0.vaultID) }
        current.folders.removeAll { hiddenIDs.contains($0.vaultID) }
        current.vaults.removeAll { hiddenIDs.contains($0.id) }
        current.recentItemIDs.removeAll { id in items.contains { $0.id == id } }
        current.travelMode = TravelModeState(archiveID: archiveID, enabledAt: Date(), hiddenVaultNames: hidden.map(\.name), hiddenItemCount: items.count)
        state = current
        for id in hiddenIDs { vaultKeys[id] = nil }
        sealedItemCache = [:]
        addAudit(.settingsChanged, title: "Turned on Travel Mode", detail: "\(hidden.count) vault\(hidden.count == 1 ? "" : "s") and \(items.count) item\(items.count == 1 ? "" : "s") left this Mac")
        guard persist() else {
            state = rollback.state
            vaultKeys = rollback.vaultKeys
            sealedItemCache = [:]
            try? FileManager.default.removeItem(at: url)
            throw TravelError.writeFailed
        }
        deleteAttachmentFiles(of: items)
        return code.display(prefix: "T1")
    }

    static func openTravelArchive(_ data: Data, code: String, vaultID: String) throws -> TravelPayload {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let archive = try? decoder.decode(TravelArchive.self, from: data), archive.format == "openpassword-travel", archive.version == 1 else { throw TravelError.wrongArchive }
        guard archive.vaultID == vaultID, archive.archiveID.count <= 64 else { throw TravelError.wrongArchive }
        guard let travelCode = ShareCode(display: code, prefix: "T1") else { throw TravelError.badCode }
        guard let combined = Data(base64Encoded: archive.data), let box = try? AES.GCM.SealedBox(combined: combined),
              let plain = try? AES.GCM.open(box, using: travelCode.key(shareID: archive.archiveID), authenticating: travelAAD(vaultID: vaultID, archiveID: archive.archiveID)) else {
            throw TravelError.badCode
        }
        guard let payload = try? decoder.decode(TravelPayload.self, from: plain) else { throw TravelError.wrongArchive }
        return payload
    }

    /// Brings the hidden vaults back from the archive.
    func disableTravelMode(archiveData: Data, code: String) throws {
        guard isUnlocked, var current = state else { throw TravelError.locked }
        guard let travel = current.travelMode else { throw TravelError.notOn }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let archive = try? decoder.decode(TravelArchive.self, from: archiveData), archive.archiveID == travel.archiveID else { throw TravelError.wrongArchive }
        let payload: TravelPayload
        do {
            payload = try Self.openTravelArchive(archiveData, code: code, vaultID: vaultID)
        } catch {
            registerFailedUnlock()
            throw error
        }
        try FileManager.default.createDirectory(at: attachmentsDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for (id, base64) in payload.files {
            guard let uuid = UUID(uuidString: id), let bytes = Data(base64Encoded: base64) else { continue }
            try writePrivate(bytes, to: attachmentURL(uuid))
        }
        for (id, raw) in payload.vaultKeys {
            if let uuid = UUID(uuidString: id), let data = Data(base64Encoded: raw), data.count == 32 { vaultKeys[uuid] = VaultCrypto.arbitraryKey(data) }
        }
        for vault in payload.vaults where !current.vaults.contains(where: { $0.id == vault.id }) { current.vaults.append(vault) }
        for folder in payload.folders where !current.folders.contains(where: { $0.id == folder.id }) { current.folders.append(folder) }
        for item in payload.items where !current.items.contains(where: { $0.id == item.id }) { current.items.append(item) }
        for lease in payload.agentLeases ?? [] where !current.agentLeases.contains(where: { $0.id == lease.id }) { current.agentLeases.append(lease) }
        for (key, count) in payload.breachMatches ?? [:] { current.breachMatches[key] = count }
        if let history = payload.generatorHistory, !history.isEmpty {
            let known = Set((current.generatorHistory ?? []).map(\.id))
            current.generatorHistory = ((current.generatorHistory ?? []) + history.filter { !known.contains($0.id) }).sorted { $0.createdAt > $1.createdAt }
        }
        if let events = payload.auditEvents, !events.isEmpty {
            let known = Set(current.auditEvents.map(\.id))
            current.auditEvents = (current.auditEvents + events.filter { !known.contains($0.id) }).sorted { $0.date > $1.date }
            Self.rechain(&current.auditEvents)
        }
        current.travelMode = nil
        state = current
        sealedItemCache = [:]
        addAudit(.settingsChanged, title: "Turned off Travel Mode", detail: "\(payload.vaults.count) vault\(payload.vaults.count == 1 ? "" : "s") and \(payload.items.count) item\(payload.items.count == 1 ? "" : "s") are back")
        persist()
    }
}
