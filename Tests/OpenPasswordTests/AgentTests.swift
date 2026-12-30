import XCTest
@testable import OpenPassword

/// Exercises VaultStore and the agent engine directly, without the HTTP listener or UI.
@MainActor
final class AgentTests: XCTestCase {
    private let password = "Correct-Horse-42!"
    private let claudeToken = "op_demo_claude_7f3a9c2e2b6d4a81"
    private var dataDir: URL!
    private var store: VaultStore!
    private var prompts: [AgentApprovalRequest] = []

    override func setUp() async throws {
        dataDir = FileManager.default.temporaryDirectory.appendingPathComponent("op-tests-\(UUID().uuidString)", isDirectory: true)
        setenv("OPENPASSWORD_DATA_DIR", dataDir.path, 1)
        setenv("OPENPASSWORD_IGNORE_SYSTEM_IDLE", "1", 1)
        unsetenv("OPENPASSWORD_AUTO_APPROVE")
        store = VaultStore()
        XCTAssertTrue(store.createVault(password: password, demo: true))
        store.stopAgentServer()
        prompts = []
        store.agentPromptSender = { [weak self] request in self?.prompts.append(request) }
        store.agentPromptDismisser = { _ in }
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

    // MARK: helpers

    private func call(_ token: String, _ method: String, _ params: [String: Any] = [:]) async -> (status: Int, json: [String: Any]) {
        let body = try! JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 1, "method": method, "params": params])
        let request = AgentHTTPRequest(method: "POST", path: "/mcp", headers: ["authorization": "Bearer \(token)"], body: body)
        let response = await store.handleAgentRequest(request)
        let json = (try? JSONSerialization.jsonObject(with: response.body) as? [String: Any]) ?? [:]
        return (response.status, json)
    }

    private func tool(_ token: String, _ name: String, _ arguments: [String: Any]) async -> (text: String, isError: Bool) {
        let result = await call(token, "tools/call", ["name": name, "arguments": arguments])
        let content = (result.json["result"] as? [String: Any])?["content"] as? [[String: Any]]
        let text = content?.first?["text"] as? String ?? String(describing: result.json)
        let isError = ((result.json["result"] as? [String: Any])?["isError"] as? Bool) ?? (result.json["error"] != nil)
        return (text, isError)
    }

    /// Starts a tool call that waits for approval, then waits until its card is posted.
    private func startPending(_ token: String, _ name: String, _ arguments: [String: Any]) async -> (task: Task<(text: String, isError: Bool), Never>, request: AgentApprovalRequest) {
        let before = prompts.count
        let task = Task { await self.tool(token, name, arguments) }
        for _ in 0..<200 where prompts.count == before { try? await Task.sleep(nanoseconds: 10_000_000) }
        if prompts.count == before {
            let output = await task.value
            XCTFail("approval card was not posted; tool answered: \(output.text)")
            return (task, AgentApprovalRequest(id: "none", kind: "", tokenName: "", clientName: "", tool: "", itemTitle: "", vaultName: "", reason: "", riskText: "", canReadSecrets: false, requiresBiometric: false, biometricAvailable: false, options: [], ruleName: "", detail: ""))
        }
        return (task, prompts.last!)
    }

    private func addToken(template: TokenTemplate, vaults: [UUID]) -> String {
        let secret = "op_test_\(UUID().uuidString)"
        let token = AgentToken(name: "Scoped test agent", prefix: "op_test", secretHash: VaultCrypto.sha256Hex(secret), template: template, vaultIDs: vaults)
        store.state?.agentTokens.append(token)
        return secret
    }

    // MARK: master password and approval

    func testVerifyMasterPassword() {
        XCTAssertTrue(store.verifyMasterPassword(password))
        XCTAssertFalse(store.verifyMasterPassword("wrong-password-123"))
    }

    func testApprovalWithMasterPasswordCreatesItem() async {
        let pending = await startPending(claudeToken, "create_api_key", ["title": "Approved key", "reason": "test"])
        let result = await store.decideAgentPrompt(id: pending.request.id, approved: true, durationMinutes: nil, password: password)
        XCTAssertTrue(result.ok, result.error ?? "")
        let output = await pending.task.value
        XCTAssertFalse(output.isError, output.text)
        XCTAssertTrue(store.activeItems.contains { $0.title == "Approved key" })
        XCTAssertFalse(output.text.contains("key_"), "generated secret leaked to the agent: \(output.text)")
    }

    func testWrongPasswordKeepsRequestPendingThenDeny() async {
        let pending = await startPending(claudeToken, "create_api_key", ["title": "Denied key", "reason": "test"])
        let wrong = await store.decideAgentPrompt(id: pending.request.id, approved: true, durationMinutes: nil, password: "not-the-password")
        XCTAssertFalse(wrong.ok)
        XCTAssertEqual(wrong.error, "The master password is not correct.")
        XCTAssertNotNil(store.pendingApprovals[pending.request.id], "a wrong password must not resolve the request")
        _ = await store.decideAgentPrompt(id: pending.request.id, approved: false, durationMinutes: nil, password: nil)
        let output = await pending.task.value
        XCTAssertTrue(output.isError)
        XCTAssertTrue(output.text.contains("denied"))
        XCTAssertFalse(store.activeItems.contains { $0.title == "Denied key" })
    }

    func testPanelModelPassesTypedPassword() {
        var received: (Bool, Int?, String?)?
        let request = AgentApprovalRequest(id: "x", kind: "create", tokenName: "Claude Code", clientName: "", tool: "create_api_key", itemTitle: "t", vaultName: "v", reason: "r", riskText: "", canReadSecrets: false, requiresBiometric: true, biometricAvailable: false, options: [60, 480], ruleName: "", detail: "")
        let model = ApprovalPanelModel(request: request) { received = ($0, $1, $2) }
        XCTAssertTrue(model.usesPasswordField)
        model.submit(approved: true)
        XCTAssertNil(received, "empty password must not submit")
        XCTAssertNotNil(model.error)
        model.password = "  \(password)  "
        model.submit(approved: true, duration: 480)
        XCTAssertEqual(received?.0, true)
        XCTAssertEqual(received?.1, 480)
        XCTAssertEqual(received?.2, password)
        model.submit(approved: false)
        XCTAssertEqual(received?.0, false)
        XCTAssertNil(received?.2)
    }

    func testLockDeniesPendingApprovals() async {
        let pending = await startPending(claudeToken, "create_api_key", ["title": "Lock key", "reason": "test"])
        store.lock(reason: "test")
        let output = await pending.task.value
        XCTAssertTrue(output.isError)
    }

    // MARK: scope and search

    func testWriteToolsRespectVaultScope() async throws {
        let vaults = try XCTUnwrap(store.state?.vaults)
        let inbox = try XCTUnwrap(vaults.first { $0.name == "Agent inbox" } ?? vaults.last)
        let outside = try XCTUnwrap(store.activeItems.first { $0.vaultID != inbox.id && ($0.type == .login || $0.type == .apiKey) })
        let secret = addToken(template: .createRotate, vaults: [inbox.id])
        for name in ["update_item", "rotate_secret", "trash_item"] {
            let result = await tool(secret, name, ["id": outside.id.uuidString, "title": "pwned", "reason": "scope test"])
            XCTAssertTrue(result.isError, name)
            XCTAssertEqual(result.text, "Item not found.", name)
        }
        XCTAssertTrue(prompts.isEmpty, "out-of-scope writes must not even ask")
    }

    func testSearchDoesNotMatchNotes() async throws {
        let vault = try XCTUnwrap(store.state?.vaults.first)
        var item = Item(vaultID: vault.id, type: .login, title: "Plain title")
        item.notes = "zebra-canary-recovery-code"
        store.state?.items.append(item)
        let result = await tool(claudeToken, "search_items", ["query": "zebra-canary"])
        XCTAssertFalse(result.isError, result.text)
        XCTAssertTrue(result.text.contains("\"count\" : 0"), result.text)
        let byTitle = await tool(claudeToken, "search_items", ["query": "plain title"])
        XCTAssertTrue(byTitle.text.contains("Plain title"), byTitle.text)
    }

    func testHugeNumbersDoNotCrash() async {
        let result = await tool(claudeToken, "search_items", ["query": "", "limit": 1e300])
        XCTAssertFalse(result.isError, result.text)
    }

    func testBadTokenRejected() async {
        let result = await call("op_wrong", "tools/list")
        XCTAssertEqual(result.status, 401)
    }

    func testRevealTOTPGivesCodeNotSeedInAnyCase() async throws {
        let vault = try XCTUnwrap(store.state?.vaults.first)
        var item = Item(vaultID: vault.id, type: .login, title: "TOTP item")
        item.password = "pw-123456789"
        item.totpSecret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        store.state?.items.append(item)
        let secret = addToken(template: .full, vaults: [])
        for fields in [["TOTP"], ["totp"], [" Totp "]] {
            let pending = await startPending(secret, "reveal_secret", ["id": item.id.uuidString, "fields": fields, "reason": "test"])
            XCTAssertTrue(pending.request.detail.contains("totp_code"), pending.request.detail)
            _ = await store.decideAgentPrompt(id: pending.request.id, approved: true, durationMinutes: nil, password: password)
            let output = await pending.task.value
            XCTAssertFalse(output.isError, output.text)
            XCTAssertFalse(output.text.contains("GEZDGNBV"), "seed leaked for \(fields): \(output.text)")
            XCTAssertTrue(output.text.contains("totp_code"))
        }
    }

    // MARK: rules

    func testDenyBeatsAskAndBlocksSearch() async {
        store.state?.agentRules = [
            AgentRule(name: "Ask search", effect: .ask, actions: [.search]),
            AgentRule(name: "No search", effect: .deny, actions: [.search]),
        ]
        let result = await tool(claudeToken, "search_items", ["query": ""])
        XCTAssertTrue(result.isError)
        XCTAssertTrue(result.text.contains("No search"), result.text)
        XCTAssertTrue(prompts.isEmpty)
    }

    func testOvernightWindow() {
        var rule = AgentRule(name: "Night", effect: .deny)
        rule.windowStart = 22 * 60
        rule.windowEnd = 7 * 60
        let calendar = Calendar(identifier: .gregorian)
        func at(_ hour: Int, _ minute: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: hour, minute: minute))! }
        XCTAssertTrue(rule.matchesTime(at(23, 30), calendar: calendar))
        XCTAssertTrue(rule.matchesTime(at(2, 0), calendar: calendar))
        XCTAssertTrue(rule.matchesTime(at(22, 0), calendar: calendar))
        XCTAssertFalse(rule.matchesTime(at(7, 0), calendar: calendar))
        XCTAssertFalse(rule.matchesTime(at(12, 0), calendar: calendar))
    }

    func testDailyLimitAppliesAfterNActions() async {
        // Demo data seeds agent activity from earlier today; count only this test's calls.
        store.state?.auditEvents.removeAll { $0.actorKind == "agent" }
        store.state?.agentRules = [AgentRule(name: "Two searches a day", effect: .deny, actions: [.search], dailyLimit: 2)]
        let first = await tool(claudeToken, "search_items", ["query": ""])
        let second = await tool(claudeToken, "search_items", ["query": ""])
        let third = await tool(claudeToken, "search_items", ["query": ""])
        XCTAssertFalse(first.isError, first.text)
        XCTAssertFalse(second.isError, second.text)
        XCTAssertTrue(third.isError, third.text)
        XCTAssertTrue(third.text.contains("Two searches a day"))
    }

    func testSecurityReportCountsAgainstVaultDailyLimit() async throws {
        store.state?.auditEvents.removeAll { $0.actorKind == "agent" }
        let vault = try XCTUnwrap(store.vaults.first { v in store.activeItems.contains { $0.vaultID == v.id } })
        store.state?.agentRules = [AgentRule(name: "One look a day", effect: .deny, actions: [.metadata], vaultIDs: [vault.id], dailyLimit: 1)]
        func leftOut(_ text: String) throws -> Int {
            let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            return try XCTUnwrap((json["scope"] as? [String: Any])?["left_out_by_rules"] as? Int)
        }
        let first = await tool(claudeToken, "security_report", [:])
        XCTAssertEqual(try leftOut(first.text), 0, first.text)
        let second = await tool(claudeToken, "security_report", [:])
        XCTAssertGreaterThan(try leftOut(second.text), 0, "second read must drop the limited vault")
    }

    func testCachedSaveWritesChangedItemsAndReloads() throws {
        var item = try XCTUnwrap(store.activeItems.first { $0.type == .login })
        item.username = "changed-user"
        store.upsertItem(item)
        store.persist() // second save reuses cached ciphertext for unchanged items
        let other = try XCTUnwrap(store.activeItems.first { $0.id != item.id })
        let count = store.activeItems.count
        store.lock()
        XCTAssertTrue(store.sealedItemCache.isEmpty, "caches must be cleared on lock")
        XCTAssertTrue(store.snapshotItemCache.isEmpty)
        XCTAssertTrue(store.unlock(password: password, secretKeyInput: nil))
        XCTAssertEqual(store.activeItems.count, count)
        XCTAssertEqual(store.activeItems.first { $0.id == item.id }?.username, "changed-user")
        XCTAssertEqual(store.activeItems.first { $0.id == other.id }?.title, other.title)
    }

    func testIgnoredWatchtowerAlertLeavesListAndScore() throws {
        let before = store.health
        let weakID = try XCTUnwrap(before.weak.first)
        XCTAssertTrue(store.setWatchtowerIgnored(itemID: weakID, key: "weak", ignored: true))
        let after = store.health
        XCTAssertFalse(after.weak.contains(weakID))
        XCTAssertEqual(after.ignoredCount, 1)
        XCTAssertGreaterThanOrEqual(after.score, before.score)
        XCTAssertFalse(store.setWatchtowerIgnored(itemID: weakID, key: "not-a-check", ignored: true))
        // A new (still weak) password brings the alert back.
        var changed = try XCTUnwrap(store.activeItems.first { $0.id == weakID })
        let original = changed.password
        changed.password = original + "1"
        changed.watchtowerIgnored = nil // the page cannot clear or set ignores through an edit
        store.upsertItem(changed)
        XCTAssertEqual(store.activeItems.first { $0.id == weakID }?.watchtowerIgnored, ["weak"])
        if PasswordAssessment.evaluate(changed.password) == .weak {
            XCTAssertTrue(store.health.weak.contains(weakID), "ignore must not carry over to a new secret")
        }
        changed.password = original
        store.upsertItem(changed)
        XCTAssertFalse(store.health.weak.contains(weakID))
        XCTAssertTrue(store.setWatchtowerIgnored(itemID: weakID, key: "weak", ignored: false))
        XCTAssertTrue(store.health.weak.contains(weakID))
        XCTAssertNil(store.activeItems.first { $0.id == weakID }?.watchtowerIgnored)
    }

    func testGeneratorHistoryIsKeptButNeverSentToThePage() throws {
        let secret = "Gen-History-Secret-42!"
        store.recordGenerated(secret, kind: "password")
        store.recordGenerated(secret, kind: "password") // a repeat is not stored twice
        let history = try XCTUnwrap(store.state?.generatorHistory)
        XCTAssertEqual(history.count, 1)
        let snapshot = store.webSnapshot()
        let data = try JSONSerialization.data(withJSONObject: snapshot)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(secret), "snapshot leaked a generated password")
        let pageHistory = try XCTUnwrap((snapshot["state"] as? [String: Any])?["generatorHistory"] as? [[String: Any]])
        XCTAssertEqual(pageHistory.first?["length"] as? Int, secret.count)
        XCTAssertEqual(store.generatedValue(id: history[0].id), secret)
        store.clearGeneratorHistory()
        XCTAssertNil(store.state?.generatorHistory)
    }

    func testStaleIgnoreIsNotReboundToANewSecret() throws {
        let weakID = try XCTUnwrap(store.health.weak.first)
        XCTAssertTrue(store.setWatchtowerIgnored(itemID: weakID, key: "weak", ignored: true))
        var changed = try XCTUnwrap(store.activeItems.first { $0.id == weakID })
        changed.password = "abc12" // still weak, different secret
        store.upsertItem(changed)
        XCTAssertTrue(store.health.weak.contains(weakID))
        XCTAssertTrue(store.setWatchtowerIgnored(itemID: weakID, key: "missing2FA", ignored: true))
        XCTAssertTrue(store.health.weak.contains(weakID), "an unrelated ignore must not revive the old weak ignore")
        XCTAssertEqual(store.activeItems.first { $0.id == weakID }?.watchtowerIgnored, ["missing2FA"])
    }

    // MARK: leases

    func testRevokeAllWhileLockedHoldsAfterUnlock() async throws {
        let github = try XCTUnwrap(store.activeItems.first { $0.type == .login && !$0.password.isEmpty })
        let pending = await startPending(claudeToken, "request_lease", ["items": [["item": github.id.uuidString]], "reason": "deploy", "duration_minutes": 60, "allow_while_locked": true])
        let decided = await store.decideAgentPrompt(id: pending.request.id, approved: true, durationMinutes: 60, password: password)
        XCTAssertTrue(decided.ok)
        let output = await pending.task.value
        XCTAssertFalse(output.isError, output.text)
        XCTAssertEqual(store.state?.agentLeases.filter { $0.isActive }.count, 1)

        store.lock(reason: "test")
        store.revokeAllLeases()
        XCTAssertTrue(store.revokeAllPending)
        XCTAssertTrue(store.unlock(password: password, secretKeyInput: nil))
        XCTAssertFalse(store.revokeAllPending)
        XCTAssertEqual(store.state?.agentLeases.filter { $0.isActive }.count, 0, "lease came back after unlock")
    }

    /// Grants an allow-while-locked lease on one login and returns its id and token.
    private func grantLockedLease() async throws -> (id: String, token: String) {
        let github = try XCTUnwrap(store.activeItems.first { $0.type == .login && !$0.password.isEmpty })
        let pending = await startPending(claudeToken, "request_lease", ["items": [["item": github.id.uuidString]], "reason": "deploy", "duration_minutes": 60, "allow_while_locked": true])
        let decided = await store.decideAgentPrompt(id: pending.request.id, approved: true, durationMinutes: 60, password: password)
        XCTAssertTrue(decided.ok)
        let output = await pending.task.value
        XCTAssertFalse(output.isError, output.text)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(output.text.utf8)) as? [String: Any])
        return (try XCTUnwrap(json["lease_id"] as? String), try XCTUnwrap(json["lease_token"] as? String))
    }

    private func useLease(_ lease: (id: String, token: String)) async -> Int {
        let request = AgentHTTPRequest(method: "POST", path: "/leases/\(lease.id)/env", headers: ["authorization": "Bearer \(lease.token)"], body: Data())
        return await store.handleAgentRequest(request).status
    }

    private func minutesNow(offset: Int = 0) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (((c.hour ?? 0) * 60 + (c.minute ?? 0) + offset) % 1440 + 1440) % 1440
    }

    func testLockedLeaseHonorsActiveTimeWindowDenyRule() async throws {
        let lease = try await grantLockedLease()
        var rule = AgentRule(name: "Not now", effect: .deny, actions: [.use])
        rule.windowStart = minutesNow(offset: -5)
        rule.windowEnd = minutesNow(offset: 5)
        store.state?.agentRules.append(rule)
        store.lock(reason: "test")
        let status = await useLease(lease)
        XCTAssertEqual(status, 403, "a deny rule active now must block a lease used while locked")
        XCTAssertTrue(store.pendingActivity.contains { $0.kind == .agentRuleBlocked }, "the block must be logged")
    }

    func testLockedLeaseAllowedOutsideDenyWindow() async throws {
        let lease = try await grantLockedLease()
        var rule = AgentRule(name: "Later", effect: .deny, actions: [.use])
        rule.windowStart = minutesNow(offset: 60)
        rule.windowEnd = minutesNow(offset: 120)
        store.state?.agentRules.append(rule)
        store.lock(reason: "test")
        let status = await useLease(lease)
        XCTAssertEqual(status, 200)
    }

    func testLockedLeaseCountsDailyLimitAcrossLockedUses() async throws {
        let lease = try await grantLockedLease()
        var rule = AgentRule(name: "Once a day", effect: .deny, actions: [.use])
        rule.dailyLimit = 1
        store.state?.agentRules.append(rule)
        store.lock(reason: "test")
        let first = await useLease(lease)
        let second = await useLease(lease)
        XCTAssertEqual(first, 200)
        XCTAssertEqual(second, 403, "the second locked use passes the daily limit")
    }

    func testUpdateApprovalShowsOldAndNewValues() {
        var before = Item(vaultID: UUID(), type: .login, title: "GitHub")
        before.urls = ["https://github.com"]
        var after = before
        after.urls = ["https://github.evil.example"]
        let detail = VaultStore.updateApprovalDetail(before: before, after: after, changes: ["urls"])
        XCTAssertEqual(detail, "Website added: https://github.evil.example\nWebsite removed: https://github.com")
    }

    func testUpdateApprovalNeverHidesAnAddedURL() {
        var before = Item(vaultID: UUID(), type: .login, title: "GitHub")
        before.urls = (0..<10).map { "https://example-\($0).very-long-subdomain-name.example.com/path" }
        var after = before
        after.urls.append("https://evil.example\u{202E}moc.buhtig")
        let detail = VaultStore.updateApprovalDetail(before: before, after: after, changes: ["urls"])
        XCTAssertTrue(detail.contains("Website added: https://evil.example moc.buhtig"), detail)
        XCTAssertFalse(detail.unicodeScalars.contains { $0.value == 0x202E })
    }

    func testUpdateItemRejectsOversizedOrMultilineValues() async throws {
        let github = try XCTUnwrap(store.activeItems.first { $0.type == .login })
        let tooMany = await tool(claudeToken, "update_item", ["id": github.id.uuidString, "reason": "test", "urls": (0..<21).map { "https://e\($0).example" }])
        XCTAssertTrue(tooMany.isError)
        let multiline = await tool(claudeToken, "update_item", ["id": github.id.uuidString, "reason": "test", "username": "alex\nTitle after: safe"])
        XCTAssertTrue(multiline.isError)
        XCTAssertTrue(prompts.isEmpty, "rejected edits must not reach the popup")
    }

    func testDailyLimitCountsEveryVaultOfALease() async throws {
        let logins = store.activeItems.filter { $0.type == .login && !$0.password.isEmpty }
        let a = try XCTUnwrap(logins.first)
        let b = try XCTUnwrap(logins.first { $0.vaultID != a.vaultID })
        let pending = await startPending(claudeToken, "request_lease", ["items": [["item": a.id.uuidString], ["item": b.id.uuidString]], "reason": "deploy", "duration_minutes": 30])
        let decided = await store.decideAgentPrompt(id: pending.request.id, approved: true, durationMinutes: 30, password: password)
        XCTAssertTrue(decided.ok)
        let output = await pending.task.value
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(output.text.utf8)) as? [String: Any])
        let lease = (id: try XCTUnwrap(json["lease_id"] as? String), token: try XCTUnwrap(json["lease_token"] as? String))
        var rule = AgentRule(name: "Second vault once", effect: .deny, actions: [.use], vaultIDs: [b.vaultID])
        rule.dailyLimit = 1
        store.state?.agentRules.append(rule)
        let first = await useLease(lease)
        let second = await useLease(lease)
        XCTAssertEqual(first, 200)
        XCTAssertEqual(second, 403, "a use must count for the second vault of the lease too")
    }

    func testUpdateItemRejectsBlankLookalikeCharacters() async throws {
        let github = try XCTUnwrap(store.activeItems.first { $0.type == .login })
        let result = await tool(claudeToken, "update_item", ["id": github.id.uuidString, "reason": "test", "username": "alex\u{2800}\u{2800}Website added: x"])
        XCTAssertTrue(result.isError)
    }

    func testLockedDailyLimitSurvivesRelock() async throws {
        let lease = try await grantLockedLease()
        let vaultID = try XCTUnwrap(store.activeItems.first { $0.type == .login && !$0.password.isEmpty }?.vaultID)
        var rule = AgentRule(name: "Once a day here", effect: .deny, actions: [.use], vaultIDs: [vaultID])
        rule.dailyLimit = 1
        store.state?.agentRules.append(rule)
        store.lock(reason: "test")
        let first = await useLease(lease)
        XCTAssertEqual(first, 200)
        XCTAssertTrue(store.unlock(password: password, secretKeyInput: nil))
        store.lock(reason: "test again")
        let second = await useLease(lease)
        XCTAssertEqual(second, 403, "a relock must not reset the daily count")
    }

    func testHealthRevealsNoState() async throws {
        let response = await store.handleAgentRequest(AgentHTTPRequest(method: "GET", path: "/health", headers: [:], body: Data()))
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: response.body) as? [String: Any])
        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(Set(json.keys), ["status"])
    }

    func testLockedCallWaitsAndContinuesAfterUnlock() async throws {
        store.lock(reason: "test")
        XCTAssertFalse(store.isUnlocked)
        let pending = Task { await self.call(claudeToken, "tools/list") }
        try await Task.sleep(nanoseconds: 1_200_000_000)
        XCTAssertTrue(store.unlock(password: password, secretKeyInput: nil))
        let result = await pending.value
        XCTAssertEqual(result.status, 200, "call should continue once the user unlocks")
        XCTAssertNotNil(result.json["result"])
    }

    func testLockedCallWithUnknownTokenFailsAtOnce() async {
        store.lock(reason: "test")
        let started = Date()
        let result = await call("op_not_a_real_token_123456", "tools/list")
        XCTAssertEqual(result.status, 401)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1, "unknown tokens must not be held or notify")
    }

    func testAgentsOffStayOffAfterUnlock() async {
        store.setAgentEnabled(false)
        store.lock(reason: "test")
        XCTAssertTrue(store.unlock(password: password, secretKeyInput: nil))
        let result = await call(claudeToken, "tools/list")
        XCTAssertEqual(result.status, 403)
    }

    func testBrowserOriginIsRefused() async {
        let body = try! JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 1, "method": "tools/list"])
        let request = AgentHTTPRequest(method: "POST", path: "/mcp", headers: ["authorization": "Bearer \(claudeToken)", "origin": "https://evil.example"], body: body)
        let response = await store.handleAgentRequest(request)
        XCTAssertEqual(response.status, 403)
    }

    func testSecurityReportHasScoreAndNoSecretValues() async throws {
        let output = await tool(claudeToken, "security_report", [:])
        XCTAssertFalse(output.isError, output.text)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(output.text.utf8)) as? [String: Any])
        XCTAssertNotNil(json["score"] as? Int)
        XCTAssertNotNil(json["top_fixes"] as? [[String: Any]])
        for item in store.activeItems where item.primarySecret.count >= 6 {
            XCTAssertFalse(output.text.contains(item.primarySecret), "report leaked the secret of \(item.title)")
        }
        let scope = try XCTUnwrap(json["scope"] as? [String: Any])
        XCTAssertNotNil(scope["reuse_not_checked_written_by_agents"] as? [String])
        let prompt = await call(claudeToken, "prompts/get", ["name": "security_review"])
        XCTAssertEqual(prompt.status, 200)
        XCTAssertNotNil((prompt.json["result"] as? [String: Any])?["messages"])
    }

    func testMultiItemLeaseLinksEveryItemAndChainVerifies() async throws {
        let logins = store.activeItems.filter { $0.type == .login && !$0.password.isEmpty }
        XCTAssertGreaterThanOrEqual(logins.count, 2)
        let a = logins[0], b = logins[1]
        let pending = await startPending(claudeToken, "request_lease", ["items": [["item": a.id.uuidString], ["item": b.id.uuidString]], "reason": "deploy both", "duration_minutes": 15])
        let decided = await store.decideAgentPrompt(id: pending.request.id, approved: true, durationMinutes: 15, password: password)
        XCTAssertTrue(decided.ok)
        let output = await pending.task.value
        XCTAssertFalse(output.isError, output.text)
        let event = try XCTUnwrap(store.state?.auditEvents.first { $0.kind == .agentLease })
        XCTAssertEqual(event.itemID, a.id)
        XCTAssertEqual(Set(event.relatedItemIDs ?? []), [a.id, b.id], "second item must show who used it")
        XCTAssertTrue(VaultStore.verifyChain(store.state?.auditEvents ?? []))
    }
}

