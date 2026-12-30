import Foundation
import Observation
import AppKit
import CryptoKit
import LocalAuthentication

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let symbol: String
}

struct AgentApprovalRequest: Identifiable {
    let id: String
    let kind: String
    let tokenName: String
    let clientName: String
    let tool: String
    let itemTitle: String
    let vaultName: String
    let reason: String
    let riskText: String
    let canReadSecrets: Bool
    let requiresBiometric: Bool
    let biometricAvailable: Bool
    let options: [Int]
    let ruleName: String
    let detail: String
}

struct AgentApprovalOutcome {
    let approved: Bool
    let durationMinutes: Int?
}

struct EditorContext: Identifiable {
    let id = UUID()
    var item: Item?
    var presetVaultID: UUID?
    var presetType: ItemType = .login
    var presetPassword: String?
}

enum VaultUnlockError: Error {
    case needsSecretKey
    case blocked(Int)
    case wrongCredentials
    case corrupt
}

@MainActor
@Observable
final class VaultStore {
    var state: AppState?
    var isUnlocked = false
    var vaultExists = false
    var needsSecretKey = false
    var vaultID = ""
    var route: Route = .home
    var selectedItemID: UUID?
    var itemQuery = ""
    var vaultFilterID: UUID?
    var folderFilterID: UUID?
    var editorContext: EditorContext?
    var toast: ToastMessage?
    var unlockError: String?
    var authBusy = false
    var serverRunning = false
    var serverError: String?
    var lastSavedAt: Date?
    var sidebarVisible = true
    var commandPaletteVisible = false
    var biometricUnlockAvailable = false
    var lastUnlockInfo: String = ""

    @ObservationIgnored let dataDir: URL
    /// Local usage events (names only, never values). See UsageEvents.swift.
    @ObservationIgnored lazy var usageEvents = UsageEvents(directory: dataDir)
    @ObservationIgnored let vaultFileURL: URL
    @ObservationIgnored var rootKey: SymmetricKey?
    @ObservationIgnored var vaultKeys: [UUID: SymmetricKey] = [:]
    @ObservationIgnored private var secretKeyNormalized: String?
    @ObservationIgnored var wrappedRoot: String = ""
    @ObservationIgnored var wrappedRecovery: String?
    @ObservationIgnored var previousRootKeys: [SymmetricKey] = []
    @ObservationIgnored var saltData = Data()
    @ObservationIgnored var iterations = VaultCrypto.defaultIterations
    @ObservationIgnored private var lastActivity = Date()
    @ObservationIgnored private var autoLockTimer: Timer?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var server: AgentServer?
    @ObservationIgnored private var observerTokens: [NSObjectProtocol] = []
    @ObservationIgnored var onChange: (() -> Void)?
    // Speed caches for large vaults. Cleared on lock. They hold ciphertext, page-safe
    // dictionaries and the health report; plaintext items are already held in `state`.
    @ObservationIgnored var sealedItemCache: [UUID: SealedItemCacheEntry] = [:]
    @ObservationIgnored var snapshotItemCache: [UUID: SnapshotItemCacheEntry] = [:]
    @ObservationIgnored var healthCache: HealthCacheEntry?
    @ObservationIgnored var agentPromptSender: ((AgentApprovalRequest) -> Void)?
    @ObservationIgnored var agentPromptDismisser: ((String) -> Void)?
    @ObservationIgnored var pendingApprovals: [String: CheckedContinuation<AgentApprovalOutcome, Never>] = [:]
    @ObservationIgnored var agentApprovalRequests: [String: AgentApprovalRequest] = [:]
    @ObservationIgnored var agentApprovalTimers: [String: Task<Void, Never>] = [:]
    @ObservationIgnored var retainedLeases: [String: AgentLease] = [:]
    /// Deny rules that applied to each retained lease at lock time, re-checked on every locked use.
    @ObservationIgnored var retainedLeaseRules: [String: [RetainedRuleCheck]] = [:]
    /// Lease uses served while locked, per token, for daily-limit rules.
    @ObservationIgnored var lockedLeaseUseDates: [UUID: [Date]] = [:]
    /// Vault of each retained lease's first item, recorded on locked uses like the unlocked path.
    @ObservationIgnored var retainedLeaseVaults: [String: UUID] = [:]
    @ObservationIgnored var pendingActivity: [AuditEvent] = []
    @ObservationIgnored var lockedAuditTip: String = ""
    @ObservationIgnored var agentClients: [UUID: String] = [:]
    @ObservationIgnored var pendingImportItems: [Item] = []
    @ObservationIgnored var pendingImportSummary: [String: Any] = [:]
    @ObservationIgnored var browserFillTimes: [Date] = []
    var syncStatus: String = ""
    var syncError: String?
    var lastSyncedAt: Date?
    @ObservationIgnored var isSyncing = false
    @ObservationIgnored var syncPushTask: Task<Void, Never>?
    @ObservationIgnored var syncWatchTimer: Timer?
    @ObservationIgnored var pendingShareFile: Data?
    @ObservationIgnored var pendingShare: SharePayload?
    @ObservationIgnored private var failedUnlockCount = 0
    @ObservationIgnored private var pendingFailedUnlocks = 0
    @ObservationIgnored private var unlockBlockedUntil: Date?
    @ObservationIgnored private var lastSecretPasteboardChange: Int?
    @ObservationIgnored private var lastAutoLockMinutes = 15

    private var env: [String: String] { ProcessInfo.processInfo.environment }

    var envPassword: String? {
        #if DEBUG
        return env["OPENPASSWORD_PASSWORD"]
        #else
        return nil
        #endif
    }

    var envSecretKey: String? {
        #if DEBUG
        guard let raw = env["OPENPASSWORD_SECRET_KEY"] else { return nil }
        return SecretKey.normalize(raw)
        #else
        return nil
        #endif
    }

    var envAutoApprove: Bool {
        #if DEBUG
        return env["OPENPASSWORD_AUTO_APPROVE"] == "1"
        #else
        return false
        #endif
    }

    init() {
        let environment = ProcessInfo.processInfo.environment
        if let customDir = environment["OPENPASSWORD_DATA_DIR"], !customDir.isEmpty {
            dataDir = URL(fileURLWithPath: customDir, isDirectory: true)
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
            dataDir = support.appendingPathComponent("OpenPassword", isDirectory: true)
        }
        vaultFileURL = dataDir.appendingPathComponent("vault.opv")
        vaultExists = FileManager.default.fileExists(atPath: vaultFileURL.path)
        if vaultExists, let envelope = try? Self.readEnvelope(at: vaultFileURL) {
            vaultID = envelope.vaultID
            iterations = envelope.iterations
            if let salt = Data(base64Encoded: envelope.salt) { saltData = salt }
            wrappedRecovery = envelope.recovery
            refreshSecretKeyRequirement()
            biometricUnlockAvailable = KeychainStore.canUseSystemAuth && !vaultID.isEmpty && KeychainStore.hasData(account: KeychainStore.biometricRootAccount(vaultID))
        }
    }

    static func adoptedResetKey(_ dir: URL) -> String { "OpenPassword.adoptedReset|" + dir.path }

    /// Used when a vault file is put in place from a sync folder (second Mac setup).
    func reloadVaultHeader(_ envelope: VaultEnvelope) {
        vaultExists = true
        vaultID = envelope.vaultID
        iterations = envelope.iterations
        if let salt = Data(base64Encoded: envelope.salt) { saltData = salt }
        wrappedRecovery = envelope.recovery
        refreshSecretKeyRequirement()
        biometricUnlockAvailable = false
        notifyChange()
    }

    private func refreshSecretKeyRequirement() {
        guard vaultExists, !vaultID.isEmpty else { needsSecretKey = false; return }
        if envSecretKey != nil { needsSecretKey = false; return }
        needsSecretKey = !KeychainStore.hasData(account: KeychainStore.secretKeyAccount(vaultID))
    }

    static func readEnvelope(at url: URL) throws -> VaultEnvelope {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(VaultEnvelope.self, from: data)
    }

    private func loadEnvelope() throws -> VaultEnvelope {
        try Self.readEnvelope(at: vaultFileURL)
    }

    func secureSecretKey(vaultID: String) -> String? {
        if let envSecretKey { return envSecretKey }
        if let data = KeychainStore.loadData(account: KeychainStore.secretKeyAccount(vaultID)),
           let raw = String(data: data, encoding: .utf8),
           let normalized = SecretKey.normalize(raw) {
            return normalized
        }
        return nil
    }

    // MARK: - Lifecycle

    func onLaunch() {
        registerObservers()
        // Launched by an agent bridge: listen while locked so the agent can ask for unlock.
        if AppLifecycle.shared.launchedInBackground { startAgentServerIfNeeded() }
        startAutoLockTimer()
        #if DEBUG
        if let password = envPassword {
            if vaultExists {
                _ = unlock(password: password, secretKeyInput: envSecretKey)
            } else {
                _ = createVault(password: password, demo: env["OPENPASSWORD_DEMO"] == "1")
            }
        }
        #endif
    }

    /// Increments on every change; the page bridge skips a push it has already sent.
    @ObservationIgnored private(set) var changeGeneration = 0

    func notifyChange() {
        changeGeneration &+= 1
        scheduleAutoFillRefresh()
        AppLifecycle.shared.notifyStoreChanged()
        onChange?()
    }

    @discardableResult
    func createVault(password: String, demo: Bool = false) -> Bool {
        let normalizedPassword = VaultCrypto.normalizePassword(password)
        guard normalizedPassword.count >= 10 else {
            unlockError = "Use at least 10 characters for the master password."
            return false
        }
        let newVaultID = UUID().uuidString.lowercased()
        let newSalt = VaultCrypto.newSalt()
        // Debug test runs pass a fixed Secret Key and never touch the login Keychain: each
        // rebuilt ad-hoc binary would otherwise block on a Keychain access prompt.
        let secret = envSecretKey ?? SecretKey.generate()
        guard let normalizedSecret = SecretKey.normalize(secret) else {
            unlockError = "Could not generate a Secret Key."
            return false
        }
        let newRootRaw = VaultCrypto.newRootKey()
        let newRootKey = VaultCrypto.arbitraryKey(newRootRaw)
        let rounds = VaultCrypto.defaultIterations
        do {
            let masterKey = try VaultCrypto.deriveMasterKey(password: normalizedPassword, salt: newSalt, iterations: rounds, secretKey: normalizedSecret, vaultID: newVaultID)
            let header = VaultCrypto.headerString(version: 2, kdf: "PBKDF2-HMAC-SHA256", iterations: rounds, salt: newSalt.base64EncodedString(), vaultID: newVaultID)
            let wrapped = try VaultCrypto.wrapRootKey(newRootRaw, masterKey: masterKey, header: header)

            var newState = demo ? DemoData.makeState() : DemoData.emptyState()
            let actor = newState.members.first(where: { $0.id == newState.currentUserID })?.name ?? "You"
            newState.auditEvents.insert(
                AuditEvent(kind: .unlock, title: "Created vault", detail: demo ? "Encrypted vault with sample workspace" : "New encrypted vault", actor: actor),
                at: 0
            )
            newState.auditEvents = Self.sealChain(newState.auditEvents)

            vaultID = newVaultID
            iterations = rounds
            saltData = newSalt
            wrappedRoot = wrapped
            rootKey = newRootKey
            secretKeyNormalized = normalizedSecret
            vaultKeys = [:]
            for vault in newState.vaults {
                vaultKeys[vault.id] = VaultCrypto.arbitraryKey(VaultCrypto.newRootKey())
            }
            state = newState
            isUnlocked = true
            unlockError = nil
            needsSecretKey = false
            lastActivity = Date()
            if envSecretKey == nil {
                KeychainStore.saveData(Data(normalizedSecret.utf8), account: KeychainStore.secretKeyAccount(newVaultID), label: "OpenPassword Secret Key")
            }
            persist()
            agentEnabledAtLastUnlock = settings.agentEnabled
            lockedTokenHashes = []
            if !settings.agentEnabled { retainedLeases = [:]; stopAgentServer() }
            startAgentServerIfNeeded()
            DispatchQueue.main.async { [weak self] in self?.autoFillAfterUnlock() }
            return true
        } catch {
            unlockError = "Could not create the vault."
            return false
        }
    }

