import Foundation
import CryptoKit

// MARK: - Team

enum MemberRole: String, Codable, CaseIterable, Identifiable {
    case owner
    case admin
    case member
    case viewer

    var id: String { rawValue }

    var label: String {
        switch self {
        case .owner: return "Owner"
        case .admin: return "Admin"
        case .member: return "Member"
        case .viewer: return "Viewer"
        }
    }

    var rank: Int {
        switch self {
        case .owner: return 4
        case .admin: return 3
        case .member: return 2
        case .viewer: return 1
        }
    }
}

enum VaultRole: String, Codable, CaseIterable, Identifiable {
    case viewer
    case editor
    case manager

    var id: String { rawValue }

    var label: String {
        switch self {
        case .viewer: return "View only"
        case .editor: return "Edit items"
        case .manager: return "Manage vault"
        }
    }

    var summary: String {
        switch self {
        case .viewer: return "Can view and copy items"
        case .editor: return "Can add and edit items"
        case .manager: return "Can edit items and people"
        }
    }
}

struct Member: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var email: String
    var role: MemberRole
    var colorHex: String
    var createdAt: Date = Date()
    var lastActiveAt: Date?

    var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }.map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }
}

struct VaultShare: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var memberID: UUID
    var role: VaultRole
}

struct Vault: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var symbol: String
    var tintHex: String
    var shares: [VaultShare] = []
    var createdAt: Date = Date()
    /// Stays on the Mac while Travel Mode is on. nil = false.
    var safeForTravel: Bool?

    var isShared: Bool { !shares.isEmpty }
}

struct Folder: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var vaultID: UUID
}

// MARK: - Items

enum ItemType: String, Codable, CaseIterable, Identifiable {
    case login
    case password
    case apiKey
    case secureNote
    case creditCard
    case identity
    case sshKey
    case wifi
    case bankAccount
    case softwareLicense
    case server
    case database
    case document

    var id: String { rawValue }

    /// Type-specific fields stored in `Item.extra`. The same schema lives in app.js (TYPE_EXTRA).
    var extraFields: [ExtraFieldSpec] {
        switch self {
        case .wifi: return [.init("ssid", "Network name"), .init("security", "Security")]
        case .bankAccount: return [.init("bankName", "Bank"), .init("accountHolder", "Account holder"), .init("iban", "IBAN", secret: true), .init("bic", "BIC / SWIFT"), .init("pin", "PIN", secret: true)]
        case .softwareLicense: return [.init("product", "Product"), .init("licenseKey", "License key", secret: true), .init("licensedTo", "Licensed to"), .init("licenseEmail", "Registered email"), .init("productVersion", "Version")]
        case .server: return [.init("hostname", "Hostname"), .init("port", "Port")]
        case .database: return [.init("dbType", "Type"), .init("hostname", "Hostname"), .init("port", "Port"), .init("dbName", "Database")]
        default: return []
        }
    }

    func extraFieldIsSecret(_ key: String) -> Bool { extraFields.first(where: { $0.key == key })?.secret ?? false }

    var title: String {
        switch self {
        case .login: return "Login"
        case .password: return "Password"
        case .apiKey: return "API key"
        case .secureNote: return "Secure note"
        case .creditCard: return "Credit card"
        case .identity: return "Identity"
        case .sshKey: return "SSH key"
        case .wifi: return "Wi-Fi"
        case .bankAccount: return "Bank account"
        case .softwareLicense: return "Software license"
        case .server: return "Server"
        case .database: return "Database"
        case .document: return "Document"
        }
    }

    var pluralTitle: String {
        switch self {
        case .login: return "Logins"
        case .password: return "Passwords"
        case .apiKey: return "API keys"
        case .secureNote: return "Notes"
        case .creditCard: return "Cards"
        case .identity: return "Identities"
        case .sshKey: return "SSH keys"
        case .wifi: return "Wi-Fi networks"
        case .bankAccount: return "Bank accounts"
        case .softwareLicense: return "Software licenses"
        case .server: return "Servers"
        case .database: return "Databases"
        case .document: return "Documents"
        }
    }