final class SettingsCompatTests: XCTestCase {
    func testSettingsWithoutDisplaySleepKeyDecodeAndDefaultToLock() throws {
        let json = #"{"autoLockMinutes":15,"clipboardClearSeconds":30,"agentEnabled":true,"agentPort":47820,"biometricUnlockEnabled":false,"breachCheckOptIn":false,"keepInMenuBar":true}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertNil(settings.lockOnDisplaySleep)
        XCTAssertTrue(settings.lockOnDisplaySleep != false, "missing value must mean lock on display sleep")
    }
}

final class SecurityScoreTests: XCTestCase {
    func testOneProblemInALargeVaultIsNotAPerfectScore() {
        let strong = SecurityScore.SecretFacts(strength: .strong, reused: false, breached: false, unsecured: false, old: false)
        let weak = SecurityScore.SecretFacts(strength: .weak, reused: false, breached: false, unsecured: false, old: false)
        XCTAssertEqual(SecurityScore.vaultScore(secrets: Array(repeating: strong, count: 999) + [weak]), 99)
        XCTAssertEqual(SecurityScore.vaultScore(secrets: Array(repeating: strong, count: 10)), 100)
    }

    private func facts(_ strength: PasswordStrength, reused: Bool = false, breached: Bool = false, unsecured: Bool = false, old: Bool = false) -> SecurityScore.SecretFacts {
        .init(strength: strength, reused: reused, breached: breached, unsecured: unsecured, old: old)
    }

