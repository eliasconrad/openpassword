import Foundation
import CryptoKit
import CommonCrypto
import Security

enum VaultCryptoError: Error, Equatable {
    case invalidPassword
    case invalidSecretKey
    case corruptVault
    case cryptoFailure
    case kdfFailure
    case unsupportedVersion
    case invalidParameters
}

/// Version 2 vault envelope.
/// The master key (password + Secret Key) only wraps a random root key.
/// The root key decrypts the metadata payload and each vault key.
/// Each item is encrypted separately with its vault key.
struct VaultEnvelope: Codable {
    var version: Int = 2
    var kdf: String = "PBKDF2-HMAC-SHA256"
    var iterations: Int = VaultCrypto.defaultIterations
    var salt: String
    var vaultID: String
    var wrappedRoot: String
    var meta: String
    var items: [String: EncryptedItem] = [:]
    /// Root key wrapped by the one-time recovery code (optional).
    var recovery: String?
}

/// One-time recovery code: 32 characters from the Secret Key alphabet (160 bits).
/// It wraps the root key on its own, so it can reset a forgotten master password.
/// The Secret Key is still needed to set the new master password.
enum RecoveryCode {
    static let length = 32

    static func generate() -> String {
        var chars: [Character] = []
        for byte in VaultCrypto.randomBytes(length) { chars.append(SecretKey.alphabet[Int(byte) & 31]) }
        return display(String(chars))
    }

    static func normalize(_ input: String) -> String? {
        var raw = input.uppercased().filter { $0.isLetter || $0.isNumber }
        if raw.hasPrefix("R1") && raw.count == length + 2 { raw.removeFirst(2) }
        guard raw.count == length, raw.allSatisfy({ SecretKey.alphabet.contains($0) }) else { return nil }
        return raw
    }

    static func display(_ normalized: String) -> String {
        let groups = stride(from: 0, to: normalized.count, by: 4).map { start -> String in
            let a = normalized.index(normalized.startIndex, offsetBy: start)
            let b = normalized.index(a, offsetBy: min(4, normalized.count - start))
            return String(normalized[a..<b])
        }
        return "R1-" + groups.joined(separator: "-")
    }

    /// The key needs both the recovery code and the Secret Key, so a stolen code alone opens nothing.
    static func key(code normalized: String, secretKey: String, vaultID: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data((normalized + "|" + secretKey).utf8)), salt: Data(vaultID.utf8), info: Data("OpenPassword/recovery/v2".utf8), outputByteCount: 32)
    }

    static func aad(vaultID: String) -> Data { Data("openpassword-recovery-v2|\(vaultID)".utf8) }

    static func wrap(rootKey: SymmetricKey, code normalized: String, secretKey: String, vaultID: String) throws -> String {
        let sealed = try AES.GCM.seal(VaultCrypto.keyBytes(rootKey), using: key(code: normalized, secretKey: secretKey, vaultID: vaultID), authenticating: aad(vaultID: vaultID))
        guard let combined = sealed.combined else { throw VaultCryptoError.cryptoFailure }
        return combined.base64EncodedString()
    }

    static func unwrap(_ wrapped: String, code normalized: String, secretKey: String, vaultID: String) throws -> SymmetricKey {
        guard let data = Data(base64Encoded: wrapped), let box = try? AES.GCM.SealedBox(combined: data),
              let raw = try? AES.GCM.open(box, using: key(code: normalized, secretKey: secretKey, vaultID: vaultID), authenticating: aad(vaultID: vaultID)),
              raw.count == 32 else { throw VaultCryptoError.invalidPassword }
        return SymmetricKey(data: raw)
    }
}

struct EncryptedItem: Codable, Hashable {
    var vaultID: String
    var type: String
    var version: Int
    var data: String
}

enum SecretKey {
    static let alphabet = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ")
    static let length = 26
    static let prefix = "OP"

    static func generate() -> String {
        let bytes = VaultCrypto.randomBytes(length)
        var characters: [Character] = []
        for index in 0..<length {
            let value = Int(bytes[index]) % alphabet.count
            characters.append(alphabet[value])
        }
        let raw = String(characters)
        return "\(prefix)-" + format(raw)
    }

