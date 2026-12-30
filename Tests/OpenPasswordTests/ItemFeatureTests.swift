import XCTest
@testable import OpenPassword

/// New item types, encrypted attachments and page redaction.
@MainActor
final class ItemFeatureTests: XCTestCase {
    private let password = "Correct-Horse-42!"
    private var dataDir: URL!
    private var store: VaultStore!

    override func setUp() async throws {
        dataDir = FileManager.default.temporaryDirectory.appendingPathComponent("op-items-\(UUID().uuidString)", isDirectory: true)
        setenv("OPENPASSWORD_DATA_DIR", dataDir.path, 1)
        setenv("OPENPASSWORD_IGNORE_SYSTEM_IDLE", "1", 1)
        store = VaultStore()
        XCTAssertTrue(store.createVault(password: password, demo: false))
        store.stopAgentServer()
    }

    override func tearDown() async throws {
        if let store, !store.vaultID.isEmpty {
            KeychainStore.delete(account: KeychainStore.secretKeyAccount(store.vaultID))
            KeychainStore.delete(account: KeychainStore.biometricRootAccount(store.vaultID))
        }
        store = nil
        try? FileManager.default.removeItem(at: dataDir)
        unsetenv("OPENPASSWORD_DATA_DIR")
    }

    private func newItem(_ type: ItemType, title: String) -> Item {
        Item(vaultID: store.vaults[0].id, type: type, title: title)
    }