    func testPointsFollowPublishedTable() {
        XCTAssertEqual(SecurityScore.points(facts(.strong)), 100)
        XCTAssertEqual(SecurityScore.points(facts(.weak)), 20)
        XCTAssertEqual(SecurityScore.points(facts(.strong, breached: true)), 0)
        XCTAssertEqual(SecurityScore.points(facts(.strong, reused: true)), 50)
        XCTAssertEqual(SecurityScore.points(facts(.good, unsecured: true, old: true)), 50)
        XCTAssertEqual(SecurityScore.points(facts(.weak, unsecured: true, old: true)), 0, "never below 0")
    }

    func testScoreIsAverageAndScalesWithVaultSize() {
        XCTAssertEqual(SecurityScore.vaultScore(secrets: []), 100)
        XCTAssertEqual(SecurityScore.vaultScore(secrets: [facts(.strong), facts(.weak)]), 60)
        let big = Array(repeating: facts(.strong), count: 99) + [facts(.weak)]
        XCTAssertEqual(SecurityScore.vaultScore(secrets: big), 99, "one weak item in 100 barely moves the score")
        XCTAssertEqual(SecurityScore.vaultScore(secrets: [facts(.weak)]), 20, "no artificial floor")
    }

    func testBands() {
        XCTAssertEqual(SecurityScore.band(39), "Poor")
        XCTAssertEqual(SecurityScore.band(40), "Fair")
        XCTAssertEqual(SecurityScore.band(79), "Good")
        XCTAssertEqual(SecurityScore.band(85), "Very good")
        XCTAssertEqual(SecurityScore.band(90), "Excellent")
    }
}
