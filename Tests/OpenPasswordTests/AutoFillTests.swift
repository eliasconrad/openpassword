import XCTest
@testable import OpenPassword

/// The macOS AutoFill extension's channel and fill rules, without the HTTP listener.
@MainActor
final class AutoFillTests: XCTestCase {
    private var dataDir: URL!
    private var store: VaultStore!

    override func setUp() async throws {
        dataDir = FileManager.default.temporaryDirectory.appendingPathComponent("op-autofill-\(UUID().uuidString)", isDirectory: true)
        setenv("OPENPASSWORD_DATA_DIR", dataDir.path, 1)
        setenv("OPENPASSWORD_IGNORE_SYSTEM_IDLE", "1", 1)
        setenv("OPENPASSWORD_TEST_AUTOFILL", "1", 1)
        store = VaultStore()
        XCTAssertTrue(store.createVault(password: "Correct-Horse-42!", demo: true))
        store.stopAgentServer()
    }

    override func tearDown() async throws {
        if let store, !store.vaultID.isEmpty { KeychainStore.delete(account: KeychainStore.secretKeyAccount(store.vaultID)) }
        store = nil
        try? FileManager.default.removeItem(at: dataDir)
        unsetenv("OPENPASSWORD_DATA_DIR")
        unsetenv("OPENPASSWORD_TEST_AUTOFILL")
    }

    private func signed(_ route: String, secret: String, body: [String: Any] = [:], client: String? = "autofill") throws -> AgentHTTPRequest {
        let plain = body.isEmpty ? Data() : try JSONSerialization.data(withJSONObject: body)
        let nonce = UUID().uuidString + UUID().uuidString
        let sealed = BrowserPairing.sealBody(plain, secret: secret, route: route, nonce: nonce)
        let t = String(Date().timeIntervalSince1970)
        var headers = ["x-op-time": t, "x-op-nonce": nonce, "x-op-sig": BrowserPairing.sign(secret: secret, "req", route, t, nonce, VaultCrypto.sha256Hex(data: sealed))]
        if let client { headers["x-op-client"] = client }
        return AgentHTTPRequest(method: "POST", path: "/browser/" + route, headers: headers, body: sealed)
    }

    private func call(_ route: String, secret: String, body: [String: Any] = [:], client: String? = "autofill") async throws -> (Int, [String: Any]) {
        let request = try signed(route, secret: secret, body: body, client: client)
        let response = await store.handleAgentRequest(request)
        guard response.status == 200 else { return (response.status, [:]) }
        let opened = try XCTUnwrap(BrowserPairing.openResponse(response.body, secret: secret, route: route, nonce: request.headers["x-op-nonce"]!, status: 200))
        return (200, try XCTUnwrap(JSONSerialization.jsonObject(with: opened) as? [String: Any]))
    }

    private var github: Item { store.activeItems.first { $0.type == .login && $0.urls.contains("https://github.com") }! }
    private let githubService: [[String: String]] = [["id": "github.com", "type": "domain"]]
    private let otherService: [[String: String]] = [["id": "github.com.evil.example", "type": "domain"]]