    var symbol: String {
        switch self {
        case .login: return "globe"
        case .password: return "key.fill"
        case .apiKey: return "terminal.fill"
        case .secureNote: return "note.text"
        case .creditCard: return "creditcard.fill"
        case .identity: return "person.text.rectangle.fill"
        case .sshKey: return "chevron.left.forwardslash.chevron.right"
        case .wifi: return "wifi"
        case .bankAccount: return "building.columns.fill"
        case .softwareLicense: return "app.badge.checkmark"
        case .server: return "server.rack"
        case .database: return "cylinder.split.1x2.fill"
        case .document: return "doc.fill"
        }
    }

    var tintHex: String {
        switch self {
        case .login: return "A2BCFF"
        case .password: return "F2CF76"
        case .apiKey: return "6BD586"
        case .secureNote: return "C4A7FF"
        case .creditCard: return "F17471"
        case .identity: return "6BD5C8"
        case .sshKey: return "49C970"
        case .wifi: return "7FD4F5"
        case .bankAccount: return "E8B86B"
        case .softwareLicense: return "A2BCFF"
        case .server: return "8FA3B8"
        case .database: return "6BD5C8"
        case .document: return "D6D6D6"
        }
    }
}

struct ExtraFieldSpec: Hashable {
    let key: String
    let label: String
    let secret: Bool
    init(_ key: String, _ label: String, secret: Bool = false) { self.key = key; self.label = label; self.secret = secret }
}

/// A file stored with an item. The bytes live encrypted in `files/<id>.opf` under the data
/// folder, sealed with `fileKey`. The key sits inside the item, so it is protected by the
/// item's vault key and moves with the item.
struct ItemAttachment: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var size: Int
    var mime: String
    var addedAt: Date = Date()
    var fileKey: String
    var sha256: String
}

/// A WebAuthn credential (ES256) saved for a website, as the browser extension creates it.
struct StoredPasskey: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var rpID: String
    var rpName: String = ""
    var userName: String = ""
    var userDisplayName: String = ""
    /// base64url user handle given by the website.
    var userHandle: String
    /// base64url credential ID.
    var credentialID: String
    /// base64 raw P-256 private key.
    var privateKey: String
    var signCount: Int = 0
    var createdAt: Date = Date()
    var lastUsedAt: Date?
}

struct CustomField: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var label: String
    var value: String
    var isSecret: Bool = false
}

struct PasswordHistoryEntry: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var password: String
    var changedAt: Date
}

