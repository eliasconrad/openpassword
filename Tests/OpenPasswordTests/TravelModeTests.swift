import XCTest
@testable import OpenPassword

@MainActor
final class TravelModeTests: XCTestCase {
    private let password = "Correct-Horse-42!"
    private var dir: URL!
    private var store: VaultStore!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("op-travel-\(UUID().uuidString)", isDirectory: true)
        setenv("OPENPASSWORD_DATA_DIR", dir.appendingPathComponent("data").path, 1)
        setenv("OPENPASSWORD_IGNORE_SYSTEM_IDLE", "1", 1)
        store = VaultStore()
        store.stopAgentServer()
        XCTAssertTrue(store.createVault(password: password, demo: false))
    }

    override func tearDown() async throws {
        if let store, !store.vaultID.isEmpty { KeychainStore.delete(account: KeychainStore.secretKeyAccount(store.vaultID)) }
        store?.lock()
        store = nil
        try? FileManager.default.removeItem(at: dir)
        unsetenv("OPENPASSWORD_DATA_DIR")
    }

    func testTravelModeRemovesUnsafeVaultsAndRestoresThem() throws {
        let safe = store.vaults[0]
        store.setVaultSafeForTravel(safe.id, true)
        let work = try XCTUnwrap(store.createVaultEntry(name: "Work"))
        var secret = Item(vaultID: work.id, type: .login, title: "Bank admin")
        secret.password = "very-Secret-123"
        let hiddenItem = store.upsertItem(secret)
        let source = dir.appendingPathComponent("doc.txt")
        try Data("travel file".utf8).write(to: source)
        let file = try store.addAttachment(itemID: hiddenItem.id, fileURL: source)
        let kept = store.upsertItem(Item(vaultID: safe.id, type: .password, title: "Wi-Fi"))

        let archiveURL = dir.appendingPathComponent("trip.optravel")
        XCTAssertThrowsError(try store.enableTravelMode(masterPassword: "wrong", archiveURL: archiveURL))
        let code = try store.enableTravelMode(masterPassword: password, archiveURL: archiveURL)
        XCTAssertTrue(code.hasPrefix("T1-"))
        XCTAssertNil(store.item(id: hiddenItem.id))
        XCTAssertFalse(store.vaults.contains { $0.id == work.id })
        XCTAssertNotNil(store.item(id: kept.id))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.attachmentURL(file.id).path))
        XCTAssertFalse(store.auditEvents.contains { $0.itemID == hiddenItem.id }, "activity about hidden items leaves too")
        XCTAssertTrue(VaultStore.verifyChain(store.auditEvents), "the activity chain stays valid")
        let vaultFile = try Data(contentsOf: store.vaultFileURL)
        XCTAssertNil(vaultFile.range(of: Data("Bank admin".utf8)))

        // After a lock and unlock (as at a border), the hidden vault is still gone.
        store.lock()
        XCTAssertTrue(store.unlock(password: password, secretKeyInput: nil))
        XCTAssertNil(store.item(id: hiddenItem.id))

        let archive = try Data(contentsOf: archiveURL)
        XCTAssertThrowsError(try store.disableTravelMode(archiveData: archive, code: ShareCode.generate().display(prefix: "T1")))
        try store.disableTravelMode(archiveData: archive, code: code)
        XCTAssertEqual(store.item(id: hiddenItem.id)?.password, "very-Secret-123")
        XCTAssertEqual(try store.attachmentData(itemID: hiddenItem.id, attachmentID: file.id).1, Data("travel file".utf8))
        XCTAssertNil(store.travelModeState)
        XCTAssertTrue(store.auditEvents.contains { $0.itemID == hiddenItem.id }, "activity comes back")
        XCTAssertTrue(VaultStore.verifyChain(store.auditEvents))
        store.lock()
        XCTAssertTrue(store.unlock(password: password, secretKeyInput: nil))
        XCTAssertEqual(store.item(id: hiddenItem.id)?.title, "Bank admin")
    }

    func testTravelModeRefusesWhileASyncedCopyIsLeft() throws {
        store.setVaultSafeForTravel(store.vaults[0].id, true)
        _ = try XCTUnwrap(store.createVaultEntry(name: "Work"))
        let folder = dir.appendingPathComponent("cloud")
        try store.enableSync(folder: folder)
        XCTAssertThrowsError(try store.enableTravelMode(masterPassword: password, archiveURL: dir.appendingPathComponent("a")), "sync on")
        store.disableSync()
        XCTAssertThrowsError(try store.enableTravelMode(masterPassword: password, archiveURL: dir.appendingPathComponent("a")), "copy left in the old folder")
        try FileManager.default.removeItem(at: folder.appendingPathComponent("vault.opv"))
        XCTAssertNoThrow(try store.enableTravelMode(masterPassword: password, archiveURL: dir.appendingPathComponent("a")))
    }

    func testTravelModeNeedsOneSafeVault() throws {
        XCTAssertThrowsError(try store.enableTravelMode(masterPassword: password, archiveURL: dir.appendingPathComponent("a")))
    }
}
