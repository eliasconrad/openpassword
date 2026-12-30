import CryptoKit
import XCTest
@testable import OpenPassword
@testable import OpenPasswordBrowserHost

final class BrowserDomainTests: XCTestCase {
    private func level(_ page: String, _ item: String) -> BrowserDomain.MatchLevel {
        BrowserDomain.match(page: URL(string: page)!, itemURL: item)
    }

    func testRegistrableDomain() {
        XCTAssertEqual(BrowserDomain.registrableDomain("github.com"), "github.com")
        XCTAssertEqual(BrowserDomain.registrableDomain("gist.github.com"), "github.com")
        XCTAssertEqual(BrowserDomain.registrableDomain("www.bbc.co.uk"), "bbc.co.uk")
        XCTAssertEqual(BrowserDomain.registrableDomain("shop.example.com.au"), "example.com.au")
        XCTAssertEqual(BrowserDomain.registrableDomain("alice.github.io"), "alice.github.io")
        XCTAssertEqual(BrowserDomain.registrableDomain("a.b.s3.amazonaws.com"), "b.s3.amazonaws.com")
        XCTAssertNil(BrowserDomain.registrableDomain("co.uk"))
        XCTAssertNil(BrowserDomain.registrableDomain("github.io"))
        XCTAssertNil(BrowserDomain.registrableDomain("com"))
        XCTAssertNil(BrowserDomain.registrableDomain("192.168.1.10"))
        XCTAssertNil(BrowserDomain.registrableDomain("localhost"))
        XCTAssertTrue(BrowserDomain.isPublicSuffix("com"))
        XCTAssertTrue(BrowserDomain.isPublicSuffix("co.uk"))
        XCTAssertFalse(BrowserDomain.isPublicSuffix("github.com"))
    }

    func testPositiveMatches() {
        XCTAssertEqual(level("https://github.com/login", "https://github.com"), .exact)
        XCTAssertEqual(level("https://github.com/login", "github.com"), .exact)
        XCTAssertEqual(level("https://GitHub.com./login", "https://github.com/session"), .exact)
        XCTAssertEqual(level("https://www.github.com/login", "https://github.com"), .subdomain)
        XCTAssertEqual(level("https://mail.google.com/", "https://accounts.google.com"), .sameSite)
        XCTAssertEqual(level("https://login.bbc.co.uk/", "https://www.bbc.co.uk"), .sameSite)
        XCTAssertEqual(level("http://localhost:3000/login", "http://localhost:3000"), .exact)
        XCTAssertEqual(level("http://localhost:3000/login", "https://localhost:3000"), .exact, "loopback http is allowed")
        XCTAssertEqual(level("https://10.0.0.5/admin", "https://10.0.0.5"), .exact)
    }

    func testNegativeAndLookalikeMatches() {
        XCTAssertEqual(level("https://github.com.evil.com/login", "https://github.com"), .none)
        XCTAssertEqual(level("https://evilgithub.com/login", "https://github.com"), .none)
        XCTAssertEqual(level("https://github.co/login", "https://github.com"), .none)
        XCTAssertEqual(level("https://githu8.com/login", "https://github.com"), .none)
        XCTAssertEqual(level("https://xn--gthub-n4a.com/login", "https://github.com"), .none)
        XCTAssertEqual(level("https://github.com/login", "https://gist.github.com"), .sameSite)
        XCTAssertEqual(level("https://bob.github.io/", "https://alice.github.io"), .none, "github.io is a public suffix")
        XCTAssertEqual(level("https://evil.co.uk/", "https://bank.co.uk"), .none)
        XCTAssertEqual(level("https://example.com/", "https://com"), .none)
        XCTAssertEqual(level("http://github.com/login", "https://github.com"), .none, "no https -> http downgrade")
        XCTAssertEqual(level("http://localhost:4000/", "http://localhost:3000"), .none, "port must match")
        XCTAssertEqual(level("https://10.0.0.6/", "https://10.0.0.5"), .none)
        XCTAssertEqual(level("file:///etc/passwd", "https://github.com"), .none)
        XCTAssertEqual(level("https://github.com/", ""), .none)
    }