struct Item: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var vaultID: UUID
    var folderID: UUID?
    var type: ItemType
    var title: String
    var username: String = ""
    var password: String = ""
    var urls: [String] = []
    var notes: String = ""
    var totpSecret: String = ""
    var totpAlgorithm: String = "SHA1"
    var totpDigits: Int = 6
    var totpPeriod: Int = 30
    var apiKeyID: String = ""
    var apiKeySecret: String = ""
    var apiBaseURL: String = ""
    var environment: String = ""
    var cardholder: String = ""
    var cardNumber: String = ""
    var cardExpiry: String = ""
    var cardCVV: String = ""
    var fullName: String = ""
    var email: String = ""
    var phone: String = ""
    var address: String = ""
    var sshPublicKey: String = ""
    var sshPrivateKey: String = ""
    var customFields: [CustomField] = []
    var tags: [String] = []
    var isFavorite: Bool = false
    var isPinned: Bool = false
    var version: Int = 1
    var createdBy: String = ""
    var updatedBy: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?
    var expiresAt: Date?
    var passwordHistory: [PasswordHistoryEntry] = []
    /// Watchtower checks the user chose to ignore for this item ("weak", "reused", ...).
    /// Optional so that vault files written before this field still decode.
    var watchtowerIgnored: [String]?
    /// SHA-256 of the secret when the alerts were ignored. Secret-dependent ignores
    /// (weak, reused, breached, old) end when the secret changes. Never sent to the page.
    var watchtowerIgnoredFingerprint: String?
    /// Type-specific fields (see `ItemType.extraFields`). Optional so older vaults decode.
    var extra: [String: String]?
    /// Encrypted files. Changed only through the attachment actions, never by an edited copy.
    var attachments: [ItemAttachment]?
    /// Passkeys for this login. Changed only through the passkey actions.
    var passkeys: [StoredPasskey]?

    func extraValue(_ key: String) -> String { extra?[key] ?? "" }

    var isDeleted: Bool { deletedAt != nil }

    var primaryURL: String { urls.first ?? "" }

    /// The secret value used for strength and reuse checks.
    var secretFingerprint: String {
        SHA256.hash(data: Data(primarySecret.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    var primarySecret: String {
        switch type {
        case .login, .password, .wifi, .server, .database: return password
        case .apiKey: return apiKeySecret
        case .sshKey: return sshPrivateKey
        case .softwareLicense: return extraValue("licenseKey")
        case .secureNote, .creditCard, .identity, .bankAccount, .document: return ""
        }
    }

    var hasSecret: Bool { !primarySecret.isEmpty }

    var searchHaystack: String {
        [title, username, urls.joined(separator: " "), tags.joined(separator: " "), notes, type.title, email, apiKeyID, fullName,
         type.extraFields.filter { !$0.secret }.map { extraValue($0.key) }.joined(separator: " "),
         (attachments ?? []).map(\.name).joined(separator: " "), (passkeys ?? []).map(\.rpID).joined(separator: " ")]
            .joined(separator: " ")
            .lowercased()
    }

    func matches(_ query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return true }
        return searchHaystack.contains(needle)
    }
}

// MARK: - Agent access

enum TokenTemplate: String, Codable, CaseIterable, Identifiable {
    case metadata
    case useOnly
    case createRotate
    case full

    var id: String { rawValue }

    var label: String {
        switch self {
        case .metadata: return "Metadata only"
        case .useOnly: return "Use-only"
        case .createRotate: return "Create and rotate"
        case .full: return "Full access with reveal"
        }
    }

    var summary: String {
        switch self {
        case .metadata: return "Search titles and types. No secret access."
        case .useOnly: return "Use approved secrets through leases. Never sees values."
        case .createRotate: return "Use-only, plus create, update, rotate and trash items with approval."
        case .full: return "Everything above, plus reveal secrets after Touch ID confirmation."
        }
    }

    var showsDetailedMetadata: Bool { self != .metadata }
    var canUseSecrets: Bool { self != .metadata }
    var canWrite: Bool { self == .createRotate || self == .full }
    var canRevealSecrets: Bool { self == .full }
}

struct AgentToken: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var prefix: String
    var secretHash: String
    var template: TokenTemplate = .useOnly
    var vaultIDs: [UUID] = []
    var createdAt: Date = Date()
    var expiresAt: Date?
    var lastUsedAt: Date?
    var enabled: Bool = true
    var allowWhileLocked: Bool = false
    var maxLeaseMinutes: Int = 60

    var isAllVaults: Bool { vaultIDs.isEmpty }
    var isExpired: Bool {
        guard let expiresAt else { return false }
        return expiresAt <= Date()
    }
    var isUsable: Bool { enabled && !isExpired }
}

enum AgentAction: String, Codable, CaseIterable, Identifiable {
    case metadata
    case search
    case use
    case reveal
    case create
    case update
    case rotate
    case trash

    var id: String { rawValue }

    var label: String {
        switch self {
        case .metadata: return "View metadata"
        case .search: return "Search items"
        case .use: return "Use secrets"
        case .reveal: return "Reveal secrets"
        case .create: return "Create items"
        case .update: return "Update items"
        case .rotate: return "Rotate secrets"
        case .trash: return "Move to Trash"
        }
    }
}

enum RuleEffect: String, Codable, CaseIterable, Identifiable {
    case allow
    case ask
    case deny

    var id: String { rawValue }

    var label: String {
        switch self {
        case .allow: return "Allow"
        case .ask: return "Ask"
        case .deny: return "Deny"
        }
    }
}

struct AgentRule: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var enabled: Bool = true
    var effect: RuleEffect = .deny
    /// Empty means every agent token.
    var subjectTokenIDs: [UUID] = []
    /// Empty means every action.
    var actions: [AgentAction] = []
    /// Empty means every vault.
    var vaultIDs: [UUID] = []
    /// Empty means every item type.
    var itemTypes: [String] = []
    /// Daily window in minutes from local midnight. Supports overnight ranges (start > end).
    var windowStart: Int?
    var windowEnd: Int?
    /// When set, the rule applies only after this many matching actions today.
    var dailyLimit: Int?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    func matchesTime(_ date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let start = windowStart, let end = windowEnd else { return true }
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let minutes = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        if start == end { return true }
        if start < end { return minutes >= start && minutes < end }
        return minutes >= start || minutes < end
    }

    func matchesScope(tokenID: UUID, action: AgentAction, vaultID: UUID?, itemType: ItemType?) -> Bool {
        if !subjectTokenIDs.isEmpty && !subjectTokenIDs.contains(tokenID) { return false }
        if !actions.isEmpty && !actions.contains(action) { return false }
        if !vaultIDs.isEmpty {
            guard let vaultID, vaultIDs.contains(vaultID) else { return false }
        }
        if !itemTypes.isEmpty {
            guard let itemType, itemTypes.contains(itemType.rawValue) else { return false }
        }
        return true
    }
}

