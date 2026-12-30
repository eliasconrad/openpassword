import XCTest
@testable import OpenPassword

/// Two "Macs" (two data folders) sharing one sync folder.
@MainActor
final class SyncTests: XCTestCase {
    private let password = "Correct-Horse-42!"
    private var root: URL!
    private var macA: VaultStore!
    private var macB: VaultStore!
    private var folder: URL { root.appendingPathComponent("iCloud/OpenPassword", isDirectory: true) }

    private func makeStore(_ name: String) -> VaultStore {
        setenv("OPENPASSWORD_DATA_DIR", root.appendingPathComponent(name).path, 1)
        setenv("OPENPASSWORD_IGNORE_SYSTEM_IDLE", "1", 1)
        let store = VaultStore()
        store.stopAgentServer()
        return store
    }

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("op-sync-\(UUID().uuidString)", isDirectory: true)
        macA = makeStore("a")
        XCTAssertTrue(macA.createVault(password: password, demo: false))
        try macA.enableSync(folder: folder)
        macB = makeStore("b")
        try macB.adoptVault(fromSyncFolder: folder)
        XCTAssertTrue(macB.unlock(password: password, secretKeyInput: nil), macB.unlockError ?? "")
    }

    override func tearDown() async throws {
        for store in [macA, macB].compactMap({ $0 }) {
            store.disableSync()
            store.lock()
        }
        if let macA, !macA.vaultID.isEmpty {
            KeychainStore.delete(account: KeychainStore.secretKeyAccount(macA.vaultID))
            KeychainStore.delete(account: KeychainStore.biometricRootAccount(macA.vaultID))
        }
        macA = nil; macB = nil
        try? FileManager.default.removeItem(at: root)
        unsetenv("OPENPASSWORD_DATA_DIR")
    }

    func testItemsEditsFilesAndDeletesFlowBothWays() throws {
        var login = Item(vaultID: macA.vaults[0].id, type: .login, title: "Synced login")
        login.password = "first-Password-123"
        let created = macA.upsertItem(login)
        let source = root.appendingPathComponent("f.txt")
        try Data("file from A".utf8).write(to: source)
        let file = try macA.addAttachment(itemID: created.id, fileURL: source)
        try macA.syncNow()
        try macB.syncNow()
        let onB = try XCTUnwrap(macB.item(id: created.id))
        XCTAssertEqual(onB.password, "first-Password-123")
        XCTAssertEqual(try macB.attachmentData(itemID: created.id, attachmentID: file.id).1, Data("file from A".utf8))

        var edited = onB
        edited.password = "second-Password-456"
        Thread.sleep(forTimeInterval: 0.01)
        macB.upsertItem(edited)
        try macB.syncNow()
        try macA.syncNow()
        XCTAssertEqual(macA.item(id: created.id)?.password, "second-Password-456")

        macA.moveToTrash(created.id)
        macA.purgeItem(created.id)
        try macA.syncNow()
        try macB.syncNow()
        XCTAssertNil(macB.item(id: created.id), "a purge on one Mac removes the item on the other")
        try macB.syncNow()
        try macA.syncNow()
        XCTAssertNil(macA.item(id: created.id), "the purged item must not come back")
    }

    func testPasswordChangeOnOneMacIsAdoptedByTheOther() throws {
        XCTAssertTrue(macA.changeMasterPassword(current: password, new: "Brand-New-Password-77"))
        try macA.syncNow()
        try macB.syncNow()
        macB.lock()
        XCTAssertFalse(macB.unlock(password: password, secretKeyInput: nil), "the old password must stop working on the other Mac")
        XCTAssertTrue(macB.unlock(password: "Brand-New-Password-77", secretKeyInput: nil))
        // B must not push the old wrapping back to the folder.
        try macB.syncNow()
        try macA.syncNow()
        macA.lock()
        XCTAssertTrue(macA.unlock(password: "Brand-New-Password-77", secretKeyInput: nil))
    }

    func testKeyRotationOnOneMacPausesTheOtherUntilUnlock() throws {
        let item = macA.upsertItem(Item(vaultID: macA.vaults[0].id, type: .password, title: "Before rotation"))
        try macA.syncNow()
        try macB.syncNow()
        _ = try XCTUnwrap(macA.createRecoveryCode(masterPassword: password))
        try macA.syncNow()
        XCTAssertThrowsError(try macB.syncNow(), "B cannot read the rotated keys yet")
        XCTAssertNotNil(macB.syncError)
        macB.lock()
        XCTAssertTrue(macB.unlock(password: password, secretKeyInput: nil))
        XCTAssertNil(macB.syncError, macB.syncError ?? "")
        XCTAssertEqual(macB.item(id: item.id)?.title, "Before rotation")
        XCTAssertTrue(macB.hasRecoveryCode)
    }

    func testSecondMacDoesNotGetAgentTokens() throws {
        XCTAssertTrue(macB.agentTokens.isEmpty, "tokens of the first Mac must not work on a copied vault")
        XCTAssertTrue(macB.auditEvents.contains { $0.title == "Set up from another Mac" })
    }

    func testTamperedWrappingInFolderIsNotAdopted() throws {
        XCTAssertTrue(macA.changeMasterPassword(current: password, new: "Brand-New-Password-77"))
        try macA.syncNow()
        // Someone with write access to the folder swaps the key wrapping for an old one.
        let url = try XCTUnwrap(macA.syncVaultURL)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        json["wrappedRoot"] = Data(repeating: 7, count: 60).base64EncodedString()
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        XCTAssertThrowsError(try macB.syncNow(), "an unchecked key change pauses sync")
        macB.lock()
        XCTAssertTrue(macB.unlock(password: password, secretKeyInput: nil), "B keeps its own verified wrapping")
    }

    func testOtherVaultInFolderIsRejected() throws {
        let other = makeStore("c")
        XCTAssertTrue(other.createVault(password: password, demo: false))
        XCTAssertThrowsError(try other.enableSync(folder: folder))
        KeychainStore.delete(account: KeychainStore.secretKeyAccount(other.vaultID))
    }
}