    static func format(_ raw: String) -> String {
        var groups: [String] = []
        var current = ""
        for character in raw {
            current.append(character)
            if current.count == 5 {
                groups.append(current)
                current = ""
            }
        }
        if !current.isEmpty { groups.append(current) }
        return groups.joined(separator: "-")
    }

    /// Accepts dashed or undashed input, with or without the OP prefix.
    static func normalize(_ input: String) -> String? {
        var cleaned = input.uppercased().filter { $0.isLetter || $0.isNumber }
        if cleaned.hasPrefix(prefix) { cleaned.removeFirst(prefix.count) }
        guard cleaned.count == length else { return nil }
        guard cleaned.allSatisfy({ alphabet.contains($0) }) else { return nil }
        return cleaned
    }

    static func display(_ normalized: String) -> String {
        "\(prefix)-" + format(normalized)
    }
}

enum VaultCrypto {
    static let defaultIterations = 600_000
    static let minimumIterations = 100_000
    static let maximumIterations = 5_000_000

    static func randomBytes(_ count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        if SecRandomCopyBytes(kSecRandomDefault, count, &bytes) != errSecSuccess {
            var generator = SystemRandomNumberGenerator()
            for index in 0..<count {
                bytes[index] = UInt8.random(in: 0...255, using: &generator)
            }
        }
        return Data(bytes)
    }

    static func newSalt() -> Data {
        randomBytes(16)
    }

    static func newRootKey() -> Data {
        randomBytes(32)
    }

    static func normalizePassword(_ password: String) -> String {
        password.trimmingCharacters(in: .whitespacesAndNewlines).decomposedStringWithCompatibilityMapping
    }