/// A deny rule captured when the vault locks, so a retained lease is still governed by it.
struct RetainedRuleCheck {
    var rule: AgentRule
    /// Matching uses already counted today at lock time.
    var baseline: Int
    /// Start of the day the baseline was counted.
    var day: Date
}

struct AgentLease: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var tokenID: UUID
    var tokenName: String
    var itemIDs: [UUID] = []
    var itemTitles: [String] = []
    var mode: String = "env"
    /// Environment variable name -> secret value. Encrypted inside the vault meta payload.
    var secrets: [String: String] = [:]
    var tokenHash: String
    var createdAt: Date = Date()
    var expiresAt: Date
    var allowWhileLocked: Bool = false
    var revokedAt: Date?
    var useCount: Int = 0

    var isActive: Bool { revokedAt == nil && expiresAt > Date() }
    var isExpired: Bool { expiresAt <= Date() }
}

// MARK: - Audit and activity

enum AuditKind: String, Codable {
    case unlock
    case lock
    case itemCreated
    case itemUpdated
    case itemDeleted
    case itemRestored
    case itemPurged
    case secretCopied
    case agentAccess
    case agentTokenCreated
    case agentTokenRevoked
    case memberAdded
    case memberUpdated
    case memberRemoved
    case shareChanged
    case settingsChanged
    case masterPasswordChanged
    case export
    // Added in OpenPassword 0.2
    case failedUnlock
    case secretRevealed
    case agentDenied
    case agentLease
    case agentLeaseUsed
    case agentLeaseEnded
    case agentCreate
    case agentUpdate
    case agentRotate
    case agentTrash
    case agentRuleBlocked
    case ruleChanged
    case importItems
    case breachCheck
    case biometricChanged
    // Browser extension (BrowserBridge.swift)
    case browserFill
    case browserSave
    case passkeyCreated
    case passkeyUsed

    var symbol: String {
        switch self {
        case .unlock: return "lock.open.fill"
        case .lock: return "lock.fill"
        case .itemCreated: return "plus"
        case .itemUpdated: return "pencil"
        case .itemDeleted: return "trash"
        case .itemRestored: return "arrow.uturn.backward"
        case .itemPurged: return "trash.fill"
        case .secretCopied: return "doc.on.doc"
        case .agentAccess: return "network"
        case .agentTokenCreated: return "key.horizontal.fill"
        case .agentTokenRevoked: return "key.slash.fill"
        case .memberAdded: return "person.badge.plus"
        case .memberUpdated: return "person.crop.circle.badge.checkmark"
        case .memberRemoved: return "person.badge.minus"
        case .shareChanged: return "person.2.fill"
        case .settingsChanged: return "gearshape"
        case .masterPasswordChanged: return "key.fill"
        case .export: return "square.and.arrow.up"
        case .failedUnlock: return "exclamationmark.triangle.fill"
        case .secretRevealed: return "eye.fill"
        case .agentDenied: return "xmark.shield.fill"
        case .agentLease: return "clock.badge.checkmark"
        case .agentLeaseUsed: return "bolt.fill"
        case .agentLeaseEnded: return "clock.badge.xmark"
        case .agentCreate: return "plus.circle.fill"
        case .agentUpdate: return "pencil.circle.fill"
        case .agentRotate: return "arrow.triangle.2.circlepath"
        case .agentTrash: return "trash.circle.fill"
        case .agentRuleBlocked: return "hand.raised.fill"
        case .ruleChanged: return "list.bullet.rectangle"
        case .importItems: return "square.and.arrow.down"
        case .breachCheck: return "shield.lefthalf.filled"
        case .biometricChanged: return "touchid"
        case .browserFill: return "safari"
        case .browserSave: return "square.and.arrow.down.on.square"
        case .passkeyCreated: return "person.badge.key.fill"
        case .passkeyUsed: return "person.badge.key"
        }
    }