    func testRPIDValidation() {
        let origin = URL(string: "https://login.example.com")!
        XCTAssertTrue(BrowserDomain.isValidRPID("login.example.com", origin: origin))
        XCTAssertTrue(BrowserDomain.isValidRPID("example.com", origin: origin))
        XCTAssertFalse(BrowserDomain.isValidRPID("com", origin: origin), "public suffix")
        XCTAssertFalse(BrowserDomain.isValidRPID("other.com", origin: origin))
        XCTAssertFalse(BrowserDomain.isValidRPID("ample.com", origin: origin), "suffix must be a whole label")
        XCTAssertFalse(BrowserDomain.isValidRPID("evil.login.example.com", origin: origin), "rpId cannot be a subdomain of the origin")
        XCTAssertFalse(BrowserDomain.isValidRPID("example.com", origin: URL(string: "http://example.com")!), "http is not allowed")
        XCTAssertTrue(BrowserDomain.isValidRPID("localhost", origin: URL(string: "http://localhost:8080")!))
        XCTAssertFalse(BrowserDomain.isValidRPID("co.uk", origin: URL(string: "https://shop.co.uk")!))
        XCTAssertFalse(BrowserDomain.isValidRPID("github.io", origin: URL(string: "https://alice.github.io")!))
        XCTAssertTrue(BrowserDomain.isValidRPID("alice.github.io", origin: URL(string: "https://alice.github.io")!))
    }
}