    static func pbkdf2(password: String, salt: Data, iterations: Int) throws -> Data {
        guard iterations >= minimumIterations, iterations <= maximumIterations else {
            throw VaultCryptoError.invalidParameters
        }
        let passwordByteCount = password.utf8.count
        let saltBytes = Array(salt)
        var derived = [UInt8](repeating: 0, count: 32)
        let status = password.withCString { passwordPointer in
            saltBytes.withUnsafeBufferPointer { saltBuffer in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordPointer,
                    passwordByteCount,
                    saltBuffer.baseAddress,
                    saltBytes.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    &derived,
                    derived.count
                )
            }
        }
        guard status == kCCSuccess else { throw VaultCryptoError.kdfFailure }
        return Data(derived)
    }

    private static func xor(_ lhs: Data, _ rhs: Data) -> Data {
        let a = [UInt8](lhs)
        let b = [UInt8](rhs)
        guard a.count == b.count else { return Data() }
        var out = [UInt8](repeating: 0, count: a.count)
        for index in 0..<a.count { out[index] = a[index] ^ b[index] }
        return Data(out)
    }

    /// Two-secret key derivation: PBKDF2(password) XOR HKDF(Secret Key, vault ID).
    static func deriveMasterKey(password: String, salt: Data, iterations: Int, secretKey: String, vaultID: String) throws -> SymmetricKey {
        guard let normalizedSecret = SecretKey.normalize(secretKey) else {
            throw VaultCryptoError.invalidSecretKey
        }
        let passwordBytes = try pbkdf2(password: normalizePassword(password), salt: salt, iterations: iterations)
        let secretPart = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(normalizedSecret.utf8)),
            salt: Data(vaultID.utf8),
            info: Data("OpenPassword/2SKD/v2".utf8),
            outputByteCount: 32
        )
        let secretBytes = secretPart.withUnsafeBytes { Data($0) }
        let combined = xor(passwordBytes, secretBytes)
        guard combined.count == 32 else { throw VaultCryptoError.cryptoFailure }
        return SymmetricKey(data: combined)
    }

    // MARK: - Authenticated envelope binding

    static func headerString(version: Int, kdf: String, iterations: Int, salt: String, vaultID: String) -> String {
        "openpassword|v=\(version)|kdf=\(kdf)|iter=\(iterations)|salt=\(salt)|vault=\(vaultID)"
    }

    static func headerString(_ envelope: VaultEnvelope) -> String {
        headerString(version: envelope.version, kdf: envelope.kdf, iterations: envelope.iterations, salt: envelope.salt, vaultID: envelope.vaultID)
    }

    private static func seal(_ plaintext: Data, key: SymmetricKey, aad: Data) throws -> String {
        do {
            let sealed = try AES.GCM.seal(plaintext, using: key, authenticating: aad)
            guard let combined = sealed.combined else { throw VaultCryptoError.cryptoFailure }
            return combined.base64EncodedString()
        } catch {
            throw VaultCryptoError.cryptoFailure
        }
    }

    private static func open(_ base64: String, key: SymmetricKey, aad: Data) throws -> Data {
        guard let combined = Data(base64Encoded: base64) else { throw VaultCryptoError.corruptVault }
        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            return try AES.GCM.open(box, using: key, authenticating: aad)
        } catch {
            throw VaultCryptoError.invalidPassword
        }
    }

    static func wrapRootKey(_ rootKey: Data, masterKey: SymmetricKey, header: String) throws -> String {
        try seal(rootKey, key: masterKey, aad: Data((header + "|root").utf8))
    }

    static func unwrapRootKey(_ wrapped: String, masterKey: SymmetricKey, header: String) throws -> SymmetricKey {
        let data = try open(wrapped, key: masterKey, aad: Data((header + "|root").utf8))
        guard data.count == 32 else { throw VaultCryptoError.corruptVault }
        return SymmetricKey(data: data)
    }

    static func arbitraryKey(_ data: Data) -> SymmetricKey { SymmetricKey(data: data) }

    static func keyBytes(_ key: SymmetricKey) -> Data {
        key.withUnsafeBytes { Data($0) }
    }

    // MARK: - Meta payload

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    static func sealMeta(_ meta: VaultMeta, rootKey: SymmetricKey, header: String) throws -> String {
        let plaintext = try encoder().encode(meta)
        return try seal(plaintext, key: rootKey, aad: Data((header + "|meta").utf8))
    }

    static func openMeta(_ base64: String, rootKey: SymmetricKey, header: String) throws -> VaultMeta {
        let plaintext = try open(base64, key: rootKey, aad: Data((header + "|meta").utf8))
        do {
            return try decoder().decode(VaultMeta.self, from: plaintext)
        } catch {
            throw VaultCryptoError.corruptVault
        }
    }

    // MARK: - Items

    static func itemAAD(header: String, itemID: String, vaultID: String, type: String, version: Int) -> Data {
        Data((header + "|item|\(itemID)|\(vaultID)|\(type)|v\(version)").utf8)
    }

    static func sealItem(_ item: Item, vaultKey: SymmetricKey, header: String) throws -> EncryptedItem {
        let entry = EncryptedItem(vaultID: item.vaultID.uuidString, type: item.type.rawValue, version: item.version, data: "")
        let plaintext = try encoder().encode(item)
        let aad = itemAAD(header: header, itemID: item.id.uuidString, vaultID: entry.vaultID, type: entry.type, version: entry.version)
        let sealed = try seal(plaintext, key: vaultKey, aad: aad)
        return EncryptedItem(vaultID: entry.vaultID, type: entry.type, version: entry.version, data: sealed)
    }

    static func openItem(_ entry: EncryptedItem, itemID: String, vaultKey: SymmetricKey, header: String) throws -> Item {
        let aad = itemAAD(header: header, itemID: itemID, vaultID: entry.vaultID, type: entry.type, version: entry.version)
        let plaintext = try open(entry.data, key: vaultKey, aad: aad)
        do {
            let item = try decoder().decode(Item.self, from: plaintext)
            guard item.id.uuidString == itemID,
                  item.vaultID.uuidString == entry.vaultID,
                  item.type.rawValue == entry.type,
                  item.version == entry.version else {
                throw VaultCryptoError.corruptVault
            }
            return item
        } catch let error as VaultCryptoError {
            throw error
        } catch {
            throw VaultCryptoError.corruptVault
        }
    }

    static func sha256Hex(_ string: String) -> String {
        SHA256.hash(data: Data(string.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sha1Hex(_ data: Data) -> String {
        Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count else { return false }
        var difference: UInt8 = 0
        for index in 0..<a.count { difference |= a[index] ^ b[index] }
        return difference == 0
    }
}

// MARK: - TOTP

enum TOTP {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")

    static func base32Decode(_ input: String) -> Data? {
        let cleaned = input.uppercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "=" }
        guard !cleaned.isEmpty else { return nil }
        var buffer: UInt64 = 0
        var bits = 0
        var output = [UInt8]()
        for character in cleaned {
            guard let index = alphabet.firstIndex(of: character) else { return nil }
            buffer = (buffer << 5) | UInt64(index)
            bits += 5
            if bits >= 8 {
                bits -= 8
                output.append(UInt8((buffer >> UInt64(bits)) & 0xFF))
            }
        }
        return Data(output)
    }

    private static func truncate(_ hash: [UInt8], digits: Int) -> String {
        guard hash.count == 20 || hash.count == 32 || hash.count == 64 else { return "" }
        let offset = Int(hash[hash.count - 1] & 0x0F)
        guard offset + 4 <= hash.count else { return "" }
        let binary = (UInt32(hash[offset] & 0x7F) << 24)
            | (UInt32(hash[offset + 1]) << 16)
            | (UInt32(hash[offset + 2]) << 8)
            | UInt32(hash[offset + 3])
        let safeDigits = max(6, min(8, digits))
        var modulo: UInt32 = 1_000_000
        for _ in 6..<safeDigits { modulo *= 10 }
        if safeDigits == 8 { modulo = 100_000_000 }
        let value = binary % modulo
        return String(format: "%0\(safeDigits)u", value)
    }

    static func code(secret: String, at date: Date = Date(), digits: Int = 6, period: Int = 30, algorithm: String = "SHA1") -> String? {
        guard let secretData = base32Decode(secret), !secretData.isEmpty, period > 0 else { return nil }
        let counter = UInt64(max(0, Int(date.timeIntervalSince1970) / period))
        var bigEndianCounter = counter.bigEndian
        let counterData = withUnsafeBytes(of: &bigEndianCounter) { Data($0) }
        let key = SymmetricKey(data: secretData)
        let hash: [UInt8]
        switch algorithm.uppercased().replacingOccurrences(of: "-", with: "") {
        case "SHA256":
            hash = Array(HMAC<SHA256>.authenticationCode(for: counterData, using: key))
        case "SHA512":
            hash = Array(HMAC<SHA512>.authenticationCode(for: counterData, using: key))
        default:
            hash = Array(HMAC<Insecure.SHA1>.authenticationCode(for: counterData, using: key))
        }
        let result = truncate(hash, digits: digits)
        return result.isEmpty ? nil : result
    }

    static func secondsRemaining(at date: Date = Date(), period: Int = 30) -> Int {
        let safePeriod = max(1, period)
        let seconds = Int(date.timeIntervalSince1970)
        return safePeriod - (seconds % safePeriod)
    }

    struct ParsedURI {
        var secret: String
        var digits: Int
        var period: Int
        var algorithm: String
        var issuer: String
        var account: String
    }

    static func parseOTPAuth(_ raw: String) -> ParsedURI? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("otpauth://") else { return nil }
        guard let components = URLComponents(string: trimmed), components.host?.lowercased() == "totp" else { return nil }
        var items: [String: String] = [:]
        for item in components.queryItems ?? [] {
            if let value = item.value { items[item.name.lowercased()] = value }
        }
        guard let secret = items["secret"], base32Decode(secret) != nil else { return nil }
        let digits = max(6, min(8, Int(items["digits"] ?? "6") ?? 6))
        let period = max(10, min(120, Int(items["period"] ?? "30") ?? 30))
        let rawAlgorithm = (items["algorithm"] ?? "SHA1").uppercased().replacingOccurrences(of: "-", with: "")
        let algorithm = ["SHA1", "SHA256", "SHA512"].contains(rawAlgorithm) ? rawAlgorithm : "SHA1"
        let label = (components.path.removingPercentEncoding ?? components.path).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let parts = label.split(separator: ":", maxSplits: 1).map(String.init)
        let issuer = items["issuer"] ?? (parts.count > 1 ? parts[0] : "")
        let account = parts.count > 1 ? parts[1] : label
        return ParsedURI(secret: secret, digits: digits, period: period, algorithm: algorithm, issuer: issuer, account: account)
    }
}