    var tintHex: String {
        switch self {
        case .agentAccess, .agentTokenCreated, .agentTokenRevoked, .agentLease, .agentLeaseUsed, .browserFill, .passkeyUsed: return "A2BCFF"
        case .browserSave, .passkeyCreated: return "96E3A6"
        case .unlock, .itemRestored, .biometricChanged, .agentLeaseEnded: return "6BD586"
        case .itemDeleted, .itemPurged, .lock, .memberRemoved, .agentTokenRevoked, .failedUnlock, .agentDenied, .agentRuleBlocked, .agentTrash: return "F17471"
        case .shareChanged, .memberAdded, .memberUpdated, .secretCopied, .secretRevealed: return "F2CF76"
        case .agentCreate, .agentRotate, .breachCheck: return "96E3A6"
        case .ruleChanged: return "C4A7FF"
        default: return "AEAEAE"
        }
    }
}

struct AuditEvent: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var date: Date = Date()
    var kind: AuditKind
    var title: String
    var detail: String = ""
    var actor: String
    var vaultID: UUID?
    var itemID: UUID?
    var actorKind: String = "human"
    var outcome: String = "allowed"
    var reason: String = ""
    var tool: String = ""
    var clientName: String = ""
    var durationMs: Int?
    var ruleName: String = ""
    var fields: [String] = []
    /// Every item an event touched when it covers more than one (multi-item leases).
    /// `itemID` stays the first item. Optional so older logs decode unchanged.
    var relatedItemIDs: [UUID]?
    var prevHash: String = ""
    var hash: String = ""

    func computeHash(previous: String) -> String {
        var parts = [
            previous, String(Int(date.timeIntervalSince1970 * 1000)), kind.rawValue, title, detail,
            actor, actorKind, outcome, reason, tool, clientName, ruleName,
            vaultID?.uuidString ?? "", itemID?.uuidString ?? "", fields.joined(separator: ",")
        ]
        // Only appended when present, so hashes of events written before this field stay valid.
        if let related = relatedItemIDs, !related.isEmpty {
            parts.append(related.map(\.uuidString).joined(separator: ","))
        }
        let canonical = parts.joined(separator: "\u{1F}")
        let digest = SHA256.hash(data: Data(canonical.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Settings and state

struct AppSettings: Codable, Hashable {
    var autoLockMinutes: Int = 15
    var clipboardClearSeconds: Int = 30
    var agentEnabled: Bool = true
    var agentPort: Int = 47820
    var biometricUnlockEnabled: Bool = false
    var breachCheckOptIn: Bool = false
    /// Keep OpenPassword running in the menu bar after the main window closes so
    /// approval prompts can still appear for agents.
    var keepInMenuBar: Bool = true
    /// Lock when the display sleeps. Optional so vaults saved before this setting still
    /// decode; nil means on. Overnight agent runs use leases kept while locked instead.
    var lockOnDisplaySleep: Bool?
    /// macOS AutoFill shows OpenPassword logins above password fields. nil = on.
    var autofillSuggestionsSetting: Bool?
    var autofillSuggestions: Bool { autofillSuggestionsSetting ?? true }
}

struct AppState: Codable {
    var schemaVersion: Int = 2
    var currentUserID: UUID
    var members: [Member]
    var vaults: [Vault]
    var folders: [Folder]
    var items: [Item]
    var agentTokens: [AgentToken]
    var agentRules: [AgentRule] = []
    var agentLeases: [AgentLease] = []
    var auditEvents: [AuditEvent]
    var settings: AppSettings = AppSettings()
    var breachMatches: [String: Int] = [:]
    var breachCheckedAt: Date?
    var recentItemIDs: [UUID] = []
    /// Passwords copied or used from the generator, newest first (1Password keeps the same
    /// history, so a password that was never saved can still be found). Optional for old vaults.
    var generatorHistory: [GeneratedPasswordEntry]?
    /// Item IDs deleted for good, with the time, so sync does not bring them back. Kept 180 days.
    var purgedItemIDs: [String: Date]?
    /// Goes up when the root key or master password changes. Sync adopts the newer keys.
    var keyEpoch: Int?
    /// SHA-256 of the approved browser pairing secret. Only this Mac's record counts.
    var browserPairingHash: String?
    /// Approved pairing of the macOS AutoFill extension (hash of its secret).
    var autofillPairingHash: String?
    /// Hash of the root-key wrapping that was current when this metadata was sealed.
    var wrapDigest: String?
    /// Set while Travel Mode is on: the vaults that were taken off this Mac.
    var travelMode: TravelModeState?

    mutating func recordTombstones(_ ids: [UUID], at date: Date = Date()) {
        var stones = purgedItemIDs ?? [:]
        for id in ids { stones[id.uuidString] = date }
        let cutoff = date.addingTimeInterval(-180 * 86_400)
        stones = stones.filter { $0.value > cutoff }
        purgedItemIDs = stones.isEmpty ? nil : stones
    }
}

struct GeneratedPasswordEntry: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var value: String
    var kind: String
    var createdAt: Date = Date()
}

struct VaultMeta: Codable {
    var state: AppState
    /// base64 raw 32-byte keys per vault UUID.
    var vaultKeys: [String: String]
    /// Root keys from before the last rotations (newest first, max 5). Only a holder of the
    /// current root key can read them; sync uses them to merge copies written with old keys.
    var previousRootKeys: [String]?
}

// MARK: - Health

enum WatchFilter: String, CaseIterable, Identifiable, Hashable {
    case weak
    case reused
    case old
    case missing2FA
    case breached
    case unsecured

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weak: return "Weak"
        case .reused: return "Reused"
        case .old: return "Password age"
        case .missing2FA: return "2FA coverage"
        case .breached: return "Data breaches"
        case .unsecured: return "Unsecured sites"
        }
    }

    var sidebarTitle: String { title }

    var symbol: String {
        switch self {
        case .weak: return "exclamationmark.triangle.fill"
        case .reused: return "arrow.triangle.2.circlepath"
        case .old: return "clock.fill"
        case .missing2FA: return "iphone.gen3.badge.exclamationmark"
        case .breached: return "shield.lefthalf.filled"
        case .unsecured: return "lock.open.fill"
        }
    }

    var tintHex: String {
        switch self {
        case .weak: return "F17471"
        case .reused: return "F2CF76"
        case .old: return "A2BCFF"
        case .missing2FA: return "C4A7FF"
        case .breached: return "F17471"
        case .unsecured: return "F2CF76"
        }
    }

    var explanation: String {
        switch self {
        case .weak: return "Passwords that are easy to guess."
        case .reused: return "The same password is used on more than one item."
        case .old: return "Passwords that have not changed for more than a year."
        case .missing2FA: return "Logins without a one-time code set up."
        case .breached: return "Passwords found in known data breaches (HIBP k-anonymity)."
        case .unsecured: return "Logins that use an unencrypted http:// website."
        }
    }
}

