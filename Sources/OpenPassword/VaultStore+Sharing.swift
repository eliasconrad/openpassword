import Foundation
import CryptoKit

/// Item sharing without a server.
/// A share is a file (`.opshare`) sealed with a random 256-bit key. The key is the share code
/// (`S1-…`), which the sender passes on through a different channel than the file.
/// Without the code the file is useless; with it, anyone can import the item, so the code is
/// treated like the password itself. The expiry date is bound into the ciphertext (AAD) and
/// checked on import. A copy that was already imported cannot be taken back.
struct SharePackage: Codable {
    var format: String = "openpassword-share"
    var version: Int = 1
    var id: String
    var createdAt: Date
    var expiresAt: Date
    var data: String
}

struct SharePayload: Codable {
    var item: Item
    var sharedBy: String
    var files: [SharedFile]
}

struct SharedFile: Codable {
    var name: String
    var mime: String
    var data: String
}

struct ShareCode {
    static let byteCount = 32
    let bytes: Data

    static func generate() -> ShareCode { ShareCode(bytes: VaultCrypto.randomBytes(byteCount)) }

    /// Base32 (Secret Key alphabet), grouped by 4, prefixed with S1.
    var display: String { display(prefix: "S1") }

    func display(prefix: String) -> String {
        var bits = 0, value = 0, out = ""
        for byte in bytes {
            value = (value << 8) | Int(byte)
            bits += 8
            while bits >= 5 {
                out.append(SecretKey.alphabet[(value >> (bits - 5)) & 31])
                bits -= 5
            }
        }
        if bits > 0 { out.append(SecretKey.alphabet[(value << (5 - bits)) & 31]) }
        let groups = stride(from: 0, to: out.count, by: 4).map { i -> String in
            let a = out.index(out.startIndex, offsetBy: i)
            return String(out[a..<out.index(a, offsetBy: min(4, out.count - i))])
        }
        return prefix + "-" + groups.joined(separator: "-")
    }

    init(bytes: Data) { self.bytes = bytes }

    init?(display: String, prefix: String = "S1") {
        var raw = display.uppercased().filter { $0.isLetter || $0.isNumber }
        let expected = (ShareCode.byteCount * 8 + 4) / 5
        if raw.count == expected + prefix.count, raw.hasPrefix(prefix) { raw.removeFirst(prefix.count) }
        guard raw.count == expected else { return nil }
        var bits = 0, value = 0
        var out = Data()
        for ch in raw {
            guard let index = SecretKey.alphabet.firstIndex(of: ch) else { return nil }
            value = (value << 5) | index
            bits += 5
            if bits >= 8 {
                out.append(UInt8((value >> (bits - 8)) & 0xFF))
                bits -= 8
            }
        }
        guard out.count == ShareCode.byteCount else { return nil }
        bytes = out
    }

    func key(shareID: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: bytes), salt: Data(shareID.utf8), info: Data("OpenPassword/share/v1".utf8), outputByteCount: 32)
    }
}

enum ShareError: LocalizedError {
    case locked, notFound, badFile, badCode, expired, tooLarge
    var errorDescription: String? {
        switch self {
        case .locked: return "Unlock the vault first."
        case .notFound: return "Item not found."
        case .badFile: return "This is not an OpenPassword share file."
        case .badCode: return "The share code does not match this file."
        case .expired: return "This share has expired. Ask the sender for a new one."
        case .tooLarge: return "Shared files can be up to 25 MB in total."
        }
    }
}

extension VaultStore {
    static func shareAAD(id: String, expiresAt: Date) -> Data? {
        let seconds = expiresAt.timeIntervalSince1970
        guard seconds.isFinite, seconds > 0, seconds < 32_503_680_000, let whole = Int(exactly: seconds.rounded(.down)) else { return nil }
        return Data("openpassword-share-v1|\(id)|\(whole)".utf8)
    }