    private static func sealChain(_ events: [AuditEvent]) -> [AuditEvent] {
        DemoData.sealAuditChain(events)
    }

    static func verifyChain(_ events: [AuditEvent]) -> Bool {
        let ascending = events.sorted { $0.date < $1.date }
        var previous = ""
        for event in ascending {
            if event.hash.isEmpty || event.prevHash != previous { return false }
            if event.computeHash(previous: previous) != event.hash { return false }
            previous = event.hash
        }
        return true
    }

    @discardableResult
    func unlock(password: String, secretKeyInput: String? = nil) -> Bool {
        unlockError = nil
        if let blocked = unlockBlockedUntil, blocked > Date() {
            let seconds = Int(ceil(blocked.timeIntervalSinceNow))
            unlockError = "Too many attempts. Try again in \(seconds) seconds."
            return false
        }
        do {
            let envelope = try loadEnvelope()
            guard envelope.version == 2, envelope.kdf == "PBKDF2-HMAC-SHA256" else { throw VaultUnlockError.corrupt }
            guard envelope.iterations >= VaultCrypto.minimumIterations, envelope.iterations <= VaultCrypto.maximumIterations else { throw VaultUnlockError.corrupt }
            guard let salt = Data(base64Encoded: envelope.salt) else { throw VaultUnlockError.corrupt }
            var secret: String?
            if let raw = secretKeyInput?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
                guard let normalized = SecretKey.normalize(raw) else {
                    registerFailedUnlock()
                    unlockError = "That Secret Key is not valid. Use the format OP-XXXXX-XXXXX-XXXXX-XXXXX-XXXXXX."
                    return false
                }
                secret = normalized
            } else {
                secret = secureSecretKey(vaultID: envelope.vaultID)
            }
            guard let secretKey = secret else {
                needsSecretKey = true
                unlockError = "Enter your Secret Key to unlock this vault."
                throw VaultUnlockError.needsSecretKey
            }
            let header = VaultCrypto.headerString(envelope)
            do {
                let masterKey = try VaultCrypto.deriveMasterKey(password: password, salt: salt, iterations: envelope.iterations, secretKey: secretKey, vaultID: envelope.vaultID)
                let root = try VaultCrypto.unwrapRootKey(envelope.wrappedRoot, masterKey: masterKey, header: header)
                try finishUnlock(envelope: envelope, rootKey: root, salt: salt, header: header)
                if envSecretKey == nil, !KeychainStore.hasData(account: KeychainStore.secretKeyAccount(envelope.vaultID)) {
                    KeychainStore.saveData(Data(secretKey.utf8), account: KeychainStore.secretKeyAccount(envelope.vaultID), label: "OpenPassword Secret Key")
                }
                syncAfterUnlock(password: VaultCrypto.normalizePassword(password), secretKey: secretKey)
                return true
            } catch VaultCryptoError.invalidSecretKey {
                registerFailedUnlock()
                unlockError = "That Secret Key is not valid for this vault."
                return false
            } catch {
                registerFailedUnlock()
                unlockError = "Wrong master password or Secret Key. Try again."
                return false
            }
        } catch VaultUnlockError.needsSecretKey {
            return false
        } catch {
            unlockError = "This vault file is damaged or from an unsupported version."
            return false
        }
    }

    func registerFailedUnlock() {
        failedUnlockCount += 1
        pendingFailedUnlocks += 1
        if failedUnlockCount >= 3 {
            let seconds = min(60, Int(pow(2.0, Double(failedUnlockCount - 3))))
            unlockBlockedUntil = Date().addingTimeInterval(Double(seconds))
            unlockError = "Too many attempts. Try again in \(seconds) seconds."
        }
    }

    private func finishUnlock(envelope: VaultEnvelope, rootKey: SymmetricKey, salt: Data, header: String) throws {
        let meta = try VaultCrypto.openMeta(envelope.meta, rootKey: rootKey, header: header)
        var keys: [UUID: SymmetricKey] = [:]
        for (idString, keyBase64) in meta.vaultKeys {
            guard let uuid = UUID(uuidString: idString), let data = Data(base64Encoded: keyBase64), data.count == 32 else { continue }
            keys[uuid] = VaultCrypto.arbitraryKey(data)
        }
        previousRootKeys = (meta.previousRootKeys ?? []).compactMap { Data(base64Encoded: $0) }.filter { $0.count == 32 }.map { VaultCrypto.arbitraryKey($0) }
        var decrypted: [Item] = []
        var corruptItems = 0
        for (idString, entry) in envelope.items {
            guard UUID(uuidString: idString) != nil,
                  let vaultUUID = UUID(uuidString: entry.vaultID),
                  let key = keys[vaultUUID] else {
                corruptItems += 1
                continue
            }
            do {
                decrypted.append(try VaultCrypto.openItem(entry, itemID: idString, vaultKey: key, header: header))
            } catch {
                corruptItems += 1
            }
        }
        decrypted.sort { $0.createdAt < $1.createdAt }

        var newState = meta.state
        newState.items = decrypted
        for vault in newState.vaults where keys[vault.id] == nil {
            keys[vault.id] = VaultCrypto.arbitraryKey(VaultCrypto.newRootKey())
        }
        let chainOK = Self.verifyChain(newState.auditEvents)
        if !chainOK {
            newState.auditEvents = Self.sealChain(newState.auditEvents)
            let actor = newState.members.first(where: { $0.id == newState.currentUserID })?.name ?? "You"
            appendAudit(to: &newState, kind: .settingsChanged, title: "Activity log check failed", detail: "The hash chain did not match. OpenPassword sealed the log again from this point.", actor: actor, actorKind: "system", outcome: "warning")
        }
        if corruptItems > 0 {
            let actor = newState.members.first(where: { $0.id == newState.currentUserID })?.name ?? "You"
            appendAudit(to: &newState, kind: .settingsChanged, title: "Skipped \(corruptItems) unreadable item\(corruptItems == 1 ? "" : "s")", detail: "The item-level encryption check failed.", actor: actor)
        }

        vaultID = envelope.vaultID
        self.rootKey = rootKey
        vaultKeys = keys
        secretKeyNormalized = nil
        wrappedRoot = envelope.wrappedRoot
        wrappedRecovery = envelope.recovery
        saltData = salt
        iterations = envelope.iterations
        if UserDefaults.standard.bool(forKey: Self.adoptedResetKey(dataDir)) {
            // First unlock of a vault copied from another Mac: agent tokens and leases
            // belong to that Mac and must not work here.
            newState.agentTokens = []
            newState.agentLeases = []
            newState.browserPairingHash = nil
            newState.autofillPairingHash = nil
            UserDefaults.standard.removeObject(forKey: Self.adoptedResetKey(dataDir))
            appendAudit(to: &newState, kind: .settingsChanged, title: "Set up from another Mac", detail: "Agent tokens and leases stay on the other Mac. Create new tokens here.", actor: "You")
        }
        state = newState
        hasUnlockedSinceLaunch = true
        isUnlocked = true
        needsSecretKey = false
        unlockError = nil
        biometricUnlockAvailable = KeychainStore.canUseSystemAuth && KeychainStore.hasData(account: KeychainStore.biometricRootAccount(vaultID))
        lastActivity = Date()
        DispatchQueue.main.async { [weak self] in self?.autoFillAfterUnlock() }

        // "End all agent sessions" pressed while locked must still hold after unlock.
        if revokeAllPending {
            revokeAllLeasesInternal()
            setRevokeAllPending(false)
            persist()
        }

        // Merge events recorded while the vault was locked (retained agent leases).
        if !pendingActivity.isEmpty {
            for event in pendingActivity {
                var merged = event
                merged.prevHash = state?.auditEvents.first?.hash ?? ""
                merged.hash = merged.computeHash(previous: merged.prevHash)
                state?.auditEvents.insert(merged, at: 0)
            }
            pendingActivity = []
        }
        let actor = state?.members.first(where: { $0.id == state?.currentUserID })?.name ?? "You"
        if pendingFailedUnlocks > 0 {
            addAudit(.failedUnlock, title: "\(pendingFailedUnlocks) failed unlock attempt\(pendingFailedUnlocks == 1 ? "" : "s")", detail: "Wrong password or Secret Key", actor: actor)
            pendingFailedUnlocks = 0
        }
        failedUnlockCount = 0
        unlockBlockedUntil = nil
        addAudit(.unlock, title: "Unlocked vault", detail: "Master password + Secret Key", actor: actor)
        let settingsBio = state?.settings.biometricUnlockEnabled ?? false
        if settingsBio != KeychainStore.hasData(account: KeychainStore.biometricRootAccount(vaultID)) {
            state?.settings.biometricUnlockEnabled = KeychainStore.hasData(account: KeychainStore.biometricRootAccount(vaultID))
        }
        persist()
        agentEnabledAtLastUnlock = settings.agentEnabled
        lockedTokenHashes = []
        if !settings.agentEnabled { retainedLeases = [:]; stopAgentServer() }
        startAgentServerIfNeeded()
    }

    @discardableResult
    func unlockWithBiometrics() async -> Bool {
        unlockError = nil
        guard vaultExists, KeychainStore.canUseSystemAuth, !vaultID.isEmpty else {
            unlockError = "Quick unlock is not available on this Mac."
            return false
        }
        let account = KeychainStore.biometricRootAccount(vaultID)
        guard KeychainStore.hasData(account: account) else {
            unlockError = "Touch ID is not set up for this vault."
            return false
        }
        guard await KeychainStore.authenticate(reason: "Unlock OpenPassword", allowDevicePasscode: true) else {
            unlockError = "Touch ID was cancelled or failed. Use your master password."
            return false
        }
        guard let rootData = KeychainStore.loadData(account: account), rootData.count == 32 else {
            unlockError = "Touch ID is not set up for this vault."
            return false
        }
        do {
            let envelope = try loadEnvelope()
            guard let salt = Data(base64Encoded: envelope.salt) else { throw VaultUnlockError.corrupt }
            let root = VaultCrypto.arbitraryKey(rootData)
            let header = VaultCrypto.headerString(envelope)
            try finishUnlock(envelope: envelope, rootKey: root, salt: salt, header: header)
            syncAfterUnlock(password: nil, secretKey: nil)
            return true
        } catch {
            unlockError = "Could not open the vault with Touch ID."
            return false
        }
    }

    func enableBiometricUnlock() async -> Bool {
        guard isUnlocked, let rootKey else { return false }
        guard await KeychainStore.authenticate(reason: "Turn on quick unlock for OpenPassword", allowDevicePasscode: true) else {
            showToast("Touch ID confirmation failed", symbol: "exclamationmark.triangle.fill")
            return false
        }
        let data = VaultCrypto.keyBytes(rootKey)
        let saved = KeychainStore.saveData(data, account: KeychainStore.biometricRootAccount(vaultID), label: "OpenPassword Touch ID Unlock")
        guard saved else {
            showToast("Could not store the Touch ID key", symbol: "exclamationmark.triangle.fill")
            return false
        }
        state?.settings.biometricUnlockEnabled = true
        biometricUnlockAvailable = true
        addAudit(.biometricChanged, title: "Enabled Touch ID unlock")
        persist()
        return true
    }

    func disableBiometricUnlock() {
        KeychainStore.delete(account: KeychainStore.biometricRootAccount(vaultID))
        state?.settings.biometricUnlockEnabled = false
        biometricUnlockAvailable = false
        addAudit(.biometricChanged, title: "Disabled Touch ID unlock")
        persist()
    }

    /// Verifies the master password without changing any state. Used for high-risk approvals.
    func verifyMasterPassword(_ password: String) -> Bool {
        guard let envelope = try? loadEnvelope(), let secret = secureSecretKey(vaultID: envelope.vaultID),
              let salt = Data(base64Encoded: envelope.salt), let rootKey else { return false }
        do {
            let masterKey = try VaultCrypto.deriveMasterKey(password: password, salt: salt, iterations: envelope.iterations, secretKey: secret, vaultID: envelope.vaultID)
            let header = VaultCrypto.headerString(envelope)
            let root = try VaultCrypto.unwrapRootKey(envelope.wrappedRoot, masterKey: masterKey, header: header)
            return VaultCrypto.constantTimeEquals(VaultCrypto.keyBytes(root).base64EncodedString(), VaultCrypto.keyBytes(rootKey).base64EncodedString())
        } catch {
            return false
        }
    }

    func lock(reason: String = "Manual lock", keepLeases: Bool = true) {
        syncWatchTimer?.invalidate()
        syncWatchTimer = nil
        syncPushTask?.cancel()
        syncPushTask = nil
        pendingShareFile = nil
        pendingShare = nil
        guard isUnlocked else { return }
        addAudit(.lock, title: "Locked vault", detail: reason)
        usageEvents.record(reason == "Manual lock" ? "vault:lock-manual" : "vault:lock-auto", source: "app")
        retainedLeases = [:]
        retainedLeaseRules = [:]
        lockedLeaseUseDates = [:]
        retainedLeaseVaults = [:]
        if keepLeases {
            for lease in (state?.agentLeases ?? []) where lease.isActive && lease.allowWhileLocked {
                // A retained lease cannot outlive its token, and only an enabled token keeps one.
                guard let token = state?.agentTokens.first(where: { $0.id == lease.tokenID }), token.enabled else { continue }
                var retained = lease
                if let tokenExpiry = token.expiresAt { retained.expiresAt = min(retained.expiresAt, tokenExpiry) }
                guard retained.expiresAt > Date() else { continue }
                retainedLeases[lease.id.uuidString] = retained
                retainedLeaseRules[lease.id.uuidString] = retainedRuleChecks(for: lease, token: token)
                retainedLeaseVaults[lease.id.uuidString] = lease.itemIDs.first.flatMap { item(id: $0)?.vaultID }
            }
        }
        persist()
        lockedAuditTip = state?.auditEvents.first?.hash ?? ""
        for approvalID in Array(pendingApprovals.keys) {
            resolveAgentApproval(id: approvalID, approved: false, durationMinutes: nil)
        }
        lockedBrowserPairingHash = state?.browserPairingHash
        lockedAutoFillPairingHash = state?.autofillPairingHash
        lockedTokenHashes = (state?.settings.agentEnabled ?? false) ? (state?.agentTokens.filter { $0.isUsable }.map(\.secretHash) ?? []) : []
        let needsRetainedServer = needsLockedListener
        clearClipboardIfSecret()
        state = nil
        rootKey = nil
        vaultKeys = [:]
        previousRootKeys = []
        sealedItemCache = [:]
        snapshotItemCache = [:]
        healthCache = nil
        secretKeyNormalized = nil
        wrappedRoot = ""
        isUnlocked = false
        route = .home
        selectedItemID = nil
        editorContext = nil
        toast = nil
        unlockError = nil
        serverRunning = server != nil
        if !needsRetainedServer {
            stopAgentServer()
        } else {
            serverError = nil
        }
        refreshSecretKeyRequirement()
        notifyChange()
    }

    /// Locks the vault and ends every agent lease, including leases that outlive a normal lock.
    func panicLock() {
        guard isUnlocked || !retainedLeases.isEmpty else { return }
        if isUnlocked { revokeAllLeasesInternal() } else { setRevokeAllPending(true) }
        retainedLeases = [:]
        lock(reason: "Panic lock: ended all agent sessions", keepLeases: false)
        clearAutoFillIdentities()
        stopAgentServer()
        lockedTokenHashes = []
        notifyChange()
    }

    func clearClipboardIfSecret() {
        if let change = lastSecretPasteboardChange, NSPasteboard.general.changeCount == change {
            NSPasteboard.general.clearContents()
            lastSecretPasteboardChange = nil
        }
    }

    // MARK: - Persistence

    /// Marker file for "end all agent sessions" requested while the vault was locked. It holds
    /// no secrets and survives an app restart, so the revoke is applied at the next unlock.
    private var revokeMarkerURL: URL { dataDir.appendingPathComponent("revoke-all-leases.pending") }
    var revokeAllPending: Bool { FileManager.default.fileExists(atPath: revokeMarkerURL.path) }

    func setRevokeAllPending(_ pending: Bool) {
        if pending {
            try? ensureDataDir()
            try? writePrivate(Data("1".utf8), to: revokeMarkerURL)
        } else {
            try? FileManager.default.removeItem(at: revokeMarkerURL)
        }
    }

    private func ensureDataDir() throws {
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dataDir.path)
    }

    func writePrivate(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func keyForVault(_ id: UUID) -> SymmetricKey {
        if let existing = vaultKeys[id] { return existing }
        let key = VaultCrypto.arbitraryKey(VaultCrypto.newRootKey())
        vaultKeys[id] = key
        return key
    }

    @discardableResult
    func persist() -> Bool {
        guard let state, let rootKey else { return false }
        do {
            for vault in state.vaults { _ = keyForVault(vault.id) }
            let header = VaultCrypto.headerString(version: 2, kdf: "PBKDF2-HMAC-SHA256", iterations: iterations, salt: saltData.base64EncodedString(), vaultID: vaultID)
            var itemsPayload: [String: EncryptedItem] = [:]
            var nextSealed: [UUID: SealedItemCacheEntry] = [:]
            for item in state.items {
                let key = keyForVault(item.vaultID)
                let keyData = VaultCrypto.keyBytes(key)
                // Same plaintext, same header, same vault key: reuse the earlier ciphertext.
                if let cached = sealedItemCache[item.id], cached.item == item, cached.header == header, cached.keyData == keyData {
                    itemsPayload[item.id.uuidString] = cached.sealed
                    nextSealed[item.id] = cached
                    continue
                }
                let sealed = try VaultCrypto.sealItem(item, vaultKey: key, header: header)
                itemsPayload[item.id.uuidString] = sealed
                nextSealed[item.id] = SealedItemCacheEntry(item: item, header: header, keyData: keyData, sealed: sealed)
            }
            sealedItemCache = nextSealed
            var metaState = state
            metaState.items = []
            metaState.wrapDigest = Self.wrapDigest(wrappedRoot: wrappedRoot, recovery: wrappedRecovery)
            var encodedKeys: [String: String] = [:]
            for (id, key) in vaultKeys { encodedKeys[id.uuidString] = VaultCrypto.keyBytes(key).base64EncodedString() }
            let previous = previousRootKeys.prefix(5).map { VaultCrypto.keyBytes($0).base64EncodedString() }
            let meta = VaultMeta(state: metaState, vaultKeys: encodedKeys, previousRootKeys: previous.isEmpty ? nil : previous)
            let sealedMeta = try VaultCrypto.sealMeta(meta, rootKey: rootKey, header: header)
            let envelope = VaultEnvelope(
                version: 2,
                kdf: "PBKDF2-HMAC-SHA256",
                iterations: iterations,
                salt: saltData.base64EncodedString(),
                vaultID: vaultID,
                wrappedRoot: wrappedRoot,
                meta: sealedMeta,
                items: itemsPayload,
                recovery: wrappedRecovery
            )
            let data = try JSONEncoder().encode(envelope)
            try ensureDataDir()
            try writePrivate(data, to: vaultFileURL)
            vaultExists = true
            lastSavedAt = Date()
            scheduleSyncPush()
            notifyChange()
            return true
        } catch {
            showToast("Could not save the vault", symbol: "exclamationmark.triangle.fill")
            return false
        }
    }

    @discardableResult
    func changeMasterPassword(current: String, new: String) -> Bool {
        guard isUnlocked, let state, let rootKey, let secret = secureSecretKey(vaultID: vaultID) else { return false }
        let trimmedNew = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedNew.count >= 10 else {
            showToast("New password needs 10+ characters", symbol: "exclamationmark.triangle.fill")
            return false
        }
        guard verifyMasterPassword(current) else {
            showToast("Current password is not correct", symbol: "xmark.circle.fill")
            return false
        }
        do {
            let newSalt = VaultCrypto.newSalt()
            let newIterations = VaultCrypto.defaultIterations
            let masterKey = try VaultCrypto.deriveMasterKey(password: trimmedNew, salt: newSalt, iterations: newIterations, secretKey: secret, vaultID: vaultID)
            let header = VaultCrypto.headerString(version: 2, kdf: "PBKDF2-HMAC-SHA256", iterations: newIterations, salt: newSalt.base64EncodedString(), vaultID: vaultID)
            let newWrapped = try VaultCrypto.wrapRootKey(VaultCrypto.keyBytes(rootKey), masterKey: masterKey, header: header)
            saltData = newSalt
            iterations = newIterations
            wrappedRoot = newWrapped
            let nextEpoch = (self.state?.keyEpoch ?? 0) + 1
            self.state?.keyEpoch = nextEpoch
            addAudit(.masterPasswordChanged, title: "Changed master password", detail: "Root key re-wrapped, vault data not re-encrypted")
            persist()
            showToast("Master password changed", symbol: "key.fill")
            return true
        } catch {
            showToast("Could not change the master password", symbol: "xmark.circle.fill")
            return false
        }
    }

    // MARK: - Recovery code

    var hasRecoveryCode: Bool { wrappedRecovery != nil }

    /// Creates (or replaces) the one-time recovery code. Returns the display form once.
    /// All keys rotate, so an older recovery code or an old copy of the vault metadata
    /// opens nothing in the current vault file.
    func createRecoveryCode(masterPassword: String) -> String? {
        guard isUnlocked, verifyMasterPassword(masterPassword), let secret = secureSecretKey(vaultID: vaultID) else { return nil }
        let replaced = wrappedRecovery != nil
        let code = RecoveryCode.generate()
        guard let normalized = RecoveryCode.normalize(code) else { return nil }
        do {
            try rotateKeys(password: VaultCrypto.normalizePassword(masterPassword), secretKey: secret, salt: saltData, rounds: iterations, recoveryCode: normalized)
        } catch {
            showToast("Could not create the recovery code", symbol: "exclamationmark.triangle.fill")
            return nil
        }
        addAudit(.masterPasswordChanged, title: replaced ? "Replaced recovery code" : "Created recovery code", detail: "All vault keys were rotated", fields: ["recoveryCode"])
        persist()
        return code
    }

    func removeRecoveryCode(masterPassword: String) -> Bool {
        guard isUnlocked, verifyMasterPassword(masterPassword), let secret = secureSecretKey(vaultID: vaultID) else { return false }
        do {
            try rotateKeys(password: VaultCrypto.normalizePassword(masterPassword), secretKey: secret, salt: saltData, rounds: iterations, recoveryCode: nil)
        } catch { return false }
        addAudit(.masterPasswordChanged, title: "Removed recovery code", detail: "All vault keys were rotated", fields: ["recoveryCode"])
        persist()
        return true
    }

    /// New root key, new vault keys, new file keys. Wraps the root under the master key
    /// (password + Secret Key) and, if given, under the recovery code. Persists the result.
    /// Files are re-sealed under new IDs first; the old files are removed only after the
    /// new vault file is on disk, so a crash cannot leave items pointing at missing data.
    private func rotateKeys(password: String, secretKey: String, salt: Data, rounds: Int, recoveryCode: String?) throws {
        guard var current = state else { throw RecoveryError.failed }
        var oldFiles: [URL] = []
        for index in current.items.indices {
            guard let attachments = current.items[index].attachments, !attachments.isEmpty else { continue }
            var rotated: [ItemAttachment] = []
            for attachment in attachments {
                let oldURL = attachmentURL(attachment.id)
                guard let data = try? Self.openAttachment(attachment, at: oldURL) else { rotated.append(attachment); continue }
                let newID = UUID()
                let keyData = VaultCrypto.randomBytes(32)
                let sealed = try AES.GCM.seal(data, using: SymmetricKey(data: keyData), authenticating: Data("openpassword-file-v1|\(newID.uuidString.lowercased())".utf8))
                guard let combined = sealed.combined else { throw RecoveryError.failed }
                try FileManager.default.createDirectory(at: attachmentsDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try writePrivate(combined, to: attachmentURL(newID))
                var next = attachment
                next.id = newID
                next.fileKey = keyData.base64EncodedString()
                rotated.append(next)
                oldFiles.append(oldURL)
            }
            current.items[index].attachments = rotated
        }
        let newRoot = VaultCrypto.arbitraryKey(VaultCrypto.newRootKey())
        let masterKey = try VaultCrypto.deriveMasterKey(password: password, salt: salt, iterations: rounds, secretKey: secretKey, vaultID: vaultID)
        let header = VaultCrypto.headerString(version: 2, kdf: "PBKDF2-HMAC-SHA256", iterations: rounds, salt: salt.base64EncodedString(), vaultID: vaultID)
        let newWrapped = try VaultCrypto.wrapRootKey(VaultCrypto.keyBytes(newRoot), masterKey: masterKey, header: header)
        let newRecovery = try recoveryCode.map { try RecoveryCode.wrap(rootKey: newRoot, code: $0, secretKey: secretKey, vaultID: vaultID) }
        var newVaultKeys: [UUID: SymmetricKey] = [:]
        for vault in current.vaults { newVaultKeys[vault.id] = VaultCrypto.arbitraryKey(VaultCrypto.newRootKey()) }
        current.keyEpoch = (current.keyEpoch ?? 0) + 1
        let previous = (state: state, rootKey: rootKey, vaultKeys: vaultKeys, salt: saltData, iterations: iterations, wrappedRoot: wrappedRoot, wrappedRecovery: wrappedRecovery, previousRoots: previousRootKeys)
        if let oldRoot = rootKey { previousRootKeys = Array(([oldRoot] + previousRootKeys).prefix(5)) }
        let newFiles = current.items.flatMap { $0.attachments ?? [] }.map { attachmentURL($0.id) }.filter { !oldFiles.contains($0) }
        state = current
        rootKey = newRoot
        vaultKeys = newVaultKeys
        saltData = salt
        iterations = rounds
        wrappedRoot = newWrapped
        wrappedRecovery = newRecovery
        sealedItemCache = [:]
        guard persist() else {
            // The new vault file is not on disk: go back to the old keys and drop the new files.
            state = previous.state
            rootKey = previous.rootKey
            vaultKeys = previous.vaultKeys
            saltData = previous.salt
            iterations = previous.iterations
            wrappedRoot = previous.wrappedRoot
            wrappedRecovery = previous.wrappedRecovery
            previousRootKeys = previous.previousRoots
            sealedItemCache = [:]
            for url in newFiles { try? FileManager.default.removeItem(at: url) }
            throw RecoveryError.failed
        }
        for url in oldFiles { try? FileManager.default.removeItem(at: url) }
        refreshBiometricRootCopy(newRoot)
    }

    /// A quick-unlock copy of an old root key must not survive a key change.
    func refreshBiometricRootCopy(_ newRoot: SymmetricKey) {
        let bioAccount = KeychainStore.biometricRootAccount(vaultID)
        guard KeychainStore.hasData(account: bioAccount) else { return }
        if !KeychainStore.saveData(VaultCrypto.keyBytes(newRoot), account: bioAccount, label: "OpenPassword Touch ID Unlock") {
            KeychainStore.delete(account: bioAccount)
            state?.settings.biometricUnlockEnabled = false
            biometricUnlockAvailable = false
        }
    }

    /// Binds the key wrapping (outside the sealed metadata) to the metadata, so a changed
    /// wrapping in a synced copy is detected before it is adopted.
    static func wrapDigest(wrappedRoot: String, recovery: String?) -> String {
        VaultCrypto.sha256Hex(data: Data((wrappedRoot + "|" + (recovery ?? "")).utf8))
    }

    enum RecoveryError: LocalizedError {
        case noCode, badCode, weakPassword, needsSecretKey, failed
        var errorDescription: String? {
            switch self {
            case .noCode: return "This vault has no recovery code."
            case .badCode: return "The recovery code or the Secret Key is not correct."
            case .weakPassword: return "Use at least 10 characters for the new master password."
            case .needsSecretKey: return "Enter your Secret Key too. It is on your Emergency Kit."
            case .failed: return "Recovery failed. The vault was not changed."
            }
        }
    }

    /// Resets a forgotten master password with the recovery code and the Secret Key.
    /// The code is used up: all keys rotate, a new code is made and returned, and the vault is unlocked.
    func recoverAccount(code: String, newPassword: String, secretKeyInput: String?) throws -> String {
        let envelope = try loadEnvelope()
        guard let wrapped = envelope.recovery else { throw RecoveryError.noCode }
        if let blocked = unlockBlockedUntil, blocked > Date() { throw RecoveryError.badCode }
        let trimmed = VaultCrypto.normalizePassword(newPassword)
        guard trimmed.count >= 10 else { throw RecoveryError.weakPassword }
        var secret = secureSecretKey(vaultID: envelope.vaultID)
        if let raw = secretKeyInput?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty { secret = SecretKey.normalize(raw) }
        guard let secretKey = secret else { throw RecoveryError.needsSecretKey }
        guard let normalized = RecoveryCode.normalize(code),
              let root = try? RecoveryCode.unwrap(wrapped, code: normalized, secretKey: secretKey, vaultID: envelope.vaultID),
              let oldSalt = Data(base64Encoded: envelope.salt) else {
            registerFailedUnlock()
            throw RecoveryError.badCode
        }
        do {
            try finishUnlock(envelope: envelope, rootKey: root, salt: oldSalt, header: VaultCrypto.headerString(envelope))
        } catch {
            throw RecoveryError.failed
        }
        let next = RecoveryCode.generate()
        guard let nextNormalized = RecoveryCode.normalize(next) else { throw RecoveryError.failed }
        do {
            try rotateKeys(password: trimmed, secretKey: secretKey, salt: VaultCrypto.newSalt(), rounds: VaultCrypto.defaultIterations, recoveryCode: nextNormalized)
        } catch {
            lock(reason: "Recovery failed")
            throw RecoveryError.failed
        }
        if envSecretKey == nil, !KeychainStore.hasData(account: KeychainStore.secretKeyAccount(envelope.vaultID)) {
            KeychainStore.saveData(Data(secretKey.utf8), account: KeychainStore.secretKeyAccount(envelope.vaultID), label: "OpenPassword Secret Key")
        }
        failedUnlockCount = 0
        addAudit(.masterPasswordChanged, title: "Reset master password with recovery code", detail: "All vault keys were rotated and a new recovery code was made", fields: ["recoveryCode"])
        persist()
        return next
    }

    func exportBackup(to url: URL) {
        do {
            let data = try Data(contentsOf: vaultFileURL)
            try writePrivate(data, to: url)
            addAudit(.export, title: "Exported encrypted backup", detail: url.lastPathComponent)
            persist()
            showToast("Backup saved", symbol: "square.and.arrow.up")
        } catch {
            showToast("Could not save the backup", symbol: "exclamationmark.triangle.fill")
        }
    }

    // MARK: - Derived data

    var currentUser: Member? {
        guard let state else { return nil }
        return state.members.first(where: { $0.id == state.currentUserID })
    }

    var currentUserName: String { currentUser?.name ?? "You" }
    var members: [Member] { state?.members ?? [] }
    var vaults: [Vault] { state?.vaults ?? [] }
    var folders: [Folder] { state?.folders ?? [] }
    var agentTokens: [AgentToken] { state?.agentTokens ?? [] }
    var agentRules: [AgentRule] { state?.agentRules ?? [] }
    var agentLeases: [AgentLease] { state?.agentLeases ?? [] }
    var auditEvents: [AuditEvent] { state?.auditEvents ?? [] }
    var settings: AppSettings { state?.settings ?? AppSettings() }

    var activeItems: [Item] { (state?.items ?? []).filter { !$0.isDeleted } }
    var trashedItems: [Item] {
        (state?.items ?? [])
            .filter { $0.isDeleted }
            .sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) }
    }

    /// Recomputed only when items or breach results change (or after 60 s, for the age check).
    var health: HealthReport {
        let items = activeItems
        let breaches = state?.breachMatches ?? [:]
        if let cached = healthCache, cached.items == items, cached.breaches == breaches, Date().timeIntervalSince(cached.computedAt) < 60 {
            return cached.report
        }
        let report = PasswordHealth.analyze(items: items, breachMatches: breaches)
        healthCache = HealthCacheEntry(items: items, breaches: breaches, computedAt: Date(), report: report)
        return report
    }

    func item(id: UUID) -> Item? { state?.items.first(where: { $0.id == id }) }
    func vault(id: UUID?) -> Vault? { guard let id else { return nil }; return state?.vaults.first(where: { $0.id == id }) }
    func vaultName(_ id: UUID?) -> String { vault(id: id)?.name ?? "No vault" }
    func vaultIcon(_ id: UUID?) -> String { vault(id: id)?.symbol ?? "folder.fill" }
    func vaultTint(_ id: UUID?) -> String { vault(id: id)?.tintHex ?? "AEAEAE" }
    func folder(id: UUID?) -> Folder? { guard let id else { return nil }; return state?.folders.first(where: { $0.id == id }) }
    func folderName(_ id: UUID?) -> String? { folder(id: id)?.name }
    func folders(inVault vaultID: UUID) -> [Folder] { folders.filter { $0.vaultID == vaultID } }
    func member(id: UUID) -> Member? { state?.members.first(where: { $0.id == id }) }
    func memberName(_ id: UUID) -> String { member(id: id)?.name ?? "Unknown" }
    func items(inVault vaultID: UUID) -> [Item] { activeItems.filter { $0.vaultID == vaultID } }

    func shares(for vault: Vault) -> [(member: Member, role: VaultRole)] {
        vault.shares.compactMap { share in
            guard let member = member(id: share.memberID) else { return nil }
            return (member, share.role)
        }
    }

    func shareRole(vaultID: UUID, memberID: UUID) -> VaultRole? {
        vault(id: vaultID)?.shares.first(where: { $0.memberID == memberID })?.role
    }

    func tokens(for member: Member) -> [Vault] {
        vaults.filter { $0.shares.contains(where: { $0.memberID == member.id }) }
    }

    // MARK: - Navigation

    func navigate(_ newRoute: Route) { route = newRoute; lastActivity = Date() }

    func openItem(_ id: UUID) {
        route = .allItems
        selectedItemID = id
        itemQuery = ""
        vaultFilterID = nil
        folderFilterID = nil
        touch()
    }

    func presentEditor(item: Item?) {
        if let item {
            editorContext = EditorContext(item: item, presetVaultID: item.vaultID, presetType: item.type)
        } else {
            editorContext = EditorContext(item: nil, presetVaultID: vaultFilterID ?? vaults.first?.id, presetType: .login, presetPassword: nil)
        }
        touch()
    }

    func presentNewItem(vaultID: UUID? = nil, type: ItemType = .login, presetPassword: String? = nil) {
        editorContext = EditorContext(item: nil, presetVaultID: vaultID ?? vaultFilterID ?? vaults.first?.id, presetType: type, presetPassword: presetPassword)
        touch()
    }

    func touch() {
        lastActivity = Date()
    }

    // MARK: - Audit and activity

    private func appendAudit(
        to target: inout AppState,
        kind: AuditKind,
        title: String,
        detail: String = "",
        actor: String? = nil,
        actorKind: String = "human",
        outcome: String = "allowed",
        reason: String = "",
        tool: String = "",
        clientName: String = "",
        durationMs: Int? = nil,
        ruleName: String = "",
        fields: [String] = [],
        vaultID: UUID? = nil,
        itemID: UUID? = nil,
        relatedItemIDs: [UUID]? = nil
    ) {
        let name = actor ?? target.members.first(where: { $0.id == target.currentUserID })?.name ?? "You"
        let previous = target.auditEvents.first?.hash ?? ""
        var event = AuditEvent(
            kind: kind, title: title, detail: detail, actor: name, vaultID: vaultID, itemID: itemID,
            actorKind: actorKind, outcome: outcome, reason: reason, tool: tool, clientName: clientName,
            durationMs: durationMs, ruleName: ruleName, fields: fields
        )
        event.relatedItemIDs = (relatedItemIDs?.count ?? 0) > 1 ? relatedItemIDs : nil
        event.prevHash = previous
        event.hash = event.computeHash(previous: previous)
        target.auditEvents.insert(event, at: 0)
        if target.auditEvents.count > 5000 { target.auditEvents.removeLast(target.auditEvents.count - 5000) }
    }

    func addAudit(
        _ kind: AuditKind,
        title: String,
        detail: String = "",
        actor: String? = nil,
        actorKind: String = "human",
        outcome: String = "allowed",
        reason: String = "",
        tool: String = "",
        clientName: String = "",
        durationMs: Int? = nil,
        ruleName: String = "",
        fields: [String] = [],
        vaultID: UUID? = nil,
        itemID: UUID? = nil,
        relatedItemIDs: [UUID]? = nil
    ) {
        guard var current = state else { return }
        appendAudit(
            to: &current, kind: kind, title: title, detail: detail, actor: actor, actorKind: actorKind,
            outcome: outcome, reason: reason, tool: tool, clientName: clientName, durationMs: durationMs,
            ruleName: ruleName, fields: fields, vaultID: vaultID, itemID: itemID, relatedItemIDs: relatedItemIDs
        )
        state = current
    }

    /// Records an event while the vault is locked and only retained agent leases are available.
    func recordActivityWhileLocked(kind: AuditKind, title: String, detail: String, actor: String, actorKind: String, outcome: String, reason: String = "", tool: String = "", clientName: String = "", vaultID: UUID? = nil, itemID: UUID? = nil, itemTitle: String? = nil, fields: [String] = [], relatedItemIDs: [UUID]? = nil) {
        let previous = pendingActivity.last?.hash ?? lockedAuditTip
        var event = AuditEvent(
            kind: kind, title: title, detail: detail, actor: actor, vaultID: vaultID, itemID: itemID,
            actorKind: actorKind, outcome: outcome, reason: reason, tool: tool, clientName: clientName,
            fields: fields
        )
        event.relatedItemIDs = (relatedItemIDs?.count ?? 0) > 1 ? relatedItemIDs : nil
        event.prevHash = previous
        event.hash = event.computeHash(previous: previous)
        pendingActivity.append(event)
    }

    func showToast(_ text: String, symbol: String = "checkmark.circle.fill") {
        let message = ToastMessage(text: text, symbol: symbol)
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard !Task.isCancelled else { return }
            if self?.toast?.id == message.id { self?.toast = nil }
        }
    }

    // MARK: - Items (human actions)

    static let generatorHistoryLimit = 50

    /// Remember a generated value when the user copies or uses it. Repeats are not stored twice.
    func recordGenerated(_ value: String, kind: String) {
        guard state != nil, !value.isEmpty else { return }
        var history = state?.generatorHistory ?? []
        if history.first?.value == value { return }
        history.insert(GeneratedPasswordEntry(value: value, kind: kind), at: 0)
        state?.generatorHistory = Array(history.prefix(Self.generatorHistoryLimit))
        persist()
    }

    func generatedValue(id: UUID) -> String? {
        state?.generatorHistory?.first { $0.id == id }?.value
    }

    func clearGeneratorHistory() {
        guard state != nil else { return }
        state?.generatorHistory = nil
        addAudit(.itemUpdated, title: "Cleared generator history")
        persist()
    }

    static let watchtowerKeys: Set<String> = ["weak", "reused", "old", "missing2FA", "breached", "unsecured"]

    /// Hide or restore one Watchtower alert for one item.
    func setWatchtowerIgnored(itemID: UUID, key: String, ignored: Bool) -> Bool {
        guard Self.watchtowerKeys.contains(key), let index = state?.items.firstIndex(where: { $0.id == itemID }) else { return false }
        let fingerprint = state?.items[index].secretFingerprint
        var keys = Set(state?.items[index].watchtowerIgnored ?? [])
        // Ignores granted for an earlier secret must not be re-bound to the current one.
        if state?.items[index].watchtowerIgnoredFingerprint != fingerprint { keys.subtract(PasswordHealth.secretDependentChecks) }
        if ignored { keys.insert(key) } else { keys.remove(key) }
        state?.items[index].watchtowerIgnored = keys.isEmpty ? nil : keys.sorted()
        state?.items[index].watchtowerIgnoredFingerprint = keys.isEmpty ? nil : fingerprint
        let title = state?.items[index].title ?? ""
        addAudit(.itemUpdated, title: ignored ? "Ignored Watchtower alert" : "Restored Watchtower alert", detail: "\(title) · \(key)", vaultID: state?.items[index].vaultID, itemID: itemID)
        persist()
        return true
    }

    @discardableResult
    func upsertItem(_ item: Item) -> Item {
        guard var current = state else { return item }
        var incoming = item
        if incoming.totpSecret.lowercased().hasPrefix("otpauth://"), let parsed = TOTP.parseOTPAuth(incoming.totpSecret) {
            incoming.totpSecret = parsed.secret
            incoming.totpDigits = parsed.digits
            incoming.totpPeriod = parsed.period
            incoming.totpAlgorithm = parsed.algorithm
        }
        // Keep only the extra fields the item's type defines, so a type change cannot leave stray values.
        let validExtra = Set(incoming.type.extraFields.map(\.key))
        if let extra = incoming.extra {
            let pruned = extra.filter { validExtra.contains($0.key) && !$0.value.isEmpty }
            incoming.extra = pruned.isEmpty ? nil : pruned
        }
        let now = Date()
        let actorName = current.members.first(where: { $0.id == current.currentUserID })?.name ?? "You"
        let vaultTitle = vaultName(item.vaultID)
        if let index = current.items.firstIndex(where: { $0.id == item.id }) {
            let existing = current.items[index]
            incoming.createdAt = existing.createdAt
            incoming.createdBy = existing.createdBy.isEmpty ? "human" : existing.createdBy
            // Ignores are set only through setWatchtowerIgnored, never by an edited copy.
            incoming.watchtowerIgnored = existing.watchtowerIgnored
            incoming.watchtowerIgnoredFingerprint = existing.watchtowerIgnoredFingerprint
            incoming.attachments = existing.attachments
            incoming.passkeys = existing.passkeys
            incoming.updatedAt = now
            incoming.updatedBy = "human"
            incoming.deletedAt = existing.deletedAt
            incoming.version = existing.version + 1
            var history = existing.passwordHistory
            if !existing.password.isEmpty && existing.password != incoming.password {
                history.append(PasswordHistoryEntry(password: existing.password, changedAt: now))
            }
            let oldLicense = existing.extraValue("licenseKey")
            if existing.type == .softwareLicense && !oldLicense.isEmpty && oldLicense != incoming.extraValue("licenseKey") {
                history.append(PasswordHistoryEntry(password: oldLicense, changedAt: now))
            }
            if existing.type == .apiKey && !existing.apiKeySecret.isEmpty && existing.apiKeySecret != incoming.apiKeySecret {
                history.append(PasswordHistoryEntry(password: existing.apiKeySecret, changedAt: now))
            }
            if history.count > 20 { history.removeFirst(history.count - 20) }
            incoming.passwordHistory = history
            current.items[index] = incoming
            state = current
            addAudit(.itemUpdated, title: "Updated \(incoming.title)", detail: vaultTitle, actor: actorName, vaultID: incoming.vaultID, itemID: incoming.id)
        } else {
            incoming.createdAt = now
            incoming.updatedAt = now
            incoming.updatedBy = "human"
            if incoming.createdBy.isEmpty { incoming.createdBy = "human" }
            if incoming.version < 1 { incoming.version = 1 }
            incoming.deletedAt = nil
            incoming.attachments = nil
            incoming.passkeys = nil
            incoming.watchtowerIgnored = nil
            incoming.watchtowerIgnoredFingerprint = nil
            current.items.append(incoming)
            state = current
            addAudit(.itemCreated, title: "Added \(incoming.title)", detail: vaultTitle, actor: actorName, vaultID: incoming.vaultID, itemID: incoming.id)
        }
        addRecent(incoming.id)
        selectedItemID = incoming.id
        persist()
        return incoming
    }

    private func addRecent(_ id: UUID) {
        guard var current = state else { return }
        current.recentItemIDs.removeAll(where: { $0 == id })
        current.recentItemIDs.insert(id, at: 0)
        if current.recentItemIDs.count > 12 { current.recentItemIDs = Array(current.recentItemIDs.prefix(12)) }
        state = current
    }

    func toggleFavorite(_ id: UUID) {
        guard var current = state, let index = current.items.firstIndex(where: { $0.id == id }) else { return }
        current.items[index].isFavorite.toggle()
        state = current
        persist()
    }

    func togglePinned(_ id: UUID) {
        guard var current = state, let index = current.items.firstIndex(where: { $0.id == id }) else { return }
        current.items[index].isPinned.toggle()
        state = current
        persist()
    }

    func moveToTrash(_ id: UUID) {
        guard var current = state, let index = current.items.firstIndex(where: { $0.id == id }) else { return }
        let item = current.items[index]
        current.items[index].deletedAt = Date()
        current.items[index].updatedAt = Date()
        current.items[index].updatedBy = "human"
        current.items[index].version += 1
        state = current
        addAudit(.itemDeleted, title: "Moved \(item.title) to Trash", detail: vaultName(item.vaultID), vaultID: item.vaultID, itemID: item.id)
        if selectedItemID == id { selectedItemID = nil }
        persist()
        showToast("Moved to Trash", symbol: "trash.fill")
    }

    func restoreItem(_ id: UUID) {
        guard var current = state, let index = current.items.firstIndex(where: { $0.id == id }) else { return }
        let item = current.items[index]
        current.items[index].deletedAt = nil
        current.items[index].updatedAt = Date()
        current.items[index].version += 1
        state = current
        addAudit(.itemRestored, title: "Restored \(item.title)", detail: vaultName(item.vaultID), vaultID: item.vaultID, itemID: item.id)
        selectedItemID = id
        persist()
        showToast("Item restored", symbol: "arrow.uturn.backward")
    }

    func purgeItem(_ id: UUID) {
        guard var current = state, let item = current.items.first(where: { $0.id == id }) else { return }
        current.items.removeAll(where: { $0.id == id })
        current.recordTombstones([id])
        state = current
        deleteAttachmentFiles(of: [item])
        addAudit(.itemPurged, title: "Deleted \(item.title) permanently", detail: vaultName(item.vaultID), vaultID: item.vaultID)
        if selectedItemID == id { selectedItemID = nil }
        persist()
        showToast("Deleted permanently", symbol: "trash.fill")
    }

    func emptyTrash() {
        guard var current = state else { return }
        let deleted = current.items.filter { $0.isDeleted }
        guard !deleted.isEmpty else { return }
        current.items.removeAll(where: { $0.isDeleted })
        current.recordTombstones(deleted.map(\.id))
        state = current
        deleteAttachmentFiles(of: deleted)
        addAudit(.itemPurged, title: "Emptied Trash", detail: "\(deleted.count) items removed")
        selectedItemID = nil
        persist()
        showToast("Trash emptied", symbol: "trash.fill")
    }

    func copySecret(_ value: String, label: String, item: Item? = nil) {
        guard !value.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes([.string, NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")], owner: nil)
        pasteboard.setString(value, forType: .string)
        pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        let changeCount = pasteboard.changeCount
        lastSecretPasteboardChange = changeCount
        addAudit(.secretCopied, title: "Copied \(label)", detail: item?.title ?? "", vaultID: item?.vaultID, itemID: item?.id)
        persist()
        showToast("Copied \(label)", symbol: "doc.on.doc.fill")
        touch()
        let delay = settings.clipboardClearSeconds
        if delay > 0 {
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
                guard NSPasteboard.general.changeCount == changeCount else { return }
                NSPasteboard.general.clearContents()
                if self?.lastSecretPasteboardChange == changeCount { self?.lastSecretPasteboardChange = nil }
            }
        }
    }

    /// Returns a stored field value for reveal, copy, or editing. Never called from an agent request.
    func secretFieldValue(for item: Item, key: String) -> String? {
        if key.hasPrefix("url:") {
            let index = Int(key.dropFirst(4)) ?? -1
            guard index >= 0, index < item.urls.count else { return nil }
            return item.urls[index]
        }
        if key.hasPrefix("custom:") {
            let id = String(key.dropFirst(7))
            return item.customFields.first(where: { $0.id.uuidString.lowercased() == id.lowercased() || $0.id.uuidString == id.uppercased() })?.value
        }
        if key.hasPrefix("history:") {
            let id = String(key.dropFirst(8))
            return item.passwordHistory.first(where: { $0.id.uuidString.lowercased() == id.lowercased() || $0.id.uuidString == id.uppercased() })?.password
        }
        if key.hasPrefix("extra:") {
            let extraKey = String(key.dropFirst(6))
            guard item.type.extraFields.contains(where: { $0.key == extraKey }) else { return nil }
            return item.extraValue(extraKey)
        }
        switch key {
        case "title": return item.title
        case "username": return item.username
        case "password": return item.password
        case "notes": return item.notes
        case "totpSecret": return item.totpSecret
        case "apiKeyID": return item.apiKeyID
        case "apiKeySecret": return item.apiKeySecret
        case "apiBaseURL": return item.apiBaseURL
        case "environment": return item.environment
        case "cardholder": return item.cardholder
        case "cardNumber": return item.cardNumber
        case "cardExpiry": return item.cardExpiry
        case "cardCVV": return item.cardCVV
        case "fullName": return item.fullName
        case "email": return item.email
        case "phone": return item.phone
        case "address": return item.address
        case "sshPublicKey": return item.sshPublicKey
        case "sshPrivateKey": return item.sshPrivateKey
        default: return nil
        }
    }

    func secretFieldIsSecret(for item: Item, key: String) -> Bool {
        if key.hasPrefix("history:") { return true }
        if key.hasPrefix("extra:") { return item.type.extraFieldIsSecret(String(key.dropFirst(6))) }
        if key.hasPrefix("custom:") {
            let id = String(key.dropFirst(7))
            return item.customFields.first(where: { $0.id.uuidString.lowercased() == id.lowercased() || $0.id.uuidString == id.uppercased() })?.isSecret ?? false
        }
        if key.hasPrefix("url:") || key == "title" || key == "username" || key == "apiKeyID" || key == "apiBaseURL" || key == "environment" || key == "cardholder" || key == "cardExpiry" || key == "fullName" || key == "email" || key == "phone" || key == "address" || key == "sshPublicKey" { return false }
        return true
    }

    func revealField(itemID: UUID, key: String) -> String? {
        guard let item = item(id: itemID), let value = secretFieldValue(for: item, key: key), !value.isEmpty else { return nil }
        let label: String
        if key.hasPrefix("history:") { label = "old password" }
        else if key.hasPrefix("custom:") { label = "custom field" }
        else if key.hasPrefix("extra:") { label = item.type.extraFields.first(where: { "extra:" + $0.key == key })?.label.lowercased() ?? "field" }
        else { label = key }
        addAudit(.secretRevealed, title: "Revealed \(label)", detail: item.title, fields: [key], vaultID: item.vaultID, itemID: item.id)
        persist()
        return value
    }

    func totpCode(for itemID: UUID) -> (code: String, remaining: Int, period: Int)? {
        guard let item = item(id: itemID), !item.totpSecret.isEmpty else { return nil }
        let period = max(10, item.totpPeriod)
        guard let code = TOTP.code(secret: item.totpSecret, digits: item.totpDigits, period: period, algorithm: item.totpAlgorithm) else { return nil }
        return (code, TOTP.secondsRemaining(period: period), period)
    }

    // MARK: - Team (preview, local only)

    @discardableResult
    func addMember(name: String, email: String, role: MemberRole) -> Member? {
        guard var current = state else { return nil }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanName.isEmpty, cleanEmail.contains("@") else {
            showToast("Enter a name and a valid email", symbol: "exclamationmark.triangle.fill")
            return nil
        }
        if current.members.contains(where: { $0.email.lowercased() == cleanEmail }) {
            showToast("A member with this email already exists", symbol: "exclamationmark.triangle.fill")
            return nil
        }
        let palette = ["6BD586", "F2CF76", "A2BCFF", "C4A7FF", "F17471", "6BD5C8", "FFB86B", "96E3A6"]
        let color = palette[current.members.count % palette.count]
        let safeRole: MemberRole = role == .owner ? .member : role
        let member = Member(name: cleanName, email: cleanEmail, role: safeRole, colorHex: color)
        current.members.append(member)
        state = current
        addAudit(.memberAdded, title: "Added \(cleanName)", detail: "Role: \(safeRole.label) (preview data only)")
        persist()
        showToast("\(cleanName) added to the team", symbol: "person.badge.plus")
        return member
    }

    func updateMemberRole(id: UUID, role: MemberRole) {
        guard var current = state, let index = current.members.firstIndex(where: { $0.id == id }) else { return }
        guard current.members[index].role != .owner, role != .owner else { return }
        let old = current.members[index].role
        guard old != role else { return }
        let name = current.members[index].name
        current.members[index].role = role
        state = current
        addAudit(.memberUpdated, title: "Changed role for \(name)", detail: "\(old.label) to \(role.label) (preview data only)")
        persist()
    }

    func removeMember(id: UUID) {
        guard var current = state, let member = current.members.first(where: { $0.id == id }) else { return }
        guard member.id != current.currentUserID, member.role != .owner else { return }
        current.members.removeAll(where: { $0.id == id })
        for vaultIndex in current.vaults.indices {
            current.vaults[vaultIndex].shares.removeAll(where: { $0.memberID == id })
        }
        state = current
        addAudit(.memberRemoved, title: "Removed \(member.name)", detail: member.email)
        persist()
        showToast("\(member.name) removed", symbol: "person.badge.minus")
    }

    func setShare(vaultID: UUID, memberID: UUID, role: VaultRole?) {
        guard var current = state,
              let vaultIndex = current.vaults.firstIndex(where: { $0.id == vaultID }),
              let member = current.members.first(where: { $0.id == memberID }),
              memberID != current.currentUserID else { return }
        let vaultName = current.vaults[vaultIndex].name
        current.vaults[vaultIndex].shares.removeAll(where: { $0.memberID == memberID })
        if let role { current.vaults[vaultIndex].shares.append(VaultShare(memberID: memberID, role: role)) }
        state = current
        if let role {
            addAudit(.shareChanged, title: "Shared \(vaultName)", detail: "\(member.name) · \(role.label) (preview only, not enforced)", vaultID: vaultID)
        } else {
            addAudit(.shareChanged, title: "Removed access to \(vaultName)", detail: member.name, vaultID: vaultID)
        }
        persist()
    }

    // MARK: - Vaults

    static let vaultTints = ["7C9CFF", "5AC8FA", "64D2FF", "34C759", "FF9F0A", "FF6482", "BF8CFF", "A2BCFF"]

    @discardableResult
    func createVaultEntry(name: String, symbol: String = "lock.fill") -> Vault? {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard isUnlocked, var current = state, !trimmed.isEmpty, current.travelMode == nil else { return nil }
        let vault = Vault(name: trimmed, symbol: symbol, tintHex: Self.vaultTints[current.vaults.count % Self.vaultTints.count])
        current.vaults.append(vault)
        state = current
        _ = keyForVault(vault.id)
        addAudit(.settingsChanged, title: "Created vault \(trimmed)", vaultID: vault.id)
        persist()
        return vault
    }

    func renameVault(_ id: UUID, to name: String) -> Bool {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard var current = state, !trimmed.isEmpty, let index = current.vaults.firstIndex(where: { $0.id == id }) else { return false }
        let old = current.vaults[index].name
        current.vaults[index].name = trimmed
        state = current
        addAudit(.settingsChanged, title: "Renamed vault \(old) to \(trimmed)", vaultID: id)
        persist()
        return true
    }

    enum VaultDeleteError: LocalizedError {
        case notEmpty(Int), lastVault, travelMode
        var errorDescription: String? {
            switch self {
            case .notEmpty(let count): return "Move or delete the \(count) item\(count == 1 ? "" : "s") in this vault first (Trash included)."
            case .lastVault: return "You need at least one vault."
            case .travelMode: return "Turn off Travel Mode first."
            }
        }
    }

    func deleteVault(_ id: UUID) throws {
        guard var current = state, let vault = current.vaults.first(where: { $0.id == id }) else { return }
        guard current.travelMode == nil else { throw VaultDeleteError.travelMode }
        guard current.vaults.count > 1 else { throw VaultDeleteError.lastVault }
        let count = current.items.filter { $0.vaultID == id }.count
        guard count == 0 else { throw VaultDeleteError.notEmpty(count) }
        current.vaults.removeAll { $0.id == id }
        current.folders.removeAll { $0.vaultID == id }
        state = current
        vaultKeys[id] = nil
        addAudit(.settingsChanged, title: "Deleted vault \(vault.name)")
        persist()
    }

    // MARK: - Agent tokens

    private func ensureAgentInboxVault() -> UUID {
        guard var current = state else { return UUID() }
        if let existing = current.vaults.first(where: { $0.name == "Agent inbox" }) { return existing.id }
        let vault = Vault(name: "Agent inbox", symbol: "tray.fill", tintHex: "A2BCFF")
        current.vaults.append(vault)
        state = current
        _ = keyForVault(vault.id)
        return vault.id
    }

    func createAgentToken(name: String, vaultIDs: [UUID], template: TokenTemplate, expiresAt: Date?, allowWhileLocked: Bool, maxLeaseMinutes: Int) -> (token: AgentToken, secret: String)? {
        guard var current = state else { return nil }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            showToast("Enter a token name", symbol: "exclamationmark.triangle.fill")
            return nil
        }
        if template.canWrite {
            _ = ensureAgentInboxVault()
            current = state ?? current
        }
        let secret = PasswordGenerator.randomToken(prefix: "op")
        let prefix = String(secret.prefix(16))
        let token = AgentToken(
            name: cleanName,
            prefix: prefix,
            secretHash: VaultCrypto.sha256Hex(secret),
            template: template,
            vaultIDs: vaultIDs,
            createdAt: Date(),
            expiresAt: expiresAt,
            enabled: true,
            allowWhileLocked: allowWhileLocked,
            maxLeaseMinutes: max(15, min(1440, maxLeaseMinutes))
        )
        current.agentTokens.append(token)
        state = current
        let scope = vaultIDs.isEmpty ? (template.canWrite ? "Agent inbox + all vaults" : "All vaults") : "\(vaultIDs.count) vault\(vaultIDs.count == 1 ? "" : "s")"
        addAudit(.agentTokenCreated, title: "Created agent token", detail: "\(cleanName) · \(template.label) · \(scope)")
        persist()
        showToast("Agent token created", symbol: "key.horizontal.fill")
        return (token, secret)
    }

    func revokeAgentToken(id: UUID) {
        guard var current = state, let token = current.agentTokens.first(where: { $0.id == id }) else { return }
        current.agentTokens.removeAll(where: { $0.id == id })
        for index in current.agentLeases.indices where current.agentLeases[index].tokenID == id && current.agentLeases[index].revokedAt == nil {
            current.agentLeases[index].revokedAt = Date()
        }
        state = current
        retainedLeases = retainedLeases.filter { $0.value.tokenID != id }
        addAudit(.agentTokenRevoked, title: "Revoked agent token", detail: token.name)
        persist()
        if !isUnlocked && !needsLockedListener { stopAgentServer() }
        showToast("Token revoked", symbol: "key.slash.fill")
    }

    func revokeLease(id: UUID) {
        guard var current = state, let index = current.agentLeases.firstIndex(where: { $0.id == id }) else {
            if retainedLeases[id.uuidString] != nil {
                retainedLeases.removeValue(forKey: id.uuidString)
                recordActivityWhileLocked(kind: .agentLeaseEnded, title: "Ended agent lease while locked", detail: "", actor: "You", actorKind: "human", outcome: "revoked")
                if !needsLockedListener { stopAgentServer() }
            }
            return
        }
        guard current.agentLeases[index].revokedAt == nil else { return }
        let lease = current.agentLeases[index]
        current.agentLeases[index].revokedAt = Date()
        state = current
        retainedLeases.removeValue(forKey: id.uuidString)
        addAudit(.agentLeaseEnded, title: "Ended agent lease", detail: "\(lease.tokenName) · \(lease.itemTitles.joined(separator: ", "))", actorKind: "human", outcome: "revoked",
                 itemID: lease.itemIDs.first, relatedItemIDs: lease.itemIDs)
        persist()
        if !isUnlocked && !needsLockedListener { stopAgentServer() }
    }

    func revokeAllLeases() {
        guard isUnlocked else {
            retainedLeases = [:]
            setRevokeAllPending(true)
            stopAgentServer()
            return
        }
        revokeAllLeasesInternal()
        persist()
    }

    /// Recomputes the hash chain (newest first in the array) after events were removed or added.
    static func rechain(_ events: inout [AuditEvent]) {
        var previous = ""
        for index in events.indices.reversed() {
            events[index].prevHash = previous
            events[index].hash = events[index].computeHash(previous: previous)
            previous = events[index].hash
        }
    }

    func revokeAllLeasesInternal() {
        guard var current = state else { return }
        var changed = false
        for index in current.agentLeases.indices where current.agentLeases[index].revokedAt == nil {
            current.agentLeases[index].revokedAt = Date()
            current.agentLeases[index].secrets = [:]
            changed = true
        }
        if changed {
            state = current
            addAudit(.agentLeaseEnded, title: "Ended all agent leases", detail: "Panic lock", actorKind: "human", outcome: "revoked")
        }
        retainedLeases = [:]
    }

    // MARK: - Agent rules

    @discardableResult
    func createAgentRule(_ rule: AgentRule) -> AgentRule? {
        guard var current = state else { return nil }
        var incoming = rule
        let clean = incoming.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { showToast("Give the rule a name", symbol: "exclamationmark.triangle.fill"); return nil }
        incoming.name = clean
        incoming.createdAt = Date()
        incoming.updatedAt = Date()
        current.agentRules.append(incoming)
        state = current
        addAudit(.ruleChanged, title: "Added rule \(clean)", detail: ruleSummary(incoming))
        persist()
        showToast("Rule added", symbol: "checkmark.shield.fill")
        return incoming
    }

    func updateAgentRule(_ rule: AgentRule) {
        guard var current = state, let index = current.agentRules.firstIndex(where: { $0.id == rule.id }) else { return }
        var updated = rule
        updated.name = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !updated.name.isEmpty else { return }
        updated.updatedAt = Date()
        current.agentRules[index] = updated
        state = current
        addAudit(.ruleChanged, title: "Updated rule \(updated.name)", detail: ruleSummary(updated))
        persist()
    }

    func toggleAgentRule(id: UUID) {
        guard var current = state, let index = current.agentRules.firstIndex(where: { $0.id == id }) else { return }
        current.agentRules[index].enabled.toggle()
        current.agentRules[index].updatedAt = Date()
        let rule = current.agentRules[index]
        state = current
        addAudit(.ruleChanged, title: "\(rule.enabled ? "Enabled" : "Disabled") rule \(rule.name)", detail: ruleSummary(rule))
        persist()
    }

    func deleteAgentRule(id: UUID) {
        guard var current = state, let rule = current.agentRules.first(where: { $0.id == id }) else { return }
        current.agentRules.removeAll(where: { $0.id == id })
        state = current
        addAudit(.ruleChanged, title: "Deleted rule \(rule.name)", detail: ruleSummary(rule))
        persist()
        showToast("Rule deleted", symbol: "trash.fill")
    }

    func ruleSummary(_ rule: AgentRule) -> String {
        var parts: [String] = []
        parts.append(rule.actions.isEmpty ? "All actions" : rule.actions.map { $0.label }.joined(separator: ", "))
        if !rule.subjectTokenIDs.isEmpty {
            let names = rule.subjectTokenIDs.compactMap { id in state?.agentTokens.first(where: { $0.id == id })?.name }
            parts.append("Agents: \(names.joined(separator: ", "))")
        } else {
            parts.append("All agents")
        }
        if !rule.vaultIDs.isEmpty {
            let names = rule.vaultIDs.compactMap { id in vault(id: id)?.name }
            parts.append("Vaults: \(names.joined(separator: ", "))")
        }
        if !rule.itemTypes.isEmpty { parts.append("Types: \(rule.itemTypes.joined(separator: ", "))") }
        if let start = rule.windowStart, let end = rule.windowEnd {
            parts.append("Window \(Self.timeLabel(start)) to \(Self.timeLabel(end))")
        }
        if let limit = rule.dailyLimit { parts.append("After \(limit) actions today") }
        return parts.joined(separator: " · ")
    }

    static func timeLabel(_ minutes: Int) -> String {
        let normalized = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", normalized / 60, normalized % 60)
    }

    // MARK: - Settings

    func setAgentEnabled(_ enabled: Bool) {
        guard var current = state, current.settings.agentEnabled != enabled else { return }
        current.settings.agentEnabled = enabled
        state = current
        addAudit(.settingsChanged, title: enabled ? "Enabled agent access" : "Disabled agent access")
        persist()
        agentEnabledAtLastUnlock = enabled
        if !enabled { revokeAllLeasesInternal(); persist() }
        if enabled { startAgentServerIfNeeded() } else { retainedLeases = [:]; stopAgentServer(); startAgentServerIfNeeded() }
    }

    func setAutoLockMinutes(_ minutes: Int) {
        guard var current = state, current.settings.autoLockMinutes != minutes else { return }
        current.settings.autoLockMinutes = minutes
        state = current
        lastAutoLockMinutes = minutes
        addAudit(.settingsChanged, title: "Changed auto-lock", detail: minutes == 0 ? "Never" : "\(minutes) minutes")
        persist()
    }

    func setLockOnDisplaySleep(_ enabled: Bool) {
        guard var current = state, (current.settings.lockOnDisplaySleep != false) != enabled else { return }
        current.settings.lockOnDisplaySleep = enabled
        state = current
        addAudit(.settingsChanged, title: enabled ? "Lock when the display sleeps" : "Stay unlocked when the display sleeps")
        persist()
    }

    func setKeepInMenuBar(_ enabled: Bool) {
        guard var current = state, current.settings.keepInMenuBar != enabled else { return }
        current.settings.keepInMenuBar = enabled
        state = current
        addAudit(.settingsChanged, title: enabled ? "Keep OpenPassword in the menu bar" : "Quit after closing the window")
        persist()
        AppLifecycle.shared.notifyStoreChanged()
    }

    func setClipboardClearSeconds(_ seconds: Int) {
        guard var current = state, current.settings.clipboardClearSeconds != seconds else { return }
        current.settings.clipboardClearSeconds = seconds
        state = current
        addAudit(.settingsChanged, title: "Changed clipboard clear timer", detail: seconds == 0 ? "Never" : "\(seconds) seconds")
        persist()
    }

    // MARK: - Auto-lock and observers

    private func registerObservers() {
        guard observerTokens.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification]
        for name in names {
            let token = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isUnlocked else { return }
                    self.lock(reason: "Mac went to sleep or session left")
                }
            }
            observerTokens.append(token)
        }
        // Display sleep locks by default. The user can turn this off in Settings.
        let displaySleep = workspace.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isUnlocked, self.settings.lockOnDisplaySleep != false else { return }
                self.lock(reason: "Display went to sleep")
            }
        }
        observerTokens.append(displaySleep)
        let distributed = DistributedNotificationCenter.default()
        let screenLock = distributed.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isUnlocked else { return }
                self.lock(reason: "Screen locked")
            }
        }
        observerTokens.append(screenLock)
        let terminate = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.clearClipboardIfSecret()
            }
        }
        observerTokens.append(terminate)
    }

    private func startAutoLockTimer() {
        autoLockTimer?.invalidate()
        autoLockTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.autoLockTick()
            }
        }
    }

    private func systemIdleSeconds() -> TimeInterval {
        #if DEBUG
        if ProcessInfo.processInfo.environment["OPENPASSWORD_IGNORE_SYSTEM_IDLE"] == "1" { return 0 }
        #endif
        let anyEvent = CGEventType(rawValue: ~0)!
        let mouse = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved)
        let key = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        let click = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
        let any = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyEvent)
        let measured = min(mouse, key, click, any)
        return measured.isFinite && measured >= 0 && measured < 86_400 ? measured : 0
    }

    private func autoLockTick() {
        if isUnlocked {
            purgeExpiredLeases()
            let minutes = state?.settings.autoLockMinutes ?? lastAutoLockMinutes
            lastAutoLockMinutes = minutes
            guard minutes > 0 else { return }
            // Use real system idle time only. Moving the mouse, scrolling, or working in
            // another app counts as activity and must never lock the vault. The app-level
            // click timer is only a fallback if the system reports no idle value at all.
            let idle = systemIdleSeconds()
            if idle > Double(minutes) * 60 {
                lock(reason: "Auto-locked after inactivity")
            }
        } else if !retainedLeases.isEmpty {
            let now = Date()
            retainedLeases = retainedLeases.filter { $0.value.expiresAt > now && $0.value.revokedAt == nil }
            if !needsLockedListener && server != nil {
                stopAgentServer()
                notifyChange()
            }
        }
    }

    private func purgeExpiredLeases() {
        guard var current = state else { return }
        let now = Date()
        var changed = false
        for index in current.agentLeases.indices where current.agentLeases[index].revokedAt == nil && current.agentLeases[index].expiresAt <= now {
            current.agentLeases[index].revokedAt = now
            appendAudit(to: &current, kind: .agentLeaseEnded, title: "Agent lease expired", detail: current.agentLeases[index].tokenName, actor: "OpenPassword", actorKind: "system", outcome: "expired")
            changed = true
        }
        if changed {
            state = current
            persist()
        }
    }

    // MARK: - Agent server

    /// Agent access setting as of the last unlock. Settings are encrypted, so this is the
    /// only way to honour "agents off" while locked. nil until the first unlock.
    var agentEnabledAtLastUnlock: Bool?

    /// Hashes of usable agent tokens at lock time, so locked requests can be authenticated
    /// before the app notifies the user or holds the call. nil only before the first
    /// unlock (cold start); an empty array means no token may wait.
    @ObservationIgnored var lockedTokenHashes: [String]?
    @ObservationIgnored var lockedBrowserPairingHash: String?
    @ObservationIgnored var lockedAutoFillPairingHash: String?
    @ObservationIgnored var autoFillRefreshWork: DispatchWorkItem?
    @ObservationIgnored var hasUnlockedSinceLaunch = false
    @ObservationIgnored var browserSeenNonces: [String: Date] = [:]
    @ObservationIgnored var lastBrowserWindowOpen = Date.distantPast
    @ObservationIgnored var heldLockedRequests = 0
    /// Bumped when the agent server stops, so held locked calls end at once.
    @ObservationIgnored var lockedWaitGeneration = 0

    /// Keep a listener while locked so agents get the notify-and-wait unlock prompt and
    /// retained leases keep working. Before the first unlock it runs only when an agent
    /// bridge launched the app (`--background`).
    var needsLockedListener: Bool {
        !retainedLeases.isEmpty || (agentEnabledAtLastUnlock ?? AppLifecycle.shared.launchedInBackground) || browserPaired
    }

    func startAgentServerIfNeeded() {
        guard server == nil else { return }
        if isUnlocked {
            // The browser extension uses the same listener (BrowserBridge.swift).
            guard settings.agentEnabled || browserPaired else { return }
        } else {
            guard needsLockedListener else { return }
        }
        let portValue = isUnlocked ? settings.agentPort : 47820
        guard let port = UInt16(exactly: portValue) else {
            serverError = "Invalid port"
            serverRunning = false
            return
        }
        do {
            let newServer = AgentServer(port: port) { [weak self] request in
                guard let self else {
                    return AgentHTTPResponse.json(status: 503, object: ["error": "Vault unavailable"])
                }
                return await self.handleAgentRequest(request)
            }
            newServer.onStateChange = { [weak self] running, message in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.serverRunning = running
                    if let message {
                        self.serverError = message
                        self.server = nil
                    } else if running {
                        self.serverError = nil
                    }
                    self.notifyChange()
                }
            }
            server = newServer
            serverError = nil
            try newServer.start()
        } catch {
            server = nil
            serverRunning = false
            serverError = error.localizedDescription
            notifyChange()
        }
    }

    func stopAgentServer() {
        lockedWaitGeneration += 1
        server?.stop()
        server = nil
        serverRunning = false
        notifyChange()
    }

    // MARK: - Import and export

    func addImportedItems(_ items: [Item], source: String) {
        guard var current = state, !items.isEmpty else { return }
        let now = Date()
        var added: [Item] = []
        for var item in items {
            if item.vaultID.uuidString.isEmpty || vault(id: item.vaultID) == nil {
                item.vaultID = current.vaults.first?.id ?? item.vaultID
            }
            item.createdAt = now
            item.updatedAt = now
            item.createdBy = "import"
            item.updatedBy = "import"
            if item.version < 1 { item.version = 1 }
            added.append(item)
        }
        current.items.append(contentsOf: added)
        state = current
        addAudit(.importItems, title: "Imported \(added.count) item\(added.count == 1 ? "" : "s")", detail: source)
        persist()
    }

    func exportItemRows(includeTrashed: Bool = false) -> [Item] {
        includeTrashed ? (state?.items ?? []) : activeItems
    }
}

struct SealedItemCacheEntry {
    let item: Item
    let header: String
    let keyData: Data
    let sealed: EncryptedItem
}

struct SnapshotItemCacheEntry {
    let item: Item
    let dict: [String: Any]
}

struct HealthCacheEntry {
    let items: [Item]
    let breaches: [String: Int]
    let computedAt: Date
    let report: HealthReport
}