    func testPairingIsMadeByTheAppAndKeptInTheVault() async throws {
        store.autoFillAfterUnlock()
        let secret = try XCTUnwrap(AutoFillPairing.readSecret(dataDir: dataDir))
        XCTAssertTrue(secret.hasPrefix("opa_"))
        let attributes = try FileManager.default.attributesOfItem(atPath: AutoFillPairing.secretURL(dataDir: dataDir).path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertEqual(store.state?.autofillPairingHash, VaultCrypto.sha256Hex(secret))
        XCTAssertTrue(store.autoFillPaired)
        // A second unlock keeps the same pairing.
        store.autoFillAfterUnlock()
        XCTAssertEqual(AutoFillPairing.readSecret(dataDir: dataDir), secret)
        // A replaced file is not an approval.
        try Data("opa_forged".utf8).write(to: AutoFillPairing.secretURL(dataDir: dataDir))
        let (forged, _) = try await call("status", secret: "opa_forged")
        XCTAssertEqual(forged, 401)
    }

    func testClientsCannotUseEachOthersSecretOrRoutes() async throws {
        store.autoFillAfterUnlock()
        let secret = try XCTUnwrap(AutoFillPairing.readSecret(dataDir: dataDir))
        let (asBrowser, _) = try await call("status", secret: secret, client: nil)
        XCTAssertEqual(asBrowser, 401, "the AutoFill secret does not work for the browser client")
        // Pair the browser, then try the AutoFill routes with its secret.
        try store.approveBrowserPairing()
        let browserSecret = try XCTUnwrap(BrowserPairing.readSecret(dataDir))
        let (crossed, _) = try await call("status", secret: browserSecret, client: "autofill")
        XCTAssertEqual(crossed, 401, "the browser secret does not work for the AutoFill client")
        let (_, reply) = try await call("autofill/fill", secret: browserSecret, body: ["itemId": github.id.uuidString, "services": githubService], client: nil)
        XCTAssertEqual(reply["code"] as? String, "unknown", "AutoFill routes answer only the AutoFill client")
        XCTAssertNil(reply["password"])
        let (_, browserRoute) = try await call("matches", secret: secret, body: ["url": "https://github.com"])
        XCTAssertEqual(browserRoute["code"] as? String, "unknown", "browser routes do not answer the AutoFill client")
    }

    func testListFillAndWebsiteRules() async throws {
        store.autoFillAfterUnlock()
        let secret = try XCTUnwrap(AutoFillPairing.readSecret(dataDir: dataDir))
        let item = github

        let (_, list) = try await call("autofill/list", secret: secret, body: ["services": githubService])
        let rows = try XCTUnwrap(list["items"] as? [[String: Any]])
        XCTAssertTrue(rows.contains { $0["id"] as? String == item.id.uuidString && $0["match"] != nil })
        XCTAssertFalse(rows.contains { $0["password"] != nil }, "the list carries no secrets")
        let (_, none) = try await call("autofill/list", secret: secret, body: ["services": otherService])
        XCTAssertFalse((none["items"] as? [[String: Any]] ?? []).contains { $0["id"] as? String == item.id.uuidString }, "a lookalike domain lists nothing")
        let (_, searched) = try await call("autofill/list", secret: secret, body: ["services": otherService, "query": "github"])
        let hit = try XCTUnwrap((searched["items"] as? [[String: Any]])?.first { $0["id"] as? String == item.id.uuidString })
        XCTAssertNil(hit["match"], "search finds it, but it is marked as not saved for this site")

        // Matched (QuickType bar, no UI): fills.
        let (_, quick) = try await call("autofill/fill", secret: secret, body: ["itemId": item.id.uuidString, "services": githubService])
        XCTAssertEqual(quick["password"] as? String, item.password)
        // Not matched, not picked: refused.
        let (_, refused) = try await call("autofill/fill", secret: secret, body: ["itemId": item.id.uuidString, "services": otherService])
        XCTAssertEqual(refused["code"] as? String, "domain")
        XCTAssertNil(refused["password"])
        // Picked but not confirmed while macOS named a website: refused.
        let (_, unconfirmed) = try await call("autofill/fill", secret: secret, body: ["itemId": item.id.uuidString, "services": otherService, "picked": true])
        XCTAssertEqual(unconfirmed["code"] as? String, "domain")
        // Picked and confirmed: fills, and the log says so.
        let (_, confirmed) = try await call("autofill/fill", secret: secret, body: ["itemId": item.id.uuidString, "services": otherService, "picked": true, "confirmedMismatch": true])
        XCTAssertEqual(confirmed["password"] as? String, item.password)
        // An app without a website: a pick fills.
        let (_, app) = try await call("autofill/fill", secret: secret, body: ["itemId": item.id.uuidString, "services": [], "picked": true])
        XCTAssertEqual(app["username"] as? String, item.username)
        let (_, noPick) = try await call("autofill/fill", secret: secret, body: ["itemId": item.id.uuidString, "services": []])
        XCTAssertEqual(noPick["code"] as? String, "domain", "no website and no pick: refused")

        let events = store.state?.auditEvents.filter { $0.actorKind == "autofill" } ?? []
        XCTAssertEqual(events.filter { $0.outcome == "allowed" }.count, 3)
        XCTAssertEqual(events.filter { $0.outcome == "denied" }.count, 3)
        XCTAssertTrue(events.contains { $0.detail.contains("picked, not saved for this site") })
        XCTAssertTrue(events.allSatisfy { $0.actor == VaultStore.autoFillActor && $0.itemID == item.id })
    }

    func testOnlyPlainDomainsAreSuggestedToMacOS() {
        XCTAssertEqual(AutoFillPairing.suggestableHost("https://github.com/login"), "github.com")
        XCTAssertEqual(AutoFillPairing.suggestableHost("accounts.google.com"), "accounts.google.com")
        XCTAssertNil(AutoFillPairing.suggestableHost("https://example.com:8443"), "a port carries meaning")
        XCTAssertNil(AutoFillPairing.suggestableHost("http://localhost:3000"))
        XCTAssertNil(AutoFillPairing.suggestableHost("https://192.168.1.1"))
        XCTAssertNil(AutoFillPairing.suggestableHost("https://printer.local"))
        XCTAssertTrue(AutoFillPairing.usesTestFile, "tests never touch the real Keychain")
    }

    func testOneTimeCodeAndLockedVault() async throws {
        store.autoFillAfterUnlock()
        let secret = try XCTUnwrap(AutoFillPairing.readSecret(dataDir: dataDir))
        var item = github
        if item.totpSecret.isEmpty { item.totpSecret = "JBSWY3DPEHPK3PXP"; item = store.upsertItem(item) }
        let (_, otp) = try await call("autofill/otp", secret: secret, body: ["itemId": item.id.uuidString, "services": githubService])
        XCTAssertEqual((otp["code"] as? String)?.count, item.totpDigits)
        XCTAssertNil(otp["password"], "the code route returns only the code")

        store.lock(reason: "test")
        let (status, locked) = try await call("status", secret: secret)
        XCTAssertEqual(status, 200, "the pairing still answers while locked")
        XCTAssertEqual(locked["unlocked"] as? Bool, false)
        let (_, fill) = try await call("autofill/fill", secret: secret, body: ["itemId": item.id.uuidString, "services": githubService])
        XCTAssertEqual(fill["code"] as? String, "locked")
        XCTAssertNil(fill["password"])
    }
}