struct HealthReport: Equatable {
    var weak: Set<UUID> = []
    var reused: Set<UUID> = []
    var old: Set<UUID> = []
    var missing2FA: Set<UUID> = []
    /// Setup guide for each login in `missing2FA` (2fa.directory documentation link).
    var twoFactorGuides: [UUID: String] = [:]
    var breached: Set<UUID> = []
    var unsecured: Set<UUID> = []
    var totalSecrets: Int = 0
    var totalLogins: Int = 0
    var score: Int = 100
    /// Alerts hidden by the user, per check. Not counted in the lists or the score.
    var ignoredCount: Int = 0

    var totalIssues: Int {
        weak.count + reused.count + old.count + missing2FA.count + breached.count + unsecured.count
    }

    func ids(for filter: WatchFilter) -> Set<UUID> {
        switch filter {
        case .weak: return weak
        case .reused: return reused
        case .old: return old
        case .missing2FA: return missing2FA
        case .breached: return breached
        case .unsecured: return unsecured
        }
    }

    func count(for filter: WatchFilter) -> Int {
        ids(for: filter).count
    }
}

enum PasswordStrength: Int, CaseIterable {
    case empty = 0
    case weak = 1
    case fair = 2
    case good = 3
    case strong = 4

    var label: String {
        switch self {
        case .empty: return "No password"
        case .weak: return "Weak"
        case .fair: return "Fair"
        case .good: return "Good"
        case .strong: return "Strong"
        }
    }

    var tintHex: String {
        switch self {
        case .empty: return "5C5C5C"
        case .weak: return "F17471"
        case .fair: return "F2CF76"
        case .good: return "96E3A6"
        case .strong: return "6BD586"
        }
    }