    /// Builds the sealed share file for one item. Returns the file bytes and the share code.
    func makeShare(itemID: UUID, expiresInDays: Int, includeFiles: Bool) throws -> (file: Data, code: String) {
        guard isUnlocked, let original = item(id: itemID), !original.isDeleted else { throw ShareError.notFound }
        var copy = original
        copy.id = UUID()
        copy.passwordHistory = []
        copy.passkeys = nil
        copy.attachments = nil
        copy.watchtowerIgnored = nil
        copy.watchtowerIgnoredFingerprint = nil
        copy.isFavorite = false
        copy.isPinned = false
        copy.folderID = nil
        var files: [SharedFile] = []
        if includeFiles {
            var total = 0
            for attachment in original.attachments ?? [] {
                let (_, data) = try attachmentData(itemID: itemID, attachmentID: attachment.id)
                total += data.count
                guard total <= Self.maxAttachmentBytes else { throw ShareError.tooLarge }
                files.append(SharedFile(name: attachment.name, mime: attachment.mime, data: data.base64EncodedString()))
            }
        }
        let payload = SharePayload(item: copy, sharedBy: currentUserName, files: files)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let plain = try encoder.encode(payload)
        let id = UUID().uuidString.lowercased()
        let days = max(1, min(30, expiresInDays))
        let expires = Date().addingTimeInterval(TimeInterval(days * 86_400))
        let code = ShareCode.generate()
        guard let aad = Self.shareAAD(id: id, expiresAt: expires) else { throw ShareError.badFile }
        let sealed = try AES.GCM.seal(plain, using: code.key(shareID: id), authenticating: aad)
        guard let combined = sealed.combined else { throw ShareError.badFile }
        let package = SharePackage(id: id, createdAt: Date(), expiresAt: expires, data: combined.base64EncodedString())
        encoder.outputFormatting = [.sortedKeys]
        let file = try encoder.encode(package)
        addAudit(.shareChanged, title: "Shared \(original.title)", detail: "Share file, expires in \(days) day\(days == 1 ? "" : "s")\(files.isEmpty ? "" : ", \(files.count) file\(files.count == 1 ? "" : "s")")", fields: ["share"], vaultID: original.vaultID, itemID: original.id)
        persist()
        return (file, code.display)
    }

    /// Opens a share file with its code. Nothing is saved yet.
    static func openShare(file: Data, code: String, now: Date = Date()) throws -> (SharePackage, SharePayload) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let package = try? decoder.decode(SharePackage.self, from: file), package.format == "openpassword-share", package.version == 1,
              let combined = Data(base64Encoded: package.data) else { throw ShareError.badFile }
        guard let shareCode = ShareCode(display: code) else { throw ShareError.badCode }
        guard package.id.count <= 64, let aad = shareAAD(id: package.id, expiresAt: package.expiresAt) else { throw ShareError.badFile }
        guard let box = try? AES.GCM.SealedBox(combined: combined),
              let plain = try? AES.GCM.open(box, using: shareCode.key(shareID: package.id), authenticating: aad) else { throw ShareError.badCode }
        guard package.expiresAt > now else { throw ShareError.expired }
        guard let payload = try? decoder.decode(SharePayload.self, from: plain) else { throw ShareError.badFile }
        return (package, payload)
    }

    /// Saves a shared item into a vault of this Mac, with its files.
    @discardableResult
    func acceptShare(_ payload: SharePayload, intoVault vaultID: UUID) throws -> Item {
        guard isUnlocked, vault(id: vaultID) != nil else { throw ShareError.locked }
        // Build the item from an allowlist of fields. Nothing the sender controls beyond the
        // visible fields (history, passkeys, file keys, Watchtower ignores, IDs) is taken over.
        let shared = payload.item
        var incoming = Item(vaultID: vaultID, type: shared.type, title: String(shared.title.prefix(200)))
        incoming.username = shared.username
        incoming.password = shared.password
        incoming.urls = Array(shared.urls.prefix(20))
        incoming.notes = shared.notes
        incoming.totpSecret = shared.totpSecret
        incoming.totpAlgorithm = ["SHA1", "SHA256", "SHA512"].contains(shared.totpAlgorithm) ? shared.totpAlgorithm : "SHA1"
        incoming.totpDigits = [6, 8].contains(shared.totpDigits) ? shared.totpDigits : 6
        incoming.totpPeriod = (15...120).contains(shared.totpPeriod) ? shared.totpPeriod : 30
        incoming.apiKeyID = shared.apiKeyID
        incoming.apiKeySecret = shared.apiKeySecret
        incoming.apiBaseURL = shared.apiBaseURL
        incoming.environment = shared.environment
        incoming.cardholder = shared.cardholder
        incoming.cardNumber = shared.cardNumber
        incoming.cardExpiry = shared.cardExpiry
        incoming.cardCVV = shared.cardCVV
        incoming.fullName = shared.fullName
        incoming.email = shared.email
        incoming.phone = shared.phone
        incoming.address = shared.address
        incoming.sshPublicKey = shared.sshPublicKey
        incoming.sshPrivateKey = shared.sshPrivateKey
        incoming.customFields = shared.customFields.prefix(50).map { CustomField(label: $0.label, value: $0.value, isSecret: $0.isSecret) }
        incoming.tags = Array(shared.tags.prefix(20))
        incoming.extra = shared.extra
        incoming.createdBy = "share:" + String(payload.sharedBy.prefix(80))
        let saved = upsertItem(incoming)
        if !payload.files.isEmpty, var current = state, let index = current.items.firstIndex(where: { $0.id == saved.id }) {
            for file in payload.files {
                guard let data = Data(base64Encoded: file.data), data.count <= Self.maxAttachmentBytes else { continue }
                try storeAttachment(&current, index: index, name: file.name, data: data, mime: file.mime)
                current = state ?? current
            }
        }
        addAudit(.shareChanged, title: "Received \(saved.title)", detail: "Shared by \(payload.sharedBy)", fields: ["share"], vaultID: vaultID, itemID: saved.id)
        persist()
        return item(id: saved.id) ?? saved
    }
}