    private func snapshotText() throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: store.webSnapshot()), as: UTF8.self)
    }

    func testBankAccountSecretsStayOutOfSnapshotAndSurviveReload() throws {
        var bank = newItem(.bankAccount, title: "Main account")
        bank.extra = ["bankName": "Sparkasse", "iban": "DE89370400440532013000", "pin": "4711", "bogus": "x"]
        let saved = store.upsertItem(bank)
        XCTAssertNil(saved.extra?["bogus"], "unknown extra keys are pruned")
        let text = try snapshotText()
        XCTAssertTrue(text.contains("Sparkasse"))
        XCTAssertFalse(text.contains("DE89370400440532013000"), "IBAN leaked to the page")
        XCTAssertFalse(text.contains("4711"), "PIN leaked to the page")
        XCTAssertEqual(store.secretFieldValue(for: saved, key: "extra:iban"), "DE89370400440532013000")
        XCTAssertTrue(store.secretFieldIsSecret(for: saved, key: "extra:pin"))
        XCTAssertFalse(store.secretFieldIsSecret(for: saved, key: "extra:bankName"))
        store.lock()
        XCTAssertTrue(store.unlock(password: password, secretKeyInput: nil))
        XCTAssertEqual(store.item(id: saved.id)?.extraValue("pin"), "4711")
    }

    func testTypeChangePrunesFieldsOfTheOldType() throws {
        var license = newItem(.softwareLicense, title: "Editor")
        license.extra = ["product": "Editor", "licenseKey": "AAAA-BBBB-CCCC"]
        var saved = store.upsertItem(license)
        saved.type = .wifi
        let changed = store.upsertItem(saved)
        XCTAssertNil(changed.extra?["licenseKey"], "a secret of the old type must not stay as an unknown key")
        XCTAssertFalse(try snapshotText().contains("AAAA-BBBB-CCCC"))
    }

    func testLicenseKeyCountsAsPrimarySecretAndKeepsHistory() throws {
        var license = newItem(.softwareLicense, title: "IDE")
        license.extra = ["licenseKey": "KEY-ONE"]
        var saved = store.upsertItem(license)
        XCTAssertEqual(saved.primarySecret, "KEY-ONE")
        saved.extra?["licenseKey"] = "KEY-TWO"
        let updated = store.upsertItem(saved)
        XCTAssertEqual(updated.passwordHistory.last?.password, "KEY-ONE")
    }

    func testAttachmentIsEncryptedOnDiskAndRoundTrips() throws {
        let item = store.upsertItem(newItem(.document, title: "Passport"))
        let plain = Data("passport scan bytes \(UUID().uuidString)".utf8)
        let source = dataDir.appendingPathComponent("scan.pdf")
        try plain.write(to: source)
        let attachment = try store.addAttachment(itemID: item.id, fileURL: source)
        let onDisk = try Data(contentsOf: store.attachmentURL(attachment.id))
        XCTAssertNil(onDisk.range(of: plain), "attachment stored in plain text")
        XCTAssertEqual(try store.attachmentData(itemID: item.id, attachmentID: attachment.id).1, plain)
        // The page sees name and size, never the file key.
        let text = try snapshotText()
        XCTAssertTrue(text.contains("scan.pdf"))
        XCTAssertFalse(text.contains(attachment.fileKey))
        // An edit from the page (without attachments) keeps the file.
        var edited = try XCTUnwrap(store.item(id: item.id))
        edited.attachments = nil
        edited.notes = "Valid until 2030"
        store.upsertItem(edited)
        XCTAssertEqual(store.item(id: item.id)?.attachments?.count, 1)
        // Survives lock and unlock.
        store.lock()
        XCTAssertTrue(store.unlock(password: password, secretKeyInput: nil))
        XCTAssertEqual(try store.attachmentData(itemID: item.id, attachmentID: attachment.id).1, plain)
        // Tampering is detected.
        var tampered = onDisk
        tampered[tampered.count - 1] ^= 0xFF
        try tampered.write(to: store.attachmentURL(attachment.id))
        XCTAssertThrowsError(try store.attachmentData(itemID: item.id, attachmentID: attachment.id))
        // Purge deletes the file.
        store.moveToTrash(item.id)
        store.purgeItem(item.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.attachmentURL(attachment.id).path))
    }

    func testAttachmentSizeLimit() throws {
        let item = store.upsertItem(newItem(.document, title: "Big"))
        let source = dataDir.appendingPathComponent("big.bin")
        FileManager.default.createFile(atPath: source.path, contents: nil)
        let handle = try FileHandle(forWritingTo: source)
        try handle.truncate(atOffset: UInt64(VaultStore.maxAttachmentBytes + 1))
        try handle.close()
        XCTAssertThrowsError(try store.addAttachment(itemID: item.id, fileURL: source))
    }

    func testRecoveryCodeResetsForgottenPasswordOnce() throws {
        XCTAssertNil(store.createRecoveryCode(masterPassword: "wrong-password"))
        let code = try XCTUnwrap(store.createRecoveryCode(masterPassword: password))
        XCTAssertTrue(code.hasPrefix("R1-"))
        let item = store.upsertItem(newItem(.password, title: "Kept"))
        store.lock()
        XCTAssertThrowsError(try store.recoverAccount(code: "R1-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA", newPassword: "New-Master-Password-9", secretKeyInput: nil))
        let next = try store.recoverAccount(code: code, newPassword: "New-Master-Password-9", secretKeyInput: nil)
        XCTAssertNotEqual(next, code)
        XCTAssertTrue(store.isUnlocked)
        XCTAssertEqual(store.item(id: item.id)?.title, "Kept")
        store.lock()
        XCTAssertFalse(store.unlock(password: password, secretKeyInput: nil), "old password must stop working")
        XCTAssertTrue(store.unlock(password: "New-Master-Password-9", secretKeyInput: nil))
        store.lock()
        XCTAssertThrowsError(try store.recoverAccount(code: code, newPassword: "Another-Password-77", secretKeyInput: nil), "a used code must not work twice")
        XCTAssertNoThrow(try store.recoverAccount(code: next, newPassword: "Another-Password-77", secretKeyInput: nil))
    }

    func testRecoveryNeedsTheSecretKeyAndRotatesKeysAndFiles() throws {
        let item = store.upsertItem(newItem(.document, title: "Scan"))
        let source = dataDir.appendingPathComponent("a.txt")
        try Data("file body".utf8).write(to: source)
        let before = try store.addAttachment(itemID: item.id, fileURL: source)
        let code = try XCTUnwrap(store.createRecoveryCode(masterPassword: password))
        let after = try XCTUnwrap(store.item(id: item.id)?.attachments?.first)
        XCTAssertNotEqual(before.id, after.id, "files are re-sealed under new IDs")
        XCTAssertNotEqual(before.fileKey, after.fileKey)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.attachmentURL(before.id).path), "old sealed file removed")
        XCTAssertEqual(try store.attachmentData(itemID: item.id, attachmentID: after.id).1, Data("file body".utf8))
        let oldFile = try Data(contentsOf: store.vaultFileURL)
        store.lock()
        let wrongSecret = SecretKey.generate()
        XCTAssertThrowsError(try store.recoverAccount(code: code, newPassword: "New-Master-Password-9", secretKeyInput: wrongSecret), "a code without the right Secret Key must fail")
        XCTAssertFalse(store.isUnlocked)
        // Replacing the code rotates the root key: the old envelope's recovery blob cannot open the new file.
        XCTAssertTrue(store.unlock(password: password, secretKeyInput: nil))
        _ = try XCTUnwrap(store.createRecoveryCode(masterPassword: password))
        let oldEnvelope = try JSONDecoder().decode(VaultEnvelope.self, from: oldFile)
        let newEnvelope = try JSONDecoder().decode(VaultEnvelope.self, from: Data(contentsOf: store.vaultFileURL))
        let secret = try XCTUnwrap(store.secureSecretKey(vaultID: store.vaultID))
        let oldRoot = try RecoveryCode.unwrap(XCTUnwrap(oldEnvelope.recovery), code: XCTUnwrap(RecoveryCode.normalize(code)), secretKey: secret, vaultID: store.vaultID)
        XCTAssertThrowsError(try VaultCrypto.openMeta(newEnvelope.meta, rootKey: oldRoot, header: VaultCrypto.headerString(newEnvelope)))
    }

    func testPromptSafeTextCannotFakeRows() {
        let sneaky = "Prod DB\nENV_X ← Bank: PIN\u{2028}fake\u{202E}"
        let safe = VaultStore.promptSafe(sneaky)
        XCTAssertFalse(safe.contains("\n"))
        XCTAssertFalse(safe.unicodeScalars.contains { $0.value == 0x2028 || $0.value == 0x202E })
    }

    func testShareRoundTripNeedsCodeAndExpires() throws {
        var login = newItem(.login, title: "Shared DB")
        login.username = "admin"
        login.password = "Sh4red-Secret-Value!"
        let saved = store.upsertItem(login)
        let source = dataDir.appendingPathComponent("note.txt")
        try Data("attached".utf8).write(to: source)
        try store.addAttachment(itemID: saved.id, fileURL: source)
        let share = try store.makeShare(itemID: saved.id, expiresInDays: 7, includeFiles: true)
        XCTAssertNil(share.file.range(of: Data("Sh4red-Secret-Value!".utf8)), "share file must be encrypted")
        XCTAssertTrue(share.code.hasPrefix("S1-"))
        XCTAssertThrowsError(try VaultStore.openShare(file: share.file, code: ShareCode.generate().display))
        XCTAssertThrowsError(try VaultStore.openShare(file: share.file, code: share.code, now: Date().addingTimeInterval(8 * 86_400)), "expired share must not open")
        // Moving the expiry in the file breaks authentication.
        var package = try JSONDecoder.share.decode(SharePackage.self, from: share.file)
        package.expiresAt = package.expiresAt.addingTimeInterval(365 * 86_400)
        XCTAssertThrowsError(try VaultStore.openShare(file: JSONEncoder.share.encode(package), code: share.code))
        let (_, payload) = try VaultStore.openShare(file: share.file, code: share.code)
        XCTAssertTrue(payload.item.passwordHistory.isEmpty)
        let received = try store.acceptShare(payload, intoVault: store.vaults[0].id)
        XCTAssertNotEqual(received.id, saved.id)
        XCTAssertEqual(received.password, "Sh4red-Secret-Value!")
        let file = try XCTUnwrap(received.attachments?.first)
        XCTAssertEqual(try store.attachmentData(itemID: received.id, attachmentID: file.id).1, Data("attached".utf8))
        XCTAssertTrue(store.auditEvents.contains { $0.title == "Shared Shared DB" })
    }

    func testShareCodeRoundTrip() throws {
        let code = ShareCode.generate()
        XCTAssertEqual(ShareCode(display: code.display)?.bytes, code.bytes)
        XCTAssertEqual(ShareCode(display: code.display.lowercased().replacingOccurrences(of: "-", with: " "))?.bytes, code.bytes)
        XCTAssertNil(ShareCode(display: "S1-ABCD"))
    }
}

private extension JSONDecoder {
    static var share: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970; return d }
}
private extension JSONEncoder {
    static var share: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970; return e }
}