    var filledBars: Int { rawValue }
}

enum PasswordAssessment {
    private static let common = [
        "password", "passw0rd", "123456", "12345678", "123456789", "qwerty", "letmein",
        "welcome", "admin", "iloveyou", "sunshine", "monkey", "dragon", "abc123",
        "football", "baseball", "master", "login", "secret", "test", "demo",
    ]

    static func entropy(_ password: String) -> Double {
        guard !password.isEmpty else { return 0 }
        let lowered = password.lowercased()
        if common.contains(where: { lowered == $0 || lowered.hasPrefix($0) }) {
            return 18
        }
        var pool = 0.0
        if password.rangeOfCharacter(from: .lowercaseLetters) != nil { pool += 26 }
        if password.rangeOfCharacter(from: .uppercaseLetters) != nil { pool += 26 }
        if password.rangeOfCharacter(from: .decimalDigits) != nil { pool += 10 }
        if password.rangeOfCharacter(from: CharacterSet(charactersIn: "!@#$%^&*()-_=+[]{};:'\",.<>/?\\|`~")) != nil { pool += 32 }
        if password.unicodeScalars.contains(where: { $0.value > 0x7F }) { pool += 40 }
        if pool == 0 { pool = 26 }
        return Double(password.count) * log2(pool)
    }

    static func evaluate(_ password: String) -> PasswordStrength {
        guard !password.isEmpty else { return .empty }
        let lowered = password.lowercased()
        if common.contains(where: { lowered == $0 || lowered.hasPrefix($0) }) { return .weak }
        if password.count < 8 { return .weak }
        let bits = entropy(password)
        if bits < 40 { return .weak }
        if bits < 60 { return .fair }
        if bits < 80 { return .good }
        return .strong
    }
}

enum PasswordHealth {
    /// Checks whose result depends on the secret value; their ignores end when it changes.
    static let secretDependentChecks: Set<String> = ["weak", "reused", "breached", "old"]

    static func analyze(items: [Item], now: Date = Date(), breachMatches: [String: Int] = [:]) -> HealthReport {
        let active = items.filter { !$0.isDeleted }
        var report = HealthReport()
        report.totalLogins = active.filter { $0.type == .login }.count

        var secrets: [(id: UUID, value: String, type: ItemType)] = []
        for item in active where !item.primarySecret.isEmpty {
            secrets.append((item.id, item.primarySecret, item.type))
        }
        report.totalSecrets = secrets.count

        var groups: [String: [UUID]] = [:]
        for secret in secrets {
            if PasswordAssessment.evaluate(secret.value) == .weak {
                report.weak.insert(secret.id)
            }
            if secret.value.count >= 4 {
                groups[secret.value, default: []].append(secret.id)
            }
        }
        for (_, ids) in groups where ids.count > 1 {
            report.reused.formUnion(ids)
        }
        let yearAgo = now.addingTimeInterval(-365 * 24 * 60 * 60)
        for item in active where item.type == .login || item.type == .password {
            if !item.password.isEmpty && item.updatedAt < yearAgo {
                report.old.insert(item.id)
            }
        }
        // Only sites that offer one-time codes (2fa.directory) count: a site without 2FA is
        // not the user's fault.
        for item in active where item.type == .login && item.totpSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let site = TwoFactorDirectory.oneTimeCodeSite(for: item) else { continue }
            report.missing2FA.insert(item.id)
            if !site.documentation.isEmpty { report.twoFactorGuides[item.id] = site.documentation }
        }
        for item in active where item.type == .login {
            if (breachMatches[item.id.uuidString] ?? 0) > 0 {
                report.breached.insert(item.id)
            }
            let usesPlainHTTP = item.urls.contains { url in
                let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return trimmed.hasPrefix("http://")
            }
            if usesPlainHTTP { report.unsecured.insert(item.id) }
        }

