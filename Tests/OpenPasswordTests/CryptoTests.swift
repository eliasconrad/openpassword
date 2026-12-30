import CryptoKit
import XCTest
@testable import OpenPassword

final class CryptoTests: XCTestCase {
    private let vaultID = "test-vault"
    private let secret = SecretKey.normalize("OP-ABCDE-FGHJK-LMNPQ-RSTUV-WXYZ2-3")!
    private let iterations = 100_000

    func testRootKeyRoundTrip() throws {
        let salt = VaultCrypto.newSalt()
        let root = VaultCrypto.newRootKey()
        let header = VaultCrypto.headerString(version: 2, kdf: "PBKDF2-HMAC-SHA256", iterations: iterations, salt: salt.base64EncodedString(), vaultID: vaultID)
        let master = try VaultCrypto.deriveMasterKey(password: "Correct-Horse-42!", salt: salt, iterations: iterations, secretKey: secret, vaultID: vaultID)
        let wrapped = try VaultCrypto.wrapRootKey(root, masterKey: master, header: header)
        let unwrapped = try VaultCrypto.unwrapRootKey(wrapped, masterKey: master, header: header)
        XCTAssertEqual(VaultCrypto.keyBytes(unwrapped), root)
    }

    func testWrongPasswordOrSecretKeyFails() throws {
        let salt = VaultCrypto.newSalt()
        let header = VaultCrypto.headerString(version: 2, kdf: "PBKDF2-HMAC-SHA256", iterations: iterations, salt: salt.base64EncodedString(), vaultID: vaultID)
        let master = try VaultCrypto.deriveMasterKey(password: "Correct-Horse-42!", salt: salt, iterations: iterations, secretKey: secret, vaultID: vaultID)
        let wrapped = try VaultCrypto.wrapRootKey(VaultCrypto.newRootKey(), masterKey: master, header: header)
        let wrongPassword = try VaultCrypto.deriveMasterKey(password: "Correct-Horse-43!", salt: salt, iterations: iterations, secretKey: secret, vaultID: vaultID)
        XCTAssertThrowsError(try VaultCrypto.unwrapRootKey(wrapped, masterKey: wrongPassword, header: header))
        let otherSecret = SecretKey.normalize("OP-ZZZZZ-FGHJK-LMNPQ-RSTUV-WXYZ2-3")!
        let wrongSecret = try VaultCrypto.deriveMasterKey(password: "Correct-Horse-42!", salt: salt, iterations: iterations, secretKey: otherSecret, vaultID: vaultID)
        XCTAssertThrowsError(try VaultCrypto.unwrapRootKey(wrapped, masterKey: wrongSecret, header: header))
    }

    func testTamperedHeaderFails() throws {
        let salt = VaultCrypto.newSalt()
        let header = VaultCrypto.headerString(version: 2, kdf: "PBKDF2-HMAC-SHA256", iterations: iterations, salt: salt.base64EncodedString(), vaultID: vaultID)
        let master = try VaultCrypto.deriveMasterKey(password: "Correct-Horse-42!", salt: salt, iterations: iterations, secretKey: secret, vaultID: vaultID)
        let wrapped = try VaultCrypto.wrapRootKey(VaultCrypto.newRootKey(), masterKey: master, header: header)
        // A downgraded iteration count changes the authenticated header.
        let downgraded = VaultCrypto.headerString(version: 2, kdf: "PBKDF2-HMAC-SHA256", iterations: 1_000, salt: salt.base64EncodedString(), vaultID: vaultID)
        XCTAssertThrowsError(try VaultCrypto.unwrapRootKey(wrapped, masterKey: master, header: downgraded))
    }

    func testItemBoundToItemAndVault() throws {
        let key = VaultCrypto.arbitraryKey(VaultCrypto.newRootKey())
        let header = "h"
        let item = Item(vaultID: UUID(), type: .login, title: "GitHub")
        let sealed = try VaultCrypto.sealItem(item, vaultKey: key, header: header)
        XCTAssertEqual(try VaultCrypto.openItem(sealed, itemID: item.id.uuidString, vaultKey: key, header: header).title, "GitHub")
        // Moving the ciphertext to another item ID must fail.
        XCTAssertThrowsError(try VaultCrypto.openItem(sealed, itemID: UUID().uuidString, vaultKey: key, header: header))
        let otherKey = VaultCrypto.arbitraryKey(VaultCrypto.newRootKey())
        XCTAssertThrowsError(try VaultCrypto.openItem(sealed, itemID: item.id.uuidString, vaultKey: otherKey, header: header))
    }

    func testSecretKeyNormalize() {
        XCTAssertNotNil(SecretKey.normalize(SecretKey.generate()))
        XCTAssertNil(SecretKey.normalize("OP-SHORT"))
        XCTAssertEqual(SecretKey.normalize("op-abcde-fghjk-lmnpq-rstuv-wxyz2-3"), secret)
    }

    func testTOTPRFC6238Vectors() {
        let t59 = Date(timeIntervalSince1970: 59)
        let t1111111109 = Date(timeIntervalSince1970: 1_111_111_109)
        let sha1 = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        let sha256 = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZA"
        let sha512 = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNA"
        XCTAssertEqual(TOTP.code(secret: sha1, at: t59, digits: 8, algorithm: "SHA1"), "94287082")
        XCTAssertEqual(TOTP.code(secret: sha256, at: t59, digits: 8, algorithm: "SHA256"), "46119246")
        XCTAssertEqual(TOTP.code(secret: sha512, at: t59, digits: 8, algorithm: "SHA512"), "90693936")
        XCTAssertEqual(TOTP.code(secret: sha1, at: t1111111109, digits: 8, algorithm: "SHA1"), "07081804")
        XCTAssertEqual(TOTP.code(secret: sha256, at: t1111111109, digits: 8, algorithm: "SHA-256"), "68084774")
        XCTAssertEqual(TOTP.code(secret: sha512, at: t1111111109, digits: 8, algorithm: "SHA512"), "25091201")
        // 6-digit output is the last 6 digits of the same truncation.
        XCTAssertEqual(TOTP.code(secret: sha1, at: t59, digits: 6, algorithm: "SHA1"), "287082")
    }
}