final class NativeMessagingFramingTests: XCTestCase {
    func testRoundTripAndPartialReads() throws {
        let payload = Data(#"{"id":"1","type":"status"}"#.utf8)
        let framed = try NativeMessageFraming.frame(payload)
        XCTAssertEqual([UInt8](framed.prefix(4)), [UInt8(payload.count), 0, 0, 0], "little-endian length")
        var buffer = Data(framed.prefix(3))
        XCTAssertEqual(NativeMessageFraming.next(from: &buffer), .needMore)
        buffer.append(framed.dropFirst(3).prefix(5))
        XCTAssertEqual(NativeMessageFraming.next(from: &buffer), .needMore)
        buffer.append(framed.dropFirst(8))
        let second = try NativeMessageFraming.frame(Data("{}".utf8))
        buffer.append(second)
        XCTAssertEqual(NativeMessageFraming.next(from: &buffer), .message(payload))
        XCTAssertEqual(NativeMessageFraming.next(from: &buffer), .message(Data("{}".utf8)))
        XCTAssertEqual(NativeMessageFraming.next(from: &buffer), .needMore)
        XCTAssertTrue(buffer.isEmpty)
    }

    func testLargeLengthIsLittleEndianAndCapped() throws {
        let payload = Data(repeating: 0x20, count: 70_000)
        let framed = try NativeMessageFraming.frame(payload)
        XCTAssertEqual([UInt8](framed.prefix(4)), [0x70, 0x11, 0x01, 0x00])
        XCTAssertThrowsError(try NativeMessageFraming.frame(Data(count: NativeMessageFraming.maxMessageBytes + 1)))
        var oversized = Data([0x01, 0x00, 0x10, 0x00]) // 1,048,577 bytes announced
        XCTAssertEqual(NativeMessageFraming.next(from: &oversized), .tooLarge(1_048_577))
    }

    func testAllowedOrigins() {
        XCTAssertTrue(BrowserHost.isAllowedOrigin("chrome-extension://iemgdemcbododambidbpkaccobmfbdmf/"))
        XCTAssertFalse(BrowserHost.isAllowedOrigin("chrome-extension://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/"))
        XCTAssertFalse(BrowserHost.isAllowedOrigin("https://iemgdemcbododambidbpkaccobmfbdmf/"))
        XCTAssertEqual(BrowserPairing.extensionID, BrowserHost.allowedExtensionIDs.first)
    }

    func testUnknownTypeIsRejectedWithoutNetwork() {
        let host = BrowserHost(environment: ["OPENPASSWORD_DATA_DIR": NSTemporaryDirectory()], extensionOrigin: "test")
        let reply = host.handle(Data(#"{"id":"7","type":"reveal_everything"}"#.utf8))
        XCTAssertEqual(reply["id"] as? String, "7")
        XCTAssertEqual(reply["code"] as? String, "unknown")
    }
}

final class WebAuthnTests: XCTestCase {
    /// Reads the CBOR COSE key written by `WebAuthn.coseKey` and returns x and y.
    private func parseCOSE(_ data: Data) -> (x: Data, y: Data)? {
        let b = [UInt8](data)
        guard b.count == 77, b[0] == 0xA5 else { return nil }
        guard Array(b[1...6]) == [0x01, 0x02, 0x03, 0x26, 0x20, 0x01] else { return nil }
        guard Array(b[7...9]) == [0x21, 0x58, 0x20], Array(b[42...44]) == [0x22, 0x58, 0x20] else { return nil }
        return (Data(b[10..<42]), Data(b[45..<77]))
    }

    func testRegistrationLayoutAndAssertionSignature() throws {
        let rpID = "github.com"
        let registration = WebAuthn.register(rpID: rpID, rpName: "GitHub", userHandle: "dXNlcg", userName: "dev@example.com", userDisplayName: "Dev", userVerified: true)
        let auth = [UInt8](registration.authenticatorData)
        XCTAssertEqual(Data(auth[0..<32]), Data(SHA256.hash(data: Data(rpID.utf8))), "rpIdHash")
        XCTAssertEqual(auth[32], 0x45, "UP | UV | AT")
        XCTAssertEqual(Array(auth[33..<37]), [0, 0, 0, 0], "signCount 0")
        XCTAssertEqual(Data(auth[37..<53]), WebAuthn.aaguid)
        let idLength = Int(auth[53]) << 8 | Int(auth[54])
        XCTAssertEqual(idLength, 32)
        XCTAssertEqual(Data(auth[55..<(55 + idLength)]), registration.credentialID)
        let cose = Data(auth[(55 + idLength)...])
        let xy = try XCTUnwrap(parseCOSE(cose), "COSE EC2 key")
        let coseKey = try P256.Signing.PublicKey(x963Representation: Data([0x04]) + xy.x + xy.y)
        let spkiKey = try P256.Signing.PublicKey(derRepresentation: registration.publicKeySPKI)
        XCTAssertEqual(coseKey.rawRepresentation, spkiKey.rawRepresentation)

        // attestationObject: {"fmt":"none","attStmt":{},"authData":bytes}
        let att = registration.attestationObject
        let prefix: [UInt8] = [0xA3, 0x63] + Array("fmt".utf8) + [0x64] + Array("none".utf8) + [0x67] + Array("attStmt".utf8) + [0xA0, 0x68] + Array("authData".utf8) + [0x58, UInt8(auth.count)]
        XCTAssertEqual(Array(att.prefix(prefix.count)), prefix)
        XCTAssertEqual(att.dropFirst(prefix.count), registration.authenticatorData)

        var passkey = registration.passkey
        XCTAssertEqual(passkey.credentialID, WebAuthn.base64URL(registration.credentialID))
        let clientDataJSON = Data(#"{"type":"webauthn.get","challenge":"abc","origin":"https://github.com","crossOrigin":false}"#.utf8)
        let clientDataHash = Data(SHA256.hash(data: clientDataJSON))
        let first = try WebAuthn.assert(passkey: &passkey, clientDataHash: clientDataHash, userVerified: true)
        XCTAssertEqual(first.authenticatorData.count, 37)
        XCTAssertEqual(first.authenticatorData[32], 0x05, "UP | UV, no AT")
        XCTAssertEqual(Array(first.authenticatorData.suffix(4)), [0, 0, 0, 1])
        let signature = try P256.Signing.ECDSASignature(derRepresentation: first.signature)
        XCTAssertTrue(coseKey.isValidSignature(signature, for: first.authenticatorData + clientDataHash))
        XCTAssertFalse(coseKey.isValidSignature(signature, for: first.authenticatorData + Data(SHA256.hash(data: Data("other".utf8)))))

        let second = try WebAuthn.assert(passkey: &passkey, clientDataHash: clientDataHash, userVerified: false)
        XCTAssertEqual(second.signCount, 2)
        XCTAssertEqual(passkey.signCount, 2)
        XCTAssertEqual(second.authenticatorData[32], 0x01, "UP only without verification")
        XCTAssertTrue(coseKey.isValidSignature(try P256.Signing.ECDSASignature(derRepresentation: second.signature), for: second.authenticatorData + clientDataHash))
    }

    func testBase64URL() {
        let data = Data([0xfb, 0xff, 0xfe, 0x00, 0x01])
        let text = WebAuthn.base64URL(data)
        XCTAssertFalse(text.contains("+") || text.contains("/") || text.contains("="))
        XCTAssertEqual(WebAuthn.base64URLDecode(text), data)
        XCTAssertNil(WebAuthn.base64URLDecode("not base64!"))
    }
}

/// Drives the `/browser/...` routes against a demo vault without the HTTP listener.
@MainActor
final class BrowserBridgeStoreTests: XCTestCase {
    private var dataDir: URL!
    private var store: VaultStore!
    private var approve = true
    private var prompts: [AgentApprovalRequest] = []

    override func setUp() async throws {
        dataDir = FileManager.default.temporaryDirectory.appendingPathComponent("op-browser-\(UUID().uuidString)", isDirectory: true)
        setenv("OPENPASSWORD_DATA_DIR", dataDir.path, 1)
        setenv("OPENPASSWORD_IGNORE_SYSTEM_IDLE", "1", 1)
        unsetenv("OPENPASSWORD_AUTO_APPROVE")
        store = VaultStore()
        XCTAssertTrue(store.createVault(password: "Correct-Horse-42!", demo: true))
        store.stopAgentServer()
        prompts = []
        store.agentPromptSender = { [weak self] request in
            guard let self else { return }
            self.prompts.append(request)
            let decision = self.approve
            Task { @MainActor in self.store.resolveAgentApproval(id: request.id, approved: decision, durationMinutes: nil) }
        }
        store.agentPromptDismisser = { _ in }
    }

    override func tearDown() async throws {
        if let store, !store.vaultID.isEmpty {
            KeychainStore.delete(account: KeychainStore.secretKeyAccount(store.vaultID))
        }
        if let dataDir { BrowserPairing.forget(dataDir) }
        store = nil
        try? FileManager.default.removeItem(at: dataDir)
        unsetenv("OPENPASSWORD_DATA_DIR")
    }

    private var browserEvents: [AuditEvent] { store.state?.auditEvents.filter { $0.actorKind == "browser" } ?? [] }

    func testPairingSecretIsPrivateAndOnlyHashIsChecked() async throws {
        XCTAssertFalse(store.browserPaired)
        let unpaired = await store.handleAgentRequest(AgentHTTPRequest(method: "POST", path: "/browser/status", headers: [:], body: Data()))
        XCTAssertEqual(unpaired.status, 401)
        let pair = await store.handleAgentRequest(AgentHTTPRequest(method: "POST", path: "/browser/pair", headers: [:], body: Data()))
        XCTAssertEqual(pair.status, 200)
        store.stopAgentServer()
        XCTAssertFalse(String(data: pair.body, encoding: .utf8)!.contains("opb_"), "the secret is never returned over HTTP")
        let secret = try String(contentsOf: BrowserPairing.secretURL(dataDir), encoding: .utf8)
        let attributes = try FileManager.default.attributesOfItem(atPath: BrowserPairing.secretURL(dataDir).path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertEqual(store.approvedBrowserPairingHash, VaultCrypto.sha256Hex(secret), "the approval is in the encrypted vault")
        // Files written by another program are not an approval.
        try Data(VaultCrypto.sha256Hex("opb_forged").utf8).write(to: BrowserPairing.hashURL(dataDir))
        try Data("opb_forged".utf8).write(to: BrowserPairing.secretURL(dataDir))
        XCTAssertFalse(store.browserPaired, "a replaced secret file does not match the approval")
        let replaced = await store.handleAgentRequest(signed("status", secret: "opb_forged"))
        XCTAssertEqual(replaced.status, 401)
        try Data(secret.utf8).write(to: BrowserPairing.secretURL(dataDir))
        // With agent access off, MCP is refused even though the browser keeps the listener up.
        store.setAgentEnabled(false)
        let mcp = await store.handleAgentRequest(AgentHTTPRequest(method: "POST", path: "/mcp", headers: ["authorization": "Bearer op_demo_claude_7f3a9c2e2b6d4a81"], body: Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#.utf8)))
        XCTAssertEqual(mcp.status, 403)
        store.stopAgentServer()
        // The old bearer form no longer works: the secret must never travel.
        let bearer = await store.handleAgentRequest(AgentHTTPRequest(method: "POST", path: "/browser/status", headers: ["authorization": "Bearer \(secret)"], body: Data()))
        XCTAssertEqual(bearer.status, 401)
        let wrong = await store.handleAgentRequest(signed("status", secret: "opb_wrong"))
        XCTAssertEqual(wrong.status, 401)
        let request = signed("status", secret: secret)
        let ok = await store.handleAgentRequest(request)
        XCTAssertEqual(ok.status, 200)
        let nonce = try XCTUnwrap(request.headers["x-op-nonce"])
        let opened = try XCTUnwrap(BrowserPairing.openResponse(ok.body, secret: secret, route: "status", nonce: nonce, status: 200), "the response is sealed")
        let json = try JSONSerialization.jsonObject(with: opened) as? [String: Any]
        XCTAssertEqual(json?["unlocked"] as? Bool, true)
        // The response is signed, so the host can tell the real app from a port squatter.
        XCTAssertEqual(ok.headers["X-OP-RSig"], BrowserPairing.sign(secret: secret, "resp", nonce, "200", VaultCrypto.sha256Hex(data: ok.body)))
        let replay = await store.handleAgentRequest(request)
        XCTAssertEqual(replay.status, 401, "a captured request cannot be sent again")
        let stale = await store.handleAgentRequest(signed("status", secret: secret, time: Date().addingTimeInterval(-120)))
        XCTAssertEqual(stale.status, 401)
        var tampered = signed("matches", secret: secret, body: Data(#"{"url":"https://github.com"}"#.utf8))
        XCTAssertFalse(String(decoding: tampered.body, as: UTF8.self).contains("github"), "the body is sealed")
        let ok2 = await store.handleAgentRequest(tampered)
        XCTAssertEqual(ok2.status, 200)
        XCTAssertNil(try? JSONSerialization.jsonObject(with: ok2.body), "response bodies are not plain JSON")
        tampered = signed("matches", secret: secret, body: Data(#"{"url":"https://github.com"}"#.utf8))
        tampered = AgentHTTPRequest(method: "POST", path: tampered.path, headers: tampered.headers, body: BrowserPairing.sealBody(Data(#"{"url":"https://evil.example"}"#.utf8), secret: secret, route: "matches", nonce: tampered.headers["x-op-nonce"]!))
        let changed = await store.handleAgentRequest(tampered)
        XCTAssertEqual(changed.status, 401, "the body is covered by the signature")
        var fromPageHeaders = signed("status", secret: secret).headers
        fromPageHeaders["origin"] = "https://evil.example"
        let fromPage = await store.handleAgentRequest(AgentHTTPRequest(method: "POST", path: "/browser/status", headers: fromPageHeaders, body: Data()))
        XCTAssertEqual(fromPage.status, 403, "web pages cannot call the bridge")
    }

    private func signed(_ route: String, secret: String, body plain: Data = Data(), time: Date = Date()) -> AgentHTTPRequest {
        let nonce = UUID().uuidString + UUID().uuidString
        let body = BrowserPairing.sealBody(plain, secret: secret, route: route, nonce: nonce)
        let t = String(time.timeIntervalSince1970)
        let sig = BrowserPairing.sign(secret: secret, "req", route, t, nonce, VaultCrypto.sha256Hex(data: body))
        return AgentHTTPRequest(method: "POST", path: "/browser/" + route, headers: ["x-op-time": t, "x-op-nonce": nonce, "x-op-sig": sig], body: body)
    }

    func testMatchesFillAndDomainRefusal() async throws {
        let matches = await store.browserRoute("matches", body: ["url": "https://github.com/login"])
        let items = try XCTUnwrap(matches["items"] as? [[String: Any]])
        XCTAssertFalse(items.isEmpty)
        XCTAssertNil(items.first?["password"], "matches never carry secrets")
        let github = try XCTUnwrap(items.first { ($0["url"] as? String) == "https://github.com" })
        let id = try XCTUnwrap(github["id"] as? String)

        let fill = await store.browserRoute("fill", body: ["url": "https://github.com/login", "itemId": id, "fields": ["username", "password", "totp"]])
        XCTAssertEqual(fill["ok"] as? Bool, true)
        XCTAssertEqual(fill["password"] as? String, store.item(id: UUID(uuidString: id)!)?.password)
        let refused = await store.browserRoute("fill", body: ["url": "https://github.com.evil.com/login", "itemId": id])
        XCTAssertEqual(refused["ok"] as? Bool, false)
        XCTAssertEqual(refused["code"] as? String, "domain")
        XCTAssertNil(refused["password"])
        // Same registrable domain but another host (could be a user-hosted subdomain): refused.
        var app = Item(vaultID: store.vaults[0].id, type: .login, title: "Example app")
        app.username = "me"
        app.password = "app-Password-1"
        app.urls = ["https://app.example.com"]
        let saved = store.upsertItem(app)
        let sibling = await store.browserRoute("fill", body: ["url": "https://user-content.example.com/login", "itemId": saved.id.uuidString])
        XCTAssertEqual(sibling["code"] as? String, "domain", "same-site matches never fill")
        // Many fills in a short time pause filling.
        for _ in 0..<VaultStore.browserFillLimit { _ = await store.browserRoute("fill", body: ["url": "https://github.com/login", "itemId": id]) }
        let paused = await store.browserRoute("fill", body: ["url": "https://github.com/login", "itemId": id])
        XCTAssertEqual(paused["code"] as? String, "rate")
        store.browserFillTimes = []

        let events = browserEvents
        XCTAssertTrue(events.contains { $0.kind == .browserFill && $0.outcome == "allowed" && $0.tool == "browser_fill" && $0.actor == "Browser extension" && $0.fields.contains("password") })
        XCTAssertTrue(events.contains { $0.kind == .browserFill && $0.outcome == "denied" })

        let none = await store.browserRoute("matches", body: ["url": "https://example.org/"])
        XCTAssertEqual((none["items"] as? [Any])?.count, 0)
    }

    func testSaveCheckSaveAndUpdate() async throws {
        let url = "https://new-site.example.com/signup"
        let check = await store.browserRoute("save/check", body: ["url": url, "username": "me@example.com", "password": "First-Pass-123!"])
        XCTAssertEqual(check["action"] as? String, "save")
        let saved = await store.browserRoute("save", body: ["url": url, "username": "me@example.com", "password": "First-Pass-123!"])
        let id = try XCTUnwrap(saved["itemId"] as? String)
        let item = try XCTUnwrap(store.item(id: UUID(uuidString: id)!))
        XCTAssertEqual(item.urls, ["https://new-site.example.com"])
        XCTAssertEqual(item.createdBy, "browser")

        let same = await store.browserRoute("save/check", body: ["url": url, "username": "me@example.com", "password": "First-Pass-123!"])
        XCTAssertEqual(same["action"] as? String, "none")
        let changed = await store.browserRoute("save/check", body: ["url": "https://new-site.example.com/login", "username": "ME@example.com", "password": "Second-Pass-456!"])
        XCTAssertEqual(changed["action"] as? String, "update")
        XCTAssertEqual(changed["itemId"] as? String, id)
        let otherDomain = await store.browserRoute("save", body: ["url": "https://evil.example.net/", "itemId": id, "username": "x", "password": "y"])
        XCTAssertEqual(otherDomain["code"] as? String, "domain")
        _ = await store.browserRoute("save", body: ["url": "https://new-site.example.com/login", "itemId": id, "username": "me@example.com", "password": "Second-Pass-456!"])
        let updated = try XCTUnwrap(store.item(id: UUID(uuidString: id)!))
        XCTAssertEqual(updated.password, "Second-Pass-456!")
        XCTAssertEqual(updated.passwordHistory.last?.password, "First-Pass-123!")
        XCTAssertEqual(browserEvents.filter { $0.kind == .browserSave }.count, 2)

        let generated = await store.browserRoute("generate", body: [:])
        XCTAssertGreaterThanOrEqual((generated["password"] as? String ?? "").count, 20)
    }

    func testLockedVaultRefusesSecrets() async {
        store.lock(reason: "test")
        let result = await store.browserRoute("fill", body: ["url": "https://github.com/login", "itemId": UUID().uuidString])
        XCTAssertEqual(result["code"] as? String, "locked")
        let get = await store.browserRoute("passkey/get", body: ["origin": "https://github.com", "rpId": "github.com", "clientDataHash": WebAuthn.base64URL(Data(count: 32))])
        XCTAssertEqual(get["found"] as? Bool, false)
        XCTAssertEqual(get["locked"] as? Bool, true)
    }

    func testPasskeyCreateGetExcludeAllowAndCancel() async throws {
        let origin = "https://login.example.com"
        let userID = WebAuthn.base64URL(Data("user-42".utf8))
        let invalid = await store.browserRoute("passkey/create", body: ["origin": origin, "rpId": "com", "userId": userID])
        XCTAssertEqual(invalid["code"] as? String, "SecurityError")
        let unrelated = await store.browserRoute("passkey/create", body: ["origin": origin, "rpId": "other.com", "userId": userID])
        XCTAssertEqual(unrelated["code"] as? String, "SecurityError")

        let created = await store.browserRoute("passkey/create", body: [
            "origin": origin, "rpId": "example.com", "rpName": "Example", "userId": userID,
            "userName": "ada@example.com", "userDisplayName": "Ada", "algorithms": [-7, -257],
        ])
        XCTAssertEqual(created["ok"] as? Bool, true, "\(created)")
        XCTAssertEqual(prompts.last?.kind, "passkey-create")
        let credentialID = try XCTUnwrap(created["credentialId"] as? String)
        let spki = try XCTUnwrap(WebAuthn.base64URLDecode(created["publicKey"] as? String ?? ""))
        let publicKey = try P256.Signing.PublicKey(derRepresentation: spki)
        let item = try XCTUnwrap(store.activeItems.first { $0.passkeys?.contains { $0.credentialID == credentialID } == true })
        XCTAssertEqual(item.passkeys?.first?.userHandle, userID)

        let excluded = await store.browserRoute("passkey/create", body: ["origin": origin, "rpId": "example.com", "userId": userID, "excludeCredentials": [credentialID]])
        XCTAssertEqual(excluded["code"] as? String, "InvalidStateError")

        let clientDataHash = Data(SHA256.hash(data: Data(#"{"type":"webauthn.get","challenge":"xyz","origin":"https://login.example.com","crossOrigin":false}"#.utf8)))
        let notAllowed = await store.browserRoute("passkey/get", body: ["origin": origin, "rpId": "example.com", "clientDataHash": WebAuthn.base64URL(clientDataHash), "allowCredentials": [WebAuthn.base64URL(Data("other".utf8))]])
        XCTAssertEqual(notAllowed["found"] as? Bool, false)

        for expected in 1...2 {
            let got = await store.browserRoute("passkey/get", body: ["origin": origin, "rpId": "example.com", "clientDataHash": WebAuthn.base64URL(clientDataHash), "allowCredentials": [credentialID]])
            XCTAssertEqual(got["found"] as? Bool, true, "\(got)")
            XCTAssertEqual(got["userHandle"] as? String, userID)
            let authData = try XCTUnwrap(WebAuthn.base64URLDecode(got["authenticatorData"] as? String ?? ""))
            let signature = try P256.Signing.ECDSASignature(derRepresentation: try XCTUnwrap(WebAuthn.base64URLDecode(got["signature"] as? String ?? "")))
            XCTAssertTrue(publicKey.isValidSignature(signature, for: authData + clientDataHash))
            XCTAssertEqual(Array(authData.suffix(4)), [0, 0, 0, UInt8(expected)])
        }
        XCTAssertEqual(store.item(id: item.id)?.passkeys?.first?.signCount, 2)

        approve = false
        let cancelled = await store.browserRoute("passkey/get", body: ["origin": origin, "rpId": "example.com", "clientDataHash": WebAuthn.base64URL(clientDataHash)])
        XCTAssertEqual(cancelled["code"] as? String, "cancelled")
        XCTAssertEqual(store.item(id: item.id)?.passkeys?.first?.signCount, 2)

        let events = browserEvents
        XCTAssertTrue(events.contains { $0.kind == .passkeyCreated && $0.outcome == "allowed" && $0.itemID == item.id })
        XCTAssertEqual(events.filter { $0.kind == .passkeyUsed && $0.outcome == "allowed" }.count, 2)
        XCTAssertTrue(events.contains { $0.kind == .passkeyUsed && $0.outcome == "denied" })
    }
}