        // Ignored alerts leave the lists and the score: the user accepted that risk.
        var ignored: [UUID: Set<String>] = [:]
        let secretDependent = Self.secretDependentChecks
        for item in active {
            guard var keys = item.watchtowerIgnored.map(Set.init), !keys.isEmpty else { continue }
            // An ignore was granted for one secret: a changed secret gets its alerts back.
            if item.watchtowerIgnoredFingerprint != item.secretFingerprint { keys.subtract(secretDependent) }
            if !keys.isEmpty { ignored[item.id] = keys }
        }
        if !ignored.isEmpty {
            var hidden = 0
            func kept(_ set: Set<UUID>, _ key: String) -> Set<UUID> {
                let result = set.filter { !(ignored[$0]?.contains(key) ?? false) }
                hidden += set.count - result.count
                return result
            }
            report.weak = kept(report.weak, "weak")
            report.reused = kept(report.reused, "reused")
            report.old = kept(report.old, "old")
            report.missing2FA = kept(report.missing2FA, "missing2FA")
            report.twoFactorGuides = report.twoFactorGuides.filter { report.missing2FA.contains($0.key) }
            report.breached = kept(report.breached, "breached")
            report.unsecured = kept(report.unsecured, "unsecured")
            report.ignoredCount = hidden
        }

        report.score = SecurityScore.vaultScore(secrets: secrets.map { secret in
            let strength = PasswordAssessment.evaluate(secret.value)
            let weakIgnored = strength == .weak && (ignored[secret.id]?.contains("weak") ?? false)
            return SecurityScore.SecretFacts(
                strength: weakIgnored ? .strong : strength,
                reused: report.reused.contains(secret.id),
                breached: report.breached.contains(secret.id),
                unsecured: report.unsecured.contains(secret.id),
                old: report.old.contains(secret.id),
                missing2FA: report.missing2FA.contains(secret.id)
            )
        })
        return report
    }
}

/// Open, documented security score (docs/SECURITY_SCORE.md). Each stored secret gets
/// 0-100 points; the vault score is their average, so it scales with vault size.
/// Missing 2FA costs points only on sites that offer one-time codes (2fa.directory list).
enum SecurityScore {
    struct SecretFacts {
        var strength: PasswordStrength
        var reused: Bool
        var breached: Bool
        var unsecured: Bool
        var old: Bool
        var missing2FA: Bool = false
    }

    static func points(_ facts: SecretFacts) -> Double {
        if facts.breached { return 0 }
        var value: Double
        switch facts.strength {
        case .empty: value = 0
        case .weak: value = 20
        case .fair: value = 55
        case .good: value = 80
        case .strong: value = 100
        }
        if facts.reused { value *= 0.5 }
        if facts.unsecured { value -= 20 }
        if facts.old { value -= 10 }
        if facts.missing2FA { value -= 10 }
        return max(0, min(100, value))
    }

    /// Returns 100 for a vault with no secrets: nothing is at risk.
    static func vaultScore(secrets: [SecretFacts]) -> Int {
        guard !secrets.isEmpty else { return 100 }
        let total = secrets.reduce(0) { $0 + points($1) }
        let score = Int((total / Double(secrets.count)).rounded())
        // 100 means nothing to fix: one weak password in a large vault must not round up to 100.
        return secrets.contains { points($0) < 100 } ? min(score, 99) : score
    }

    static func band(_ score: Int) -> String {
        switch score {
        case ..<40: return "Poor"
        case ..<60: return "Fair"
        case ..<80: return "Good"
        case ..<90: return "Very good"
        default: return "Excellent"
        }
    }
}

// MARK: - Navigation

enum SettingsTab: String, Hashable, CaseIterable {
    case workspace
    case security
    case about

    var title: String {
        switch self {
        case .workspace: return "Workspace"
        case .security: return "Security"
        case .about: return "About"
        }
    }
}

enum Route: Hashable {
    case home
    case allItems
    case favorites
    case generator
    case watchtower(WatchFilter?)
    case team
    case agentTokens
    case agentActivity
    case agentRules
    case mcpServer
    case audit
    case trash
    case settings(SettingsTab)

    var title: String {
        switch self {
        case .home: return "Home"
        case .allItems: return "All Items"
        case .favorites: return "Favorites"
        case .generator: return "Generator"
        case .watchtower(let filter): return filter?.title ?? "Watchtower"
        case .team: return "Team"
        case .agentTokens: return "Agent tokens"
        case .agentActivity: return "Agent activity"
        case .agentRules: return "Rules"
        case .mcpServer: return "MCP server"
        case .audit: return "Audit"
        case .trash: return "Trash"
        case .settings(let tab): return tab.title
        }
    }
}

struct TravelModeState: Codable, Hashable {
    var archiveID: String
    var enabledAt: Date
    var hiddenVaultNames: [String]
    var hiddenItemCount: Int
}
