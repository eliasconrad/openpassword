import Foundation
import CryptoKit

struct ApprovalSpec {
    let kind: String
    let token: AgentToken
    let tool: String
    let itemTitle: String
    let vaultName: String
    let reason: String
    let riskText: String
    let requiresBiometric: Bool
    let options: [Int]
    let ruleName: String
    let detail: String

    init(kind: String, token: AgentToken, tool: String, itemTitle: String, vaultName: String, reason: String, riskText: String, requiresBiometric: Bool = false, options: [Int] = [], ruleName: String = "", detail: String = "") {
        self.kind = kind
        self.token = token
        self.tool = tool
        self.itemTitle = itemTitle
        self.vaultName = vaultName
        self.reason = reason
        self.riskText = riskText
        self.requiresBiometric = requiresBiometric
        self.options = options
        self.ruleName = ruleName
        self.detail = detail
    }
}

struct AgentRuleDecision {
    var blockRule: AgentRule?
    var askRule: AgentRule?
}

extension VaultStore {
    // MARK: - Rule engine

    func evaluateRules(token: AgentToken, action: AgentAction, vaultID: UUID?, itemType: ItemType?) -> AgentRuleDecision {
        guard let current = state else { return AgentRuleDecision() }
        var decision = AgentRuleDecision()
        let now = Date()
        for rule in current.agentRules where rule.enabled {
            guard rule.matchesScope(tokenID: token.id, action: action, vaultID: vaultID, itemType: itemType) else { continue }
            guard rule.matchesTime(now) else { continue }
            if let limit = rule.dailyLimit {
                let used = dailyActionCount(token: token, rule: rule, action: action, vaultID: vaultID)
                if used < limit { continue }
            }
            switch rule.effect {
            case .deny:
                if decision.blockRule == nil { decision.blockRule = rule }
            case .ask:
                if decision.askRule == nil { decision.askRule = rule }
            case .allow:
                break
            }
        }
        if decision.blockRule != nil { decision.askRule = nil }
        return decision
    }

    func dailyActionCount(token: AgentToken, rule: AgentRule, action: AgentAction, vaultID: UUID?) -> Int {
        guard let current = state else { return 0 }
        let start = Calendar.current.startOfDay(for: Date())
        let actor = "Agent · \(token.name)"
        let kinds: [AuditKind]
        switch action {
        case .metadata, .search, .reveal: kinds = [.agentAccess]
        case .use: kinds = [.agentLeaseUsed]
        case .create: kinds = [.agentCreate]
        case .update: kinds = [.agentUpdate]
        case .rotate: kinds = [.agentRotate]
        case .trash: kinds = [.agentTrash]
        }
        return current.auditEvents.filter { event in
            event.date >= start && event.actorKind == "agent" && event.actor == actor && kinds.contains(event.kind) && event.outcome == "allowed"
                && (rule.vaultIDs.isEmpty || (vaultID != nil && (event.vaultID == vaultID
                    || (event.relatedItemIDs ?? []).contains { self.item(id: $0)?.vaultID == vaultID })))
        }.count
    }

    /// Gate for tools that normally do not prompt (metadata, search, generate).
    func ruleGate(token: AgentToken, action: AgentAction, vaultID: UUID?, itemType: ItemType?, itemTitle: String, reason: String, tool: String) async -> String? {
        let decision = evaluateRules(token: token, action: action, vaultID: vaultID, itemType: itemType)
        if let rule = decision.blockRule {
            recordAgentActivity(kind: .agentRuleBlocked, title: "Blocked \(tool) by rule \(rule.name)", detail: itemTitle, token: token, outcome: "blocked", reason: reason, tool: tool, vaultID: vaultID, ruleName: rule.name)
            return "Blocked by rule \"\(rule.name)\"."
        }
        if let rule = decision.askRule {
            let outcome = await requestAgentApproval(ApprovalSpec(
                kind: "rule",
                token: token,
                tool: tool,
                itemTitle: itemTitle,
                vaultName: vaultName(vaultID),
                reason: reason,
                riskText: "Rule \"\(rule.name)\" requires your approval for this action.",
                ruleName: rule.name,
                detail: "Rule: \(ruleSummary(rule))"
            ))
            if !outcome.approved {
                recordAgentActivity(kind: .agentDenied, title: "Denied \(tool)", detail: itemTitle, token: token, outcome: "denied", reason: reason, tool: tool, vaultID: vaultID, ruleName: rule.name)
                return "The user denied this request in OpenPassword."
            }
        }
        return nil
    }

    /// Returns the blocking rule for tools that already present an approval card.
    func blockingRule(token: AgentToken, action: AgentAction, vaultID: UUID?, itemType: ItemType?, itemTitle: String, reason: String, tool: String) -> String? {
        let decision = evaluateRules(token: token, action: action, vaultID: vaultID, itemType: itemType)
        guard let rule = decision.blockRule else { return nil }
        recordAgentActivity(kind: .agentRuleBlocked, title: "Blocked \(tool) by rule \(rule.name)", detail: itemTitle, token: token, outcome: "blocked", reason: reason, tool: tool, vaultID: vaultID, ruleName: rule.name)
        return "Blocked by rule \"\(rule.name)\"."
    }

    /// Snapshot, at lock time, of every enabled deny rule that can block this lease's items.
    func retainedRuleChecks(for lease: AgentLease, token: AgentToken) -> [RetainedRuleCheck] {
        guard let current = state else { return [] }
        let targets = lease.itemIDs.compactMap { item(id: $0) }.map { ($0.vaultID, $0.type) }
        let day = Calendar.current.startOfDay(for: Date())
        var checks: [RetainedRuleCheck] = []
        for rule in current.agentRules where rule.enabled && rule.effect == .deny {
            let matching = targets.filter { rule.matchesScope(tokenID: token.id, action: .use, vaultID: $0.0, itemType: $0.1) }
            guard !matching.isEmpty else { continue }
            // Any covered vault at its limit blocks the lease, so keep the highest count.
            let baseline = rule.dailyLimit == nil ? 0 : (matching.map { dailyActionCount(token: token, rule: rule, action: .use, vaultID: $0.0) }.max() ?? 0)
            checks.append(RetainedRuleCheck(rule: rule, baseline: baseline, day: day))
        }
        return checks
    }

    /// Deny rule that blocks a retained lease right now. Daily counts add the locked uses of
    /// the same token, which can only block earlier than the unlocked count would.
    func lockedLeaseBlockingRule(leaseKey: String, tokenID: UUID, now: Date = Date()) -> AgentRule? {
        let today = Calendar.current.startOfDay(for: now)
        let lockedUsesToday = (lockedLeaseUseDates[tokenID] ?? []).filter { $0 >= today }.count
        for check in retainedLeaseRules[leaseKey] ?? [] {
            guard check.rule.matchesTime(now) else { continue }
            if let limit = check.rule.dailyLimit {
                let used = (check.day == today ? check.baseline : 0) + lockedUsesToday
                if used < limit { continue }
            }
            return check.rule
        }
        return nil
    }

    // MARK: - Approvals

    func requestAgentApproval(_ spec: ApprovalSpec) async -> AgentApprovalOutcome {
        if envAutoApprove { return AgentApprovalOutcome(approved: true, durationMinutes: nil) }
        guard let sender = agentPromptSender else { return AgentApprovalOutcome(approved: false, durationMinutes: nil) }
        let approvalID = UUID().uuidString
        let request = AgentApprovalRequest(
            id: approvalID,
            kind: spec.kind,
            tokenName: spec.token.name,
            clientName: agentClients[spec.token.id] ?? "MCP client",
            tool: spec.tool,
            itemTitle: spec.itemTitle,
            vaultName: spec.vaultName,
            reason: spec.reason,
            riskText: spec.riskText,
            canReadSecrets: spec.kind == "reveal",
            requiresBiometric: true,
            biometricAvailable: KeychainStore.canUseBiometrics,
            options: spec.options,
            ruleName: spec.ruleName,
            detail: spec.detail
        )
        return await withCheckedContinuation { (continuation: CheckedContinuation<AgentApprovalOutcome, Never>) in
            pendingApprovals[approvalID] = continuation
            agentApprovalRequests[approvalID] = request
            sender(request)
            agentApprovalTimers[approvalID] = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 120_000_000_000)
                guard !Task.isCancelled else { return }
                self?.resolveAgentApproval(id: approvalID, approved: false, durationMinutes: nil)
            }
        }
    }

    /// Runs the confirmation step for an approval decision and resolves the waiting request.
    /// Used by both the native background approval panel and the legacy web decision action.
    func decideAgentPrompt(id: String, approved: Bool, durationMinutes: Int?, password: String?) async -> (ok: Bool, error: String?) {
        if approved {
            let request = agentApprovalRequests[id]
            let tokenName = request?.tokenName ?? "agent"
            let kind = request?.kind ?? "access"
            let candidate = (password ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !candidate.isEmpty {
                guard verifyMasterPassword(candidate) else {
                    return (false, "The master password is not correct.")
                }
            } else if request?.biometricAvailable == true {
                // The system sheet accepts Touch ID or the Mac login password.
                let confirmed = await KeychainStore.authenticate(reason: "Approve \(kind) access for \(tokenName)", allowDevicePasscode: true)
                guard confirmed else {
                    return (false, "Touch ID confirmation failed or was cancelled. Try again or use your master password.")
                }
            } else {
                return (false, "Enter your master password to approve.")
            }
        }
        resolveAgentApproval(id: id, approved: approved, durationMinutes: durationMinutes)
        return (true, nil)
    }

    func resolveAgentApproval(id: String, approved: Bool, durationMinutes: Int?) {
        guard let continuation = pendingApprovals.removeValue(forKey: id) else { return }
        agentApprovalTimers[id]?.cancel()
        agentApprovalTimers.removeValue(forKey: id)
        let request = agentApprovalRequests.removeValue(forKey: id)
        agentPromptDismisser?(id)
        usageEvents.record(approved ? "approval:approved" : "approval:denied", source: "app")
        var duration = durationMinutes
        if let request, let selected = duration, !request.options.contains(selected) { duration = nil }
        continuation.resume(returning: AgentApprovalOutcome(approved: approved, durationMinutes: approved ? duration : nil))
    }

    func recordAgentActivity(
        kind: AuditKind,
        title: String,
        detail: String = "",
        token: AgentToken,
        outcome: String = "allowed",
        reason: String = "",
        tool: String = "",
        vaultID: UUID? = nil,
        itemID: UUID? = nil,
        relatedItemIDs: [UUID]? = nil,
        fields: [String] = [],
        ruleName: String = "",
        durationMs: Int? = nil
    ) {
        guard isUnlocked else { return }
        addAudit(
            kind,
            title: title,
            detail: detail,
            actor: "Agent · \(token.name)",
            actorKind: "agent",
            outcome: outcome,
            reason: reason,
            tool: tool,
            clientName: agentClients[token.id] ?? "",
            durationMs: durationMs,
            ruleName: ruleName,
            fields: fields,
            vaultID: vaultID,
            itemID: itemID,
            relatedItemIDs: relatedItemIDs
        )
    }

    // MARK: - HTTP entry

    func handleAgentRequest(_ request: AgentHTTPRequest) async -> AgentHTTPResponse {
        let path = request.path.components(separatedBy: "?").first ?? request.path
        if path == "/health" {
            // Liveness only: no lock state or lease count for unauthenticated callers.
            return AgentHTTPResponse.json(status: 200, object: ["status": "ok"])
        }
        // Browsers send Origin; local agents and the CLI do not. Refuse web pages outright.
        if request.headers["origin"] != nil {
            return AgentHTTPResponse.json(status: 403, object: ["error": "Browser requests are not allowed"])
        }
        if path.hasPrefix("/browser/") {
            return await handleBrowserRequest(request, path: path)
        }
        // The listener can stay up for the browser; the agent switch is checked per request.
        if (isUnlocked && !settings.agentEnabled) || (!isUnlocked && agentEnabledAtLastUnlock == false) {
            return AgentHTTPResponse.json(status: 403, object: ["error": "Agent access is turned off in OpenPassword"])
        }
        if path.hasPrefix("/leases/") {
            return await handleLeaseRequest(request, path: path)
        }
        guard path == "/mcp" else {
            return AgentHTTPResponse.json(status: 404, object: ["error": "Not found"])
        }
        guard request.method == "POST" else {
            return AgentHTTPResponse.json(status: 405, object: ["error": "Use POST /mcp"])
        }
        if !isUnlocked {
            // Like an unlock prompt: authenticate, tell the user, and hold the call briefly.
            guard let header = request.headers["authorization"], header.lowercased().hasPrefix("bearer ") else {
                return AgentHTTPResponse.json(status: 401, object: ["error": "Missing bearer token"])
            }
            let lockedSecret = String(header.dropFirst(7)).trimmingCharacters(in: .whitespaces)
            if let hashes = lockedTokenHashes {
                let lockedHash = VaultCrypto.sha256Hex(lockedSecret)
                guard hashes.contains(where: { VaultCrypto.constantTimeEquals($0, lockedHash) }) else {
                    return AgentHTTPResponse.json(status: 401, object: ["error": "Invalid, expired, or revoked token"])
                }
            } else {
                // Cold start, never unlocked: token hashes are still encrypted. Accept only
                // well-formed tokens; the notification text is generic and throttled.
                guard lockedSecret.hasPrefix("op_"), lockedSecret.count >= 20 else {
                    return AgentHTTPResponse.json(status: 401, object: ["error": "Invalid token"])
                }
            }
            guard heldLockedRequests < 4 else {
                return AgentHTTPResponse.json(status: 503, object: ["error": "Vault is locked. Ask the user to unlock OpenPassword, then retry."])
            }
            heldLockedRequests += 1
            defer { heldLockedRequests -= 1 }
            AgentUnlockNotifier.shared.agentWaitingWhileLocked()
            let deadline = Date().addingTimeInterval(120)
            let generation = lockedWaitGeneration
            while !isUnlocked, generation == lockedWaitGeneration, Date() < deadline {
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        guard isUnlocked, let current = state else {
            return AgentHTTPResponse.json(status: 503, object: ["error": "Vault is locked. The user was notified; ask them to unlock OpenPassword, then retry."])
        }
        guard current.settings.agentEnabled else {
            return AgentHTTPResponse.json(status: 403, object: ["error": "Agent access is turned off in OpenPassword."])
        }
        guard let header = request.headers["authorization"], header.lowercased().hasPrefix("bearer ") else {
            return AgentHTTPResponse.json(status: 401, object: ["error": "Missing bearer token"])
        }
        let secret = String(header.dropFirst(7)).trimmingCharacters(in: .whitespaces)
        let hash = VaultCrypto.sha256Hex(secret)
        guard var token = current.agentTokens.first(where: { $0.isUsable && VaultCrypto.constantTimeEquals($0.secretHash, hash) }) else {
            return AgentHTTPResponse.json(status: 401, object: ["error": "Invalid, expired, or revoked token"])
        }
        guard let payload = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any] else {
            return AgentHTTPResponse.json(status: 400, object: ["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]] as [String: Any])
        }
        if token.lastUsedAt == nil || Date().timeIntervalSince(token.lastUsedAt ?? .distantPast) > 30 {
            if let index = state?.agentTokens.firstIndex(where: { $0.id == token.id }) {
                state?.agentTokens[index].lastUsedAt = Date()
            }
        }
        token.lastUsedAt = Date()
        touch()

        if payload["method"] as? String == "initialize", let params = payload["params"] as? [String: Any], let client = params["clientInfo"] as? [String: Any] {
            let name = (client["name"] as? String) ?? "MCP client"
            let version = (client["version"] as? String) ?? ""
            agentClients[token.id] = version.isEmpty ? name : "\(name) \(version)"
        }

        let response = await processMCP(payload: payload, token: token)
        persist()
        return response
    }

    // MARK: - Lease secret delivery

    private func handleLeaseRequest(_ request: AgentHTTPRequest, path: String) async -> AgentHTTPResponse {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count == 3, parts[0] == "leases", parts[2] == "env" else {
            return AgentHTTPResponse.json(status: 404, object: ["error": "Not found"])
        }
        guard request.method == "POST" else {
            return AgentHTTPResponse.json(status: 405, object: ["error": "Use POST /leases/<id>/env"])
        }
        guard let leaseUUID = UUID(uuidString: parts[1]) else {
            return AgentHTTPResponse.json(status: 404, object: ["error": "Unknown lease"])
        }
        guard let header = request.headers["authorization"], header.lowercased().hasPrefix("bearer ") else {
            return AgentHTTPResponse.json(status: 401, object: ["error": "Missing lease token"])
        }
        let leaseToken = String(header.dropFirst(7)).trimmingCharacters(in: .whitespaces)
        let hash = VaultCrypto.sha256Hex(leaseToken)

        if isUnlocked, let current = state, !current.settings.agentEnabled {
            return AgentHTTPResponse.json(status: 403, object: ["error": "Agent access is turned off in OpenPassword."])
        }
        if isUnlocked, let current = state, let lease = current.agentLeases.first(where: { $0.id == leaseUUID }) {
            guard VaultCrypto.constantTimeEquals(lease.tokenHash, hash) else {
                return AgentHTTPResponse.json(status: 401, object: ["error": "Invalid lease token"])
            }
            guard lease.revokedAt == nil else {
                return AgentHTTPResponse.json(status: 403, object: ["error": "Lease was revoked"])
            }
            guard lease.expiresAt > Date() else {
                return AgentHTTPResponse.json(status: 410, object: ["error": "Lease expired"])
            }
            guard let token = current.agentTokens.first(where: { $0.id == lease.tokenID && $0.isUsable }) else {
                return AgentHTTPResponse.json(status: 401, object: ["error": "Agent token is no longer active"])
            }
            var blocked: String?
            for itemID in lease.itemIDs {
                if let item = item(id: itemID) {
                    if let reason = blockingRule(token: token, action: .use, vaultID: item.vaultID, itemType: item.type, itemTitle: item.title, reason: "lease use", tool: "lease_env") {
                        blocked = reason
                        break
                    }
                }
            }
            if let blocked {
                persist()
                return AgentHTTPResponse.json(status: 403, object: ["error": blocked])
            }
            if let index = state?.agentLeases.firstIndex(where: { $0.id == leaseUUID }) {
                state?.agentLeases[index].useCount += 1
            }
            recordAgentActivity(kind: .agentLeaseUsed, title: "Agent used lease", detail: "\(lease.itemTitles.joined(separator: ", ")) · env: \(lease.secrets.keys.sorted().joined(separator: ", "))", token: token, reason: "", tool: "lease_env", vaultID: item(id: lease.itemIDs.first ?? UUID())?.vaultID, itemID: lease.itemIDs.first, relatedItemIDs: lease.itemIDs, fields: lease.secrets.keys.sorted())
            persist()
            return AgentHTTPResponse.json(status: 200, object: [
                "lease_id": lease.id.uuidString,
                "env": lease.secrets,
                "expires_at": ISO8601DateFormatter().string(from: lease.expiresAt),
                "item_titles": lease.itemTitles,
            ])
        }

        // Locked vault: only retained leases granted by the user before locking are available.
        guard !isUnlocked, var lease = retainedLeases[leaseUUID.uuidString] else {
            return AgentHTTPResponse.json(status: 404, object: ["error": "Unknown lease or vault is locked"])
        }
        guard VaultCrypto.constantTimeEquals(lease.tokenHash, hash) else {
            return AgentHTTPResponse.json(status: 401, object: ["error": "Invalid lease token"])
        }
        guard lease.revokedAt == nil, lease.expiresAt > Date() else {
            retainedLeases.removeValue(forKey: leaseUUID.uuidString)
            return AgentHTTPResponse.json(status: 403, object: ["error": "Lease expired or revoked"])
        }
        if let rule = lockedLeaseBlockingRule(leaseKey: leaseUUID.uuidString, tokenID: lease.tokenID) {
            recordActivityWhileLocked(kind: .agentRuleBlocked, title: "Blocked lease_env by rule \(rule.name)", detail: lease.itemTitles.joined(separator: ", "), actor: "Agent · \(lease.tokenName)", actorKind: "agent", outcome: "blocked", reason: "lease use", tool: "lease_env", vaultID: retainedLeaseVaults[leaseUUID.uuidString], itemID: lease.itemIDs.first, relatedItemIDs: lease.itemIDs)
            return AgentHTTPResponse.json(status: 403, object: ["error": "Blocked by rule \"\(rule.name)\"."])
        }
        lease.useCount += 1
        retainedLeases[leaseUUID.uuidString] = lease
        lockedLeaseUseDates[lease.tokenID, default: []].append(Date())
        recordActivityWhileLocked(kind: .agentLeaseUsed, title: "Agent used lease while locked", detail: "\(lease.itemTitles.joined(separator: ", ")) · env: \(lease.secrets.keys.sorted().joined(separator: ", "))", actor: "Agent · \(lease.tokenName)", actorKind: "agent", outcome: "allowed", tool: "lease_env", vaultID: retainedLeaseVaults[leaseUUID.uuidString], itemID: lease.itemIDs.first, fields: lease.secrets.keys.sorted(), relatedItemIDs: lease.itemIDs)
        return AgentHTTPResponse.json(status: 200, object: [
            "lease_id": lease.id.uuidString,
            "env": lease.secrets,
            "expires_at": ISO8601DateFormatter().string(from: lease.expiresAt),
            "item_titles": lease.itemTitles,
        ])
    }

    // MARK: - MCP protocol

    private func processMCP(payload: [String: Any], token: AgentToken) async -> AgentHTTPResponse {
        let method = payload["method"] as? String ?? ""
        let idValue = payload["id"]

        if idValue == nil {
            return AgentHTTPResponse(status: 202, headers: [:], body: Data())
        }

        func success(_ result: Any) -> AgentHTTPResponse {
            var body: [String: Any] = ["jsonrpc": "2.0", "result": result]
            if let idValue { body["id"] = idValue }
            return AgentHTTPResponse.json(status: 200, object: body)
        }
        func failure(_ code: Int, _ message: String) -> AgentHTTPResponse {
            var body: [String: Any] = ["jsonrpc": "2.0", "error": ["code": code, "message": message]]
            if let idValue { body["id"] = idValue }
            return AgentHTTPResponse.json(status: 200, object: body)
        }
        func toolResult(_ text: String, isError: Bool) -> AgentHTTPResponse {
            success(["content": [["type": "text", "text": text]], "isError": isError])
        }

        let params = payload["params"] as? [String: Any] ?? [:]

        switch method {
        case "initialize":
            let protocolVersion = params["protocolVersion"] as? String ?? "2025-03-26"
            return success([
                "protocolVersion": protocolVersion,
                "capabilities": ["tools": [String: Any](), "prompts": [String: Any]()],
                "serverInfo": ["name": "openpassword", "version": "0.2.0"],
                "instructions": "OpenPassword vault access. Use request_lease to use secrets without seeing them. Every sensitive action needs approval in the OpenPassword app.",
            ])
        case "ping":
            return success([String: Any]())
        case "tools/list":
            return success(["tools": mcpToolDefinitions(for: token.template)])
        case "prompts/list":
            return success(["prompts": [["name": "security_review", "description": "Explain my OpenPassword security score and what to fix first."]]])
        case "prompts/get":
            guard (params["name"] as? String) == "security_review" else { return failure(-32602, "Unknown prompt") }
            return success([
                "description": "Explain my OpenPassword security score and what to fix first.",
                "messages": [["role": "user", "content": ["type": "text", "text": Self.securityReviewPrompt]]],
            ])
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            guard allowedToolNames(for: token.template).contains(name) else {
                recordAgentActivity(kind: .agentAccess, title: "Rejected tool \(name)", detail: "Not available for template \(token.template.label)", token: token, outcome: "denied", tool: name)
                return toolResult("Tool \(name) is not available for this token template (\(token.template.label)).", isError: true)
            }
            let started = Date()
            let (text, isError) = await callTool(name: name, arguments: arguments, token: token, started: started)
            return toolResult(text, isError: isError)
        default:
            return failure(-32601, "Method not found: \(method)")
        }
    }

    static let securityReviewPrompt = """
    Call the OpenPassword tool security_report. Then explain, in plain language:
    1. My security score and band, and what the score means (use the formula it returns).
    2. What was found: each check with its count, and the items that matter most.
    3. A short, ordered to-do list: the fixes from "top_fixes" first, with how many points each adds.
    4. Anything that does not lower the score but is still worth doing (for example 2FA).
    Never ask me for a password or a secret value, and do not try to read one.
    """

    /// Watchtower findings scoped to the token's vaults. Metadata only: titles, checks, points.
    func securityReportPayload(for token: AgentToken) -> ([String: Any], Set<UUID>) {
        let allowed = allowedVaultIDs(for: token)
        // Per-item rules: an item that a Deny or Ask rule covers for metadata is left out.
        let inVaults = activeItems.filter { allowed.contains($0.vaultID) }
        let visible = inVaults.filter {
            let decision = evaluateRules(token: token, action: .metadata, vaultID: $0.vaultID, itemType: $0.type)
            return decision.blockRule == nil && decision.askRule == nil
        }
        let scoped = visible
        let full = PasswordHealth.analyze(items: scoped, breachMatches: state?.breachMatches ?? [:])
        // Reuse is compared only between items that no agent wrote: otherwise an agent could
        // store a guess and read "reused" back as an equality test against the user's passwords.
        // updatedBy also changes on metadata-only edits; that only widens the exclusion.
        func agentWrote(_ item: Item) -> Bool { item.createdBy.hasPrefix("agent:") || item.updatedBy.hasPrefix("agent:") }
        let agentWritten = scoped.filter(agentWrote)
        let humanReused = PasswordHealth.analyze(items: scoped.filter { !agentWrote($0) }, breachMatches: [:]).reused
        func reused(_ id: UUID) -> Bool { humanReused.contains(id) }
        let secretItems = scoped.filter { !$0.primarySecret.isEmpty }
        let facts: [UUID: SecurityScore.SecretFacts] = Dictionary(uniqueKeysWithValues: secretItems.map { item in
            (item.id, SecurityScore.SecretFacts(strength: PasswordAssessment.evaluate(item.primarySecret), reused: reused(item.id), breached: full.breached.contains(item.id), unsecured: full.unsecured.contains(item.id), old: full.old.contains(item.id)))
        })
        let score = SecurityScore.vaultScore(secrets: Array(facts.values))
        var flagged: [[String: Any]] = []
        var fixes: [(gain: Double, entry: [String: Any])] = []
        for item in scoped {
            var checks: [String] = []
            if full.breached.contains(item.id) { checks.append("breached") }
            if full.weak.contains(item.id) { checks.append("weak") }
            if reused(item.id) { checks.append("reused") }
            if full.unsecured.contains(item.id) { checks.append("unsecured_http") }
            if full.old.contains(item.id) { checks.append("older_than_one_year") }
            if full.missing2FA.contains(item.id) { checks.append("no_2fa_saved") }
            guard !checks.isEmpty else { continue }
            var entry: [String: Any] = ["id": item.id.uuidString, "title": item.title, "type": item.type.rawValue, "vault": vault(id: item.vaultID)?.name ?? "", "checks": checks]
            if !item.primarySecret.isEmpty {
                let points = facts[item.id].map(SecurityScore.points) ?? 0
                entry["points"] = Int(points.rounded())
                let gain = (100 - points) / Double(max(1, secretItems.count))
                if gain > 0 {
                    let action = full.breached.contains(item.id) || full.weak.contains(item.id) || reused(item.id)
                        ? "Change to a new generated password" : (full.unsecured.contains(item.id) ? "Switch the website address to https://" : "Change the password")
                    fixes.append((gain, ["id": item.id.uuidString, "title": item.title, "action": action, "score_gain": (gain * 10).rounded() / 10]))
                }
            }
            flagged.append(entry)
        }
        fixes.sort { $0.gain > $1.gain }
        let payload: [String: Any] = [
            "score": score,
            "band": SecurityScore.band(score),
            "scope": ["vaults": vaults.filter { allowed.contains($0.id) }.map(\.name), "items_checked": scoped.count, "secrets_scored": secretItems.count, "left_out_by_rules": inVaults.count - visible.count, "reuse_not_checked_written_by_agents": agentWritten.map(\.title), "note": "This score covers only the items in scope, so it can differ from the score in the app."],
            "formula": "Each stored secret earns 0-100 points: strong 100, good 80, fair 55, weak 20, empty 0. Breached = 0. Reused = half. Plain http = -20. Older than one year = -10. The score is the average. Missing 2FA is listed but does not lower the score.",
            "counts": ["breached": full.breached.count, "weak": full.weak.count, "reused": secretItems.filter { reused($0.id) }.count, "unsecured_http": full.unsecured.count, "older_than_one_year": full.old.count, "no_2fa_saved": full.missing2FA.count],
            "breach_check": state?.breachCheckedAt.map { ["last_run": ISO8601DateFormatter().string(from: $0)] as [String: Any] } ?? ["last_run": NSNull(), "note": "Breach check has not run. The user can run it in Watchtower (opt-in, k-anonymity)."],
            "top_fixes": Array(fixes.prefix(8).map(\.entry)),
            "flagged_items": flagged,
        ]
        return (payload, Set(scoped.map(\.vaultID)))
    }

    private func allowedToolNames(for template: TokenTemplate) -> [String] {
        var names = ["list_vaults", "search_items", "get_item", "get_api_key", "security_report"]
        if template.canUseSecrets { names += ["request_lease", "release_lease"] }
        if template.canWrite { names += ["generate_password", "create_login", "create_password", "create_api_key", "update_item", "rotate_secret", "trash_item"] }
        if template.canRevealSecrets { names += ["reveal_secret"] }
        return names
    }

    private func mcpToolDefinitions(for template: TokenTemplate) -> [[String: Any]] {
        let all: [[String: Any]] = [
            ["name": "list_vaults", "description": "List the vaults that this token can access, with item counts.", "inputSchema": ["type": "object", "properties": [String: Any](), "additionalProperties": false], "annotations": ["readOnlyHint": true]],
            ["name": "security_report", "description": "Security score and Watchtower findings for the vaults this token can access: score, band, the published formula, every flagged item with its checks and points, and the fixes that raise the score most. Never contains secret values.", "inputSchema": ["type": "object", "properties": [String: Any](), "additionalProperties": false], "annotations": ["readOnlyHint": true]],
            ["name": "search_items", "description": "Search items by title, username, URL, tag, or folder in allowed vaults. Never returns secrets.", "inputSchema": ["type": "object", "properties": ["query": ["type": "string"], "vault": ["type": "string"], "type": ["type": "string"], "limit": ["type": "integer", "minimum": 1, "maximum": 50]], "additionalProperties": false], "annotations": ["readOnlyHint": true]],
            ["name": "get_item", "description": "Get metadata for one item by id or exact title. Never returns secrets. Use request_lease to use a secret or reveal_secret when allowed.", "inputSchema": ["type": "object", "properties": ["id": ["type": "string"], "title": ["type": "string"], "vault": ["type": "string"]], "additionalProperties": false], "annotations": ["readOnlyHint": true]],
            ["name": "get_api_key", "description": "Get metadata for an API key item: key ID, endpoint, environment. Never returns the secret value.", "inputSchema": ["type": "object", "properties": ["id": ["type": "string"], "name": ["type": "string"], "vault": ["type": "string"]], "additionalProperties": false], "annotations": ["readOnlyHint": true]],
            ["name": "request_lease", "description": "Ask the user to approve a time-limited lease that injects one or more secrets into a local process environment. The agent never sees secret values. Requires a reason. Use `openpassword run --lease <id> --token <token> -- <command>` to run a command with the secrets.", "inputSchema": ["type": "object", "properties": ["items": ["type": "array", "items": ["type": "object", "properties": ["item": ["type": "string"], "fields": ["type": "array", "items": ["type": "string"]], "env": ["type": "string"]], "required": ["item"]]], "item": ["type": "string"], "fields": ["type": "array", "items": ["type": "string"]], "env": ["type": "string"], "mode": ["type": "string", "enum": ["env"]], "duration_minutes": ["type": "integer"], "allow_while_locked": ["type": "boolean"], "reason": ["type": "string"]], "required": ["reason"], "additionalProperties": false]],
            ["name": "release_lease", "description": "End an active lease early.", "inputSchema": ["type": "object", "properties": ["lease_id": ["type": "string"]], "required": ["lease_id"], "additionalProperties": false]],
            ["name": "reveal_secret", "description": "Return secret field values to the agent. Requires a reveal-enabled token, a reason, and Touch ID or master password confirmation. Warns the user that the value enters the agent's context.", "inputSchema": ["type": "object", "properties": ["item": ["type": "string"], "fields": ["type": "array", "items": ["type": "string"]], "vault": ["type": "string"], "reason": ["type": "string"]], "required": ["item", "reason"], "additionalProperties": false]],
            ["name": "generate_password", "description": "Generate a strong password, passphrase, PIN, or rules-based password. Does not store it.", "inputSchema": ["type": "object", "properties": ["mode": ["type": "string"], "length": ["type": "integer"], "numbers": ["type": "boolean"], "symbols": ["type": "boolean"], "words": ["type": "integer"]], "additionalProperties": false]],
            ["name": "create_login", "description": "Create a login item in an allowed vault. Requires user approval and a reason. By default OpenPassword generates the password and never shows it to the agent.", "inputSchema": ["type": "object", "properties": ["title": ["type": "string"], "username": ["type": "string"], "url": ["type": "string"], "urls": ["type": "array", "items": ["type": "string"]], "password": ["type": "string"], "notes": ["type": "string"], "vault": ["type": "string"], "generate_secret": ["type": "boolean"], "reason": ["type": "string"]], "required": ["title", "reason"], "additionalProperties": false]],
            ["name": "create_password", "description": "Create a password item in an allowed vault. Requires user approval and a reason. By default OpenPassword generates the password and never shows it to the agent.", "inputSchema": ["type": "object", "properties": ["title": ["type": "string"], "password": ["type": "string"], "notes": ["type": "string"], "vault": ["type": "string"], "generate_secret": ["type": "boolean"], "reason": ["type": "string"]], "required": ["title", "reason"], "additionalProperties": false]],
            ["name": "create_api_key", "description": "Create an API key item with endpoint and environment metadata. Requires user approval and a reason. By default OpenPassword generates the secret and never shows it to the agent.", "inputSchema": ["type": "object", "properties": ["title": ["type": "string"], "secret": ["type": "string"], "api_key": ["type": "string"], "key_id": ["type": "string"], "endpoint": ["type": "string"], "environment": ["type": "string"], "notes": ["type": "string"], "vault": ["type": "string"], "generate_secret": ["type": "boolean"], "reason": ["type": "string"]], "required": ["title", "reason"], "additionalProperties": false]],
            ["name": "update_item", "description": "Update non-secret metadata (title, username, URLs, notes, tags, endpoint, environment) of an item. Secret changes must use rotate_secret. Requires user approval and a reason.", "inputSchema": ["type": "object", "properties": ["id": ["type": "string"], "title": ["type": "string"], "username": ["type": "string"], "urls": ["type": "array", "items": ["type": "string"]], "notes": ["type": "string"], "tags": ["type": "array", "items": ["type": "string"]], "endpoint": ["type": "string"], "environment": ["type": "string"], "key_id": ["type": "string"], "reason": ["type": "string"]], "required": ["id", "reason"], "additionalProperties": false]],
            ["name": "rotate_secret", "description": "Replace an item's password or API key with a newly generated secret. The old value moves to history. The agent never sees the new value. Requires user approval and a reason.", "inputSchema": ["type": "object", "properties": ["id": ["type": "string"], "reason": ["type": "string"]], "required": ["id", "reason"], "additionalProperties": false]],
            ["name": "trash_item", "description": "Move an item to Trash. Requires user approval and a reason. Agents can never empty Trash.", "inputSchema": ["type": "object", "properties": ["id": ["type": "string"], "reason": ["type": "string"]], "required": ["id", "reason"], "additionalProperties": false]],
        ]
        let allowed = Set(allowedToolNames(for: template))
        return all.filter { allowed.contains($0["name"] as? String ?? "") }
    }

    // MARK: - Scope helpers

    func allowedVaultIDs(for token: AgentToken) -> Set<UUID> {
        if token.isAllVaults { return Set(vaults.map { $0.id }) }
        return Set(token.vaultIDs)
    }

    /// Item lookup for agent write tools. Items outside the token's vault scope, and items in
    /// Trash, give the same "not found" answer, so a token cannot probe other vaults.
    func scopedAgentItem(id: UUID, token: AgentToken) -> Item? {
        guard let found = item(id: id), !found.isDeleted, allowedVaultIDs(for: token).contains(found.vaultID) else { return nil }
        return found
    }

    /// Text an agent search may match. Notes and secret fields are never searchable, so search
    /// results cannot be used to guess their content. Metadata-only tokens match fewer fields.
    func agentSearchHaystack(_ item: Item, detailed: Bool) -> String {
        var parts = [item.title, item.type.title, item.type.rawValue, item.tags.joined(separator: " "), folderName(item.folderID) ?? ""]
        if detailed {
            parts += [item.username, item.urls.joined(separator: " "), item.apiKeyID]
        }
        return parts.joined(separator: " ").lowercased()
    }

    private func jsonString(_ object: Any) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    private func findAgentItem(arguments: [String: Any], token: AgentToken) -> (item: Item?, error: String?) {
        let allowed = allowedVaultIDs(for: token)
        let vaultQuery = ((arguments["vault"] as? String) ?? "").lowercased()
        var candidates = activeItems.filter { allowed.contains($0.vaultID) }
        if !vaultQuery.isEmpty {
            candidates = candidates.filter { item in
                let vault = self.vault(id: item.vaultID)
                return item.vaultID.uuidString.lowercased() == vaultQuery || (vault?.name.lowercased() ?? "") == vaultQuery || (vault?.name.lowercased().contains(vaultQuery) ?? false)
            }
        }
        if let idString = arguments["id"] as? String, !idString.isEmpty {
            if let id = UUID(uuidString: idString), let match = candidates.first(where: { $0.id == id }) { return (match, nil) }
            return (nil, "No item with id \(idString) is available to this token.")
        }
        let titleQuery = (arguments["title"] as? String) ?? (arguments["name"] as? String) ?? (arguments["item"] as? String) ?? ""
        let cleaned = titleQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty else { return (nil, "Provide an item id, title, or name.") }
        // Lease entries and other callers pass an item id in the "item" field too.
        if let id = UUID(uuidString: cleaned) {
            if let match = candidates.first(where: { $0.id == id }) { return (match, nil) }
            return (nil, "No item with id \(cleaned) is available to this token.")
        }
        let exact = candidates.filter { $0.title.lowercased() == cleaned || (!$0.apiKeyID.isEmpty && $0.apiKeyID.lowercased() == cleaned) }
        if exact.count == 1 { return (exact[0], nil) }
        if exact.count > 1 {
            let list = exact.map { "\($0.title) (\(vaultName($0.vaultID)))" }.joined(separator: ", ")
            return (nil, "More than one item matches. Add a vault or use an id: \(list)")
        }
        return (nil, "No item titled \"\(titleQuery)\" is available to this token.")
    }

    private func metadataPayload(_ item: Item, token: AgentToken, detailed: Bool) -> [String: Any] {
        var payload: [String: Any] = [
            "id": item.id.uuidString,
            "title": item.title,
            "type": item.type.rawValue,
            "type_title": item.type.title,
            "vault": vaultName(item.vaultID),
            "folder": folderName(item.folderID) ?? "",
            "tags": item.tags,
            "favorite": item.isFavorite,
            "pinned": item.isPinned,
            "has_totp": !item.totpSecret.isEmpty,
            "created_at": ISO8601DateFormatter().string(from: item.createdAt),
            "updated_at": ISO8601DateFormatter().string(from: item.updatedAt),
            "created_by": item.createdBy,
            "updated_by": item.updatedBy,
            "secrets_redacted": true,
            "has_password": [.login, .password, .wifi, .server, .database].contains(item.type) ? !item.password.isEmpty : false,
            "has_notes": !item.notes.isEmpty,
        ]
        if detailed {
            if !item.username.isEmpty { payload["username"] = item.username }
            if !item.urls.isEmpty { payload["urls"] = item.urls }
            switch item.type {
            case .apiKey:
                payload["key_id"] = item.apiKeyID
                payload["endpoint"] = item.apiBaseURL
                payload["environment"] = item.environment
                payload["has_api_key"] = !item.apiKeySecret.isEmpty
            case .sshKey:
                payload["public_key"] = item.sshPublicKey
                payload["has_private_key"] = !item.sshPrivateKey.isEmpty
            case .creditCard:
                payload["cardholder"] = item.cardholder
                payload["expiry"] = item.cardExpiry
                payload["has_card_number"] = !item.cardNumber.isEmpty
            default:
                break
            }
            for spec in item.type.extraFields {
                let value = item.extraValue(spec.key)
                if spec.secret { payload["has_" + Self.snakeCase(spec.key)] = !value.isEmpty }
                else if !value.isEmpty { payload[Self.snakeCase(spec.key)] = value }
            }
            if let files = item.attachments, !files.isEmpty {
                payload["attachments"] = files.map { ["name": $0.name, "size": $0.size, "type": $0.mime] as [String: Any] }
            }
            if let keys = item.passkeys, !keys.isEmpty { payload["passkeys"] = keys.map { $0.rpID } }
        }
        if !item.customFields.isEmpty {
            payload["custom_fields"] = item.customFields.map { field -> [String: Any] in
                ["label": field.label, "secret": field.isSecret, "has_value": !field.value.isEmpty]
            }
        }
        payload["secret_fields"] = defaultSecretFieldNames(for: item)
        return payload
    }

    private func defaultSecretFieldNames(for item: Item) -> [String] {
        switch item.type {
        case .login, .password:
            var names = ["password"]
            if !item.totpSecret.isEmpty { names.append("totp") }
            if !item.notes.isEmpty { names.append("notes") }
            return names
        case .apiKey:
            var names = ["api_key"]
            if !item.notes.isEmpty { names.append("notes") }
            return names
        case .sshKey:
            var names = ["private_key"]
            if !item.notes.isEmpty { names.append("notes") }
            return names
        case .creditCard:
            var names: [String] = []
            if !item.cardNumber.isEmpty { names.append("card_number") }
            if !item.cardCVV.isEmpty { names.append("cvv") }
            if !item.notes.isEmpty { names.append("notes") }
            return names
        case .identity:
            var names: [String] = []
            if !item.fullName.isEmpty { names.append("full_name") }
            if !item.email.isEmpty { names.append("email") }
            if !item.phone.isEmpty { names.append("phone") }
            if !item.address.isEmpty { names.append("address") }
            if !item.notes.isEmpty { names.append("notes") }
            return names
        case .secureNote, .document:
            return ["notes"]
        case .wifi, .server, .database:
            var names = ["password"]
            if !item.notes.isEmpty { names.append("notes") }
            return names
        case .bankAccount, .softwareLicense:
            var names = item.type.extraFields.filter { $0.secret && !item.extraValue($0.key).isEmpty }.map { Self.snakeCase($0.key) }
            if !item.notes.isEmpty { names.append("notes") }
            return names
        }
    }

    /// Space separators other than a plain space, and characters that render blank.
    static func isBlankLike(_ scalar: Unicode.Scalar) -> Bool {
        if scalar == " " { return false }
        if [0x2800, 0x3164, 0x115F, 0x1160, 0xFFA0].contains(scalar.value) { return true }
        return scalar.properties.generalCategory == .spaceSeparator || scalar.properties.isDefaultIgnorableCodePoint
    }

    static func hasControlCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains { [.control, .format, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory) }
    }

    /// Text from items or agents shown in the approval popup: one line, no control or
    /// bidi characters, at most 60 characters, so it cannot fake extra rows.
    static func promptSafe(_ text: String) -> String {
        let cleaned = text.unicodeScalars.map { scalar -> String in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: return " "
            default: return String(scalar)
            }
        }.joined()
        let single = cleaned.split(whereSeparator: { $0 == " " }).joined(separator: " ")
        return single.count > 60 ? String(single.prefix(59)) + "…" : single
    }

    /// Human label for a leased field, shown in the approval popup so the user sees exactly what leaves the vault.
    static func fieldLabel(item: Item, key: String) -> String {
        if key.hasPrefix("extra:") { return item.type.extraFields.first(where: { "extra:" + $0.key == key })?.label ?? key }
        if key.hasPrefix("custom:") { return String(key.dropFirst(7)) }
        switch key {
        case "password": return "Password"
        case "apiKeySecret": return "API key"
        case "sshPrivateKey": return "Private key"
        case "cardNumber": return "Card number"
        case "cardCVV": return "Security code"
        case "totpSecret": return "One-time code secret"
        case "notes": return "Notes"
        case "fullName": return "Full name"
        default: return key
        }
    }

    static func snakeCase(_ key: String) -> String {
        var out = ""
        for ch in key {
            if ch.isUppercase { out += "_" + ch.lowercased() } else { out.append(ch) }
        }
        return out
    }

    /// Matches an agent field name (`license_key`, `licenseKey`, `extra:licenseKey`) to an extra field key.
    static func extraKey(for item: Item, field: String) -> String? {
        var name = field.lowercased()
        if name.hasPrefix("extra:") { name = String(name.dropFirst(6)) }
        let flat = name.replacingOccurrences(of: "_", with: "")
        return item.type.extraFields.first(where: { $0.key.lowercased() == flat })?.key
    }

    private func secretFieldValueByName(_ item: Item, field: String) -> String? {
        let name = field.lowercased()
        if name.hasPrefix("custom:") {
            let label = String(field.dropFirst(7)).lowercased()
            return item.customFields.first(where: { $0.label.lowercased() == label && $0.isSecret })?.value
        }
        switch name {
        case "password": return [.login, .password, .wifi, .server, .database].contains(item.type) ? item.password : nil
        case "notes": return item.notes
        case "totp_secret": return item.totpSecret
        case "api_key", "apikeysecret": return item.type == .apiKey ? item.apiKeySecret : nil
        case "private_key", "sshprivatekey": return item.type == .sshKey ? item.sshPrivateKey : nil
        case "card_number": return item.type == .creditCard ? item.cardNumber : nil
        case "cvv": return item.type == .creditCard ? item.cardCVV : nil
        case "full_name": return item.fullName
        case "email": return item.email
        case "phone": return item.phone
        case "address": return item.address
        default:
            if let key = Self.extraKey(for: item, field: field), item.type.extraFieldIsSecret(key) { return item.extraValue(key) }
            return nil
        }
    }

    private func revealPayload(_ item: Item, requested: [String]) -> (payload: [String: Any], fields: [String]) {
        let fields = requested.isEmpty ? defaultSecretFieldNames(for: item) : requested
        var payload: [String: Any] = [
            "id": item.id.uuidString,
            "title": item.title,
            "type": item.type.rawValue,
            "vault": vaultName(item.vaultID),
            "reason_note": "Secret values revealed to the agent. Handle with care.",
        ]
        var included: [String] = []
        for rawField in fields {
            // One canonical name drives the gate, the lookup, the payload key, and the card label.
            let field = rawField.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if field == "totp" || field == "totp_code" {
                // "totp" gives only the current one-time code. The seed needs an explicit
                // "totp_secret" request, so it is named on the approval card.
                if !included.contains("totp_code"), !item.totpSecret.isEmpty, let code = TOTP.code(secret: item.totpSecret, digits: item.totpDigits, period: item.totpPeriod, algorithm: item.totpAlgorithm) {
                    payload["totp_code"] = code
                    included.append("totp_code")
                }
                continue
            }
            if included.contains(field) { continue }
            if let value = secretFieldValueByName(item, field: field), !value.isEmpty {
                payload[field] = value
                included.append(field)
            }
        }
        return (payload, included)
    }

    private func sanitizedEnvBase(_ title: String) -> String {
        let allowed = title.uppercased().map { character -> Character in
            if character.isLetter || character.isNumber { return character }
            return "_"
        }
        var text = String(allowed)
        while text.contains("__") { text = text.replacingOccurrences(of: "__", with: "_") }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        if text.isEmpty { text = "SECRET" }
        return String(text.prefix(40))
    }

    private func fieldEnvSuffix(_ field: String) -> String {
        switch field.lowercased() {
        case "password": return "PASSWORD"
        case "notes": return "NOTES"
        case "totp", "totp_secret": return "TOTP"
        case "api_key", "apikeysecret": return "API_KEY"
        case "private_key", "sshprivatekey": return "PRIVATE_KEY"
        case "card_number": return "CARD_NUMBER"
        case "cvv": return "CVV"
        case "full_name": return "FULL_NAME"
        case "email": return "EMAIL"
        case "phone": return "PHONE"
        case "address": return "ADDRESS"
        default: return sanitizedEnvBase(field)
        }
    }

    private func defaultEnvName(title: String, field: String) -> String {
        let base = sanitizedEnvBase(title)
        let suffix = fieldEnvSuffix(field)
        if base == suffix || base.hasSuffix("_" + suffix) { return base }
        if suffix == "API_KEY" && base.hasSuffix("_KEY") { return base }
        if suffix == "PRIVATE_KEY" && base.hasSuffix("_KEY") { return base }
        if suffix == "PASSWORD" && base.hasSuffix("_PASSWORD") { return base }
        return "\(base)_\(suffix)"
    }

    private func validEnvName(_ raw: String) -> String? {
        let trimmed = raw.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, trimmed.count <= 64 else { return nil }
        let valid = trimmed.allSatisfy { $0.isLetter && $0.isASCII || $0.isNumber && $0.isASCII || $0 == "_" }
        guard valid, let first = trimmed.first, first.isLetter else { return nil }
        return trimmed
    }

    private func resolveWriteVault(_ raw: String?, token: AgentToken) -> (vault: Vault?, error: String?) {
        let allowed = allowedVaultIDs(for: token)
        let allowedVaults = vaults.filter { allowed.contains($0.id) }
        if let raw, !raw.isEmpty {
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let match = allowedVaults.first(where: { $0.id.uuidString.lowercased() == cleaned || $0.name.lowercased() == cleaned }) {
                return (match, nil)
            }
            return (nil, "Vault \"\(raw)\" is not available to this token.")
        }
        if let inbox = allowedVaults.first(where: { $0.name == "Agent inbox" }) { return (inbox, nil) }
        if let first = allowedVaults.first { return (first, nil) }
        return (nil, "No vault is available for this token.")
    }

    private func requireReason(_ arguments: [String: Any], action: String) -> String? {
        let reason = (arguments["reason"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if reason.isEmpty { return "A reason is required for \(action)." }
        if reason.count > 500 { return "Reason is too long (max 500 characters)." }
        return nil
    }

    private func parseStringArray(_ raw: Any?) -> [String] {
        if let array = raw as? [String] { return array.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
        if let single = raw as? String, !single.isEmpty { return [single] }
        return []
    }

    private func fingerprint(_ value: String) -> String {
        guard !value.isEmpty else { return "empty" }
        let suffix = String(value.suffix(2))
        return "\(value.count) characters, ends with …\(suffix)"
    }

    // MARK: - Tool calls

    private func callTool(name: String, arguments: [String: Any], token: AgentToken, started: Date) async -> (String, Bool) {
        let elapsed = { Int(Date().timeIntervalSince(started) * 1000) }
        switch name {
        case "security_report":
            if let blocked = await ruleGate(token: token, action: .metadata, vaultID: nil, itemType: nil, itemTitle: "Security report", reason: "", tool: name) {
                return (blocked, true)
            }
            // Build first, so this call's own events do not count against its rule check.
            let (payload, includedVaults) = securityReportPayload(for: token)
            // One event per vault, so vault-scoped daily limits count this read.
            for vaultID in includedVaults.sorted(by: { $0.uuidString < $1.uuidString }) {
                recordAgentActivity(kind: .agentAccess, title: "Agent read the security report", detail: vault(id: vaultID)?.name ?? "", token: token, tool: name, vaultID: vaultID, durationMs: elapsed())
            }
            if includedVaults.isEmpty {
                recordAgentActivity(kind: .agentAccess, title: "Agent read the security report", detail: "No items in scope", token: token, tool: name, durationMs: elapsed())
            }
            return (jsonString(payload), false)

        case "list_vaults":
            if let blocked = await ruleGate(token: token, action: .metadata, vaultID: nil, itemType: nil, itemTitle: "All vaults", reason: "", tool: name) {
                return (blocked, true)
            }
            recordAgentActivity(kind: .agentAccess, title: "Agent listed vaults", token: token, tool: name, durationMs: elapsed())
            let allowed = allowedVaultIDs(for: token)
            let payload: [String: Any] = [
                "token": ["name": token.name, "template": token.template.rawValue, "can_reveal_secrets": token.template.canRevealSecrets, "can_write": token.template.canWrite, "expires_at": token.expiresAt.map { ISO8601DateFormatter().string(from: $0) } ?? NSNull()],
                "vaults": vaults.filter { allowed.contains($0.id) }.map { vault in
                    ["id": vault.id.uuidString, "name": vault.name, "items": items(inVault: vault.id).count] as [String: Any]
                },
            ]
            return (jsonString(payload), false)

        case "search_items":
            if let blocked = await ruleGate(token: token, action: .search, vaultID: nil, itemType: nil, itemTitle: "Search", reason: (arguments["query"] as? String) ?? "", tool: name) {
                return (blocked, true)
            }
            let allowed = allowedVaultIDs(for: token)
            let detailed = token.template.showsDetailedMetadata
            let query = (arguments["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let vaultQuery = (arguments["vault"] as? String ?? "").lowercased()
            let typeQuery = (arguments["type"] as? String ?? "").lowercased()
            let rawLimit = clampedInt(arguments["limit"], default: 20, range: 1...50)
            let limit = max(1, min(rawLimit, 50))
            var results = activeItems.filter { item in
                guard allowed.contains(item.vaultID) else { return false }
                if !query.isEmpty && !self.agentSearchHaystack(item, detailed: detailed).contains(query.lowercased()) { return false }
                if !vaultQuery.isEmpty {
                    let vault = vault(id: item.vaultID)
                    if item.vaultID.uuidString.lowercased() != vaultQuery && (vault?.name.lowercased().contains(vaultQuery) ?? false) == false { return false }
                }
                if !typeQuery.isEmpty {
                    if item.type.rawValue.lowercased() != typeQuery && item.type.title.lowercased() != typeQuery { return false }
                }
                return true
            }
            results.sort { $0.updatedAt > $1.updatedAt }
            let limited = Array(results.prefix(limit))
            let payload: [String: Any] = [
                "count": limited.count,
                "total_matches": results.count,
                "items": limited.map { item -> [String: Any] in
                    var row: [String: Any] = [
                        "id": item.id.uuidString,
                        "title": item.title,
                        "type": item.type.rawValue,
                        "type_title": item.type.title,
                        "vault": vaultName(item.vaultID),
                        "tags": item.tags,
                        "favorite": item.isFavorite,
                        "has_totp": !item.totpSecret.isEmpty,
                        "created_by": item.createdBy,
                        "updated_at": ISO8601DateFormatter().string(from: item.updatedAt),
                    ]
                    if detailed {
                        row["folder"] = folderName(item.folderID) ?? ""
                        row["username"] = item.username
                        row["urls"] = item.urls
                        if item.type == .apiKey {
                            row["key_id"] = item.apiKeyID
                            row["endpoint"] = item.apiBaseURL
                            row["environment"] = item.environment
                        }
                    }
                    return row
                },
            ]
            recordAgentActivity(kind: .agentAccess, title: "Agent searched items", detail: query.isEmpty ? "Recent items" : "Query: \(query)", token: token, reason: "", tool: name, durationMs: elapsed())
            return (jsonString(payload), false)

        case "get_item", "get_api_key":
            let found = findAgentItem(arguments: arguments, token: token)
            if let error = found.error { return (error, true) }
            guard let item = found.item else { return ("Item not found", true) }
            if name == "get_api_key" && item.type != .apiKey {
                return ("\(item.title) is a \(item.type.title), not an API key item.", true)
            }
            if let blocked = await ruleGate(token: token, action: .metadata, vaultID: item.vaultID, itemType: item.type, itemTitle: item.title, reason: "", tool: name) {
                return (blocked, true)
            }
            recordAgentActivity(kind: .agentAccess, title: "Agent viewed \(item.title) metadata", detail: vaultName(item.vaultID), token: token, tool: name, vaultID: item.vaultID, itemID: item.id, durationMs: elapsed())
            return (jsonString(metadataPayload(item, token: token, detailed: token.template.showsDetailedMetadata)), false)

        case "request_lease":
            return await toolRequestLease(arguments: arguments, token: token, started: started)
        case "release_lease":
            let leaseIDString = arguments["lease_id"] as? String ?? ""
            guard let leaseID = UUID(uuidString: leaseIDString), let index = state?.agentLeases.firstIndex(where: { $0.id == leaseID && $0.tokenID == token.id }) else {
                return ("Unknown lease for this token.", true)
            }
            if state?.agentLeases[index].revokedAt == nil {
                let lease = state!.agentLeases[index]
                state?.agentLeases[index].revokedAt = Date()
                retainedLeases.removeValue(forKey: lease.id.uuidString)
                recordAgentActivity(kind: .agentLeaseEnded, title: "Agent released lease", detail: lease.itemTitles.joined(separator: ", "), token: token, tool: name, vaultID: item(id: lease.itemIDs.first ?? UUID())?.vaultID, itemID: lease.itemIDs.first, relatedItemIDs: lease.itemIDs)
            }
            return ("Lease released.", false)

        case "reveal_secret":
            guard token.template.canRevealSecrets else { return ("This token cannot reveal secret values.", true) }
            if let reasonError = requireReason(arguments, action: "reveal_secret") { return (reasonError, true) }
            let reason = (arguments["reason"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let found = findAgentItem(arguments: arguments, token: token)
            if let error = found.error { return (error, true) }
            guard let item = found.item else { return ("Item not found", true) }
            if let blocked = blockingRule(token: token, action: .reveal, vaultID: item.vaultID, itemType: item.type, itemTitle: item.title, reason: reason, tool: name) {
                return (blocked, true)
            }
            let requested = parseStringArray(arguments["fields"])
            // Show the exact fields on the card before anything is revealed.
            let planned = revealPayload(item, requested: requested).fields
            guard !planned.isEmpty else { return ("\(item.title) has none of the requested secret fields.", true) }
            let outcome = await requestAgentApproval(ApprovalSpec(
                kind: "reveal",
                token: token,
                tool: name,
                itemTitle: item.title,
                vaultName: vaultName(item.vaultID),
                reason: reason,
                riskText: "Secret values will be shown to the agent and enter its context.",
                requiresBiometric: true,
                options: [],
                detail: "Fields: \(planned.joined(separator: ", "))"
            ))
            guard outcome.approved else {
                recordAgentActivity(kind: .agentDenied, title: "Denied reveal of \(item.title)", detail: vaultName(item.vaultID), token: token, outcome: "denied", reason: reason, tool: name, vaultID: item.vaultID, itemID: item.id)
                return ("The user denied this request in OpenPassword.", true)
            }
            let revealed = revealPayload(item, requested: requested)
            recordAgentActivity(kind: .agentAccess, title: "Agent revealed \(item.title)", detail: "Fields: \(revealed.fields.joined(separator: ", "))", token: token, reason: reason, tool: name, vaultID: item.vaultID, itemID: item.id, fields: revealed.fields, durationMs: elapsed())
            return (jsonString(revealed.payload), false)

        case "generate_password":
            if let blocked = await ruleGate(token: token, action: .metadata, vaultID: nil, itemType: nil, itemTitle: "Password generator", reason: "", tool: name) {
                return (blocked, true)
            }
            var options = arguments
            if options["mode"] == nil { options["mode"] = "random" }
            let result = OnePasswordGenerator.generate(options: options)
            recordAgentActivity(kind: .agentAccess, title: "Agent generated a password", token: token, tool: name, durationMs: elapsed())
            return (jsonString(result), false)

        case "create_login", "create_password", "create_api_key":
            return await toolCreateItem(name: name, arguments: arguments, token: token, started: started)
        case "update_item":
            return await toolUpdateItem(arguments: arguments, token: token, started: started)
        case "rotate_secret":
            return await toolRotateSecret(arguments: arguments, token: token, started: started)
        case "trash_item":
            return await toolTrashItem(arguments: arguments, token: token, started: started)
        default:
            return ("Unknown tool: \(name)", true)
        }
    }

    private func toolRequestLease(arguments: [String: Any], token: AgentToken, started: Date) async -> (String, Bool) {
        let elapsed = { Int(Date().timeIntervalSince(started) * 1000) }
        guard token.template.canUseSecrets else { return ("This token cannot request secret leases.", true) }
        if let reasonError = requireReason(arguments, action: "request_lease") { return (reasonError, true) }
        let reason = (arguments["reason"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let mode = (arguments["mode"] as? String ?? "env").lowercased()
        guard mode == "env" else {
            return ("Only mode \"env\" is available in this build. Use openpassword run with the returned lease.", true)
        }
        let rawEntries: [[String: Any]]
        if let array = arguments["items"] as? [[String: Any]], !array.isEmpty {
            guard array.count <= 20 else { return ("A lease can include at most 20 items.", true) }
            rawEntries = array
        } else if let single = arguments["item"] as? String, !single.isEmpty {
            var entry: [String: Any] = ["item": single]
            if let fields = arguments["fields"] { entry["fields"] = fields }
            if let env = arguments["env"] { entry["env"] = env }
            rawEntries = [entry]
        } else {
            return ("Provide items: [{item, fields?, env?}] or item.", true)
        }
        guard rawEntries.count <= 10 else { return ("A lease can include at most 10 items.", true) }
        var resolved: [(item: Item, fields: [String], env: String?, entryVaultName: String)] = []
        for entry in rawEntries {
            let ref = entry["item"] as? String ?? ""
            if ref.isEmpty { return ("Each lease item needs an item id or title.", true) }
            var lookup: [String: Any] = ["item": ref]
            if let explicitVault = entry["vault"] as? String { lookup["vault"] = explicitVault } else if let topVault = arguments["vault"] as? String { lookup["vault"] = topVault }
            let found = findAgentItem(arguments: lookup, token: token)
            if let error = found.error { return (error, true) }
            guard let item = found.item else { return ("Item not found", true) }
            var fields = parseStringArray(entry["fields"])
            if fields.isEmpty {
                switch item.type {
                case .login, .password: fields = ["password"]
                case .apiKey: fields = ["apiKeySecret"]
                case .sshKey: fields = ["sshPrivateKey"]
                case .creditCard: fields = ["cardNumber"]
                case .identity: fields = ["fullName"]
                case .secureNote, .document: fields = ["notes"]
                case .wifi, .server, .database: fields = ["password"]
                case .softwareLicense: fields = ["extra:licenseKey"]
                case .bankAccount: fields = ["extra:iban"]
                }
            }
            let envRaw = entry["env"] as? String
            if envRaw != nil && fields.count > 1 { return ("Set env only when leasing one field per item.", true) }
            let envName = envRaw.flatMap { validEnvName($0) }
            if envRaw != nil && envName == nil { return ("Env name must be uppercase letters, digits, and underscores.", true) }
            resolved.append((item, fields, envName, vaultName(item.vaultID)))
        }

        // Rules: block or ask per item scope.
        var askRule: AgentRule?
        for entry in resolved {
            let decision = evaluateRules(token: token, action: .use, vaultID: entry.item.vaultID, itemType: entry.item.type)
            if let rule = decision.blockRule {
                recordAgentActivity(kind: .agentRuleBlocked, title: "Blocked request_lease by rule \(rule.name)", detail: entry.item.title, token: token, outcome: "blocked", reason: reason, tool: "request_lease", vaultID: entry.item.vaultID, itemID: entry.item.id, ruleName: rule.name)
                return ("Blocked by rule \"\(rule.name)\".", true)
            }
            if askRule == nil { askRule = decision.askRule }
        }

        let requestedMinutes = clampedInt(arguments["duration_minutes"], default: 60, range: 1...1440)
        let cap = max(1, min(1440, token.maxLeaseMinutes))
        let duration = min(requestedMinutes, cap)
        let allowWhileLocked = (arguments["allow_while_locked"] as? Bool ?? false) && token.allowWhileLocked
        var options: [Int] = []
        for option in [60, 480, 1440] where option <= cap { options.append(option) }
        if options.isEmpty { options = [cap] }

        var envMap: [String: String] = [:]
        var envSources: [String] = []
        var leasedFieldKeys: [String] = []
        var titles: [String] = []
        var vaultNames: [String] = []
        for entry in resolved {
            titles.append(entry.item.title)
            if !vaultNames.contains(entry.entryVaultName) { vaultNames.append(entry.entryVaultName) }
            for field in entry.fields {
                let mapKey: String
                switch field.lowercased() {
                case "apikeysecret", "api_key": mapKey = "apiKeySecret"
                case "sshprivatekey", "private_key": mapKey = "sshPrivateKey"
                case "cardnumber", "card_number": mapKey = "cardNumber"
                case "cardcvv", "cvv": mapKey = "cardCVV"
                case "fullname", "full_name": mapKey = "fullName"
                case "totp_secret", "totp": mapKey = "totpSecret"
                default:
                    if let key = Self.extraKey(for: entry.item, field: field) { mapKey = "extra:" + key } else { mapKey = field }
                }
                guard let value = secretFieldValue(for: entry.item, key: mapKey), !value.isEmpty else { continue }
                let baseName = entry.env ?? defaultEnvName(title: entry.item.title, field: field)
                var envName = baseName
                var suffix = 2
                while envMap[envName] != nil {
                    envName = "\(baseName)_\(suffix)"
                    suffix += 1
                }
                envMap[envName] = value
                envSources.append("\(envName) ← \(Self.promptSafe(entry.item.title)): \(Self.promptSafe(Self.fieldLabel(item: entry.item, key: mapKey)))")
                leasedFieldKeys.append(mapKey)
            }
        }
        guard !envMap.isEmpty else { return ("None of the requested fields contain a secret value.", true) }

        var risk = "Secrets stay in OpenPassword. The agent gets a lease that injects them into a local process, not into the model's context."
        if allowWhileLocked { risk += " This lease keeps working after you lock the vault until it expires." }
        if let askRule { risk += " Rule \"\(askRule.name)\" requires your approval." }
        let outcome = await requestAgentApproval(ApprovalSpec(
            kind: "use",
            token: token,
            tool: "request_lease",
            itemTitle: titles.joined(separator: ", "),
            vaultName: vaultNames.joined(separator: ", "),
            reason: reason,
            riskText: risk,
            requiresBiometric: false,
            options: options,
            ruleName: askRule?.name ?? "",
            detail: "\(envSources.joined(separator: "\n")) · \(duration) min\(allowWhileLocked ? " · allowed while locked" : "")"
        ))
        guard outcome.approved else {
            recordAgentActivity(kind: .agentDenied, title: "Denied lease for \(titles.joined(separator: ", "))", token: token, outcome: "denied", reason: reason, tool: "request_lease", vaultID: resolved.first?.item.vaultID)
            return ("The user denied this request in OpenPassword.", true)
        }
        let finalDuration = outcome.durationMinutes ?? duration
        let leaseToken = PasswordGenerator.randomToken(prefix: "lease")
        var lease = AgentLease(
            tokenID: token.id,
            tokenName: token.name,
            itemIDs: resolved.map { $0.item.id },
            itemTitles: titles,
            mode: "env",
            secrets: envMap,
            tokenHash: VaultCrypto.sha256Hex(leaseToken),
            createdAt: Date(),
            expiresAt: Date().addingTimeInterval(Double(finalDuration) * 60),
            allowWhileLocked: allowWhileLocked
        )
        lease.id = UUID()
        guard var current = state else { return ("Vault is locked.", true) }
        // Drop expired leases from the stored list to keep the meta payload small.
        current.agentLeases.removeAll { $0.expiresAt < Date().addingTimeInterval(-3600) }
        current.agentLeases.append(lease)
        state = current
        recordAgentActivity(kind: .agentLease, title: "Agent lease approved", detail: "\(titles.joined(separator: ", ")) · env: \(envMap.keys.sorted().joined(separator: ", ")) · \(finalDuration) min", token: token, reason: reason, tool: "request_lease", vaultID: resolved.first?.item.vaultID, itemID: resolved.first?.item.id, relatedItemIDs: resolved.map(\.item.id), fields: Array(Set(leasedFieldKeys)).sorted(), durationMs: elapsed())
        persist()
        let result: [String: Any] = [
            "lease_id": lease.id.uuidString,
            "lease_token": leaseToken,
            "expires_at": ISO8601DateFormatter().string(from: lease.expiresAt),
            "duration_minutes": finalDuration,
            "env_names": envMap.keys.sorted(),
            "allow_while_locked": allowWhileLocked,
            "usage": "openpassword run --lease \(lease.id.uuidString) --token \(leaseToken) -- <command>",
            "note": "Secret values are not included in this response.",
        ]
        return (jsonString(result), false)
    }

    private func toolCreateItem(name: String, arguments: [String: Any], token: AgentToken, started: Date) async -> (String, Bool) {
        let elapsed = { Int(Date().timeIntervalSince(started) * 1000) }
        guard token.template.canWrite else { return ("This token cannot create items.", true) }
        if let reasonError = requireReason(arguments, action: name) { return (reasonError, true) }
        let reason = (arguments["reason"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (arguments["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return ("A title is required.", true) }
        guard title.count <= 200 else { return ("Title is too long (max 200 characters).", true) }
        guard !Self.hasControlCharacters(title) else { return ("Title must be one line without control characters.", true) }
        let type: ItemType = name == "create_login" ? .login : (name == "create_password" ? .password : .apiKey)
        let resolved = resolveWriteVault(arguments["vault"] as? String, token: token)
        if let error = resolved.error { return (error, true) }
        guard let vault = resolved.vault else { return ("No vault is available.", true) }
        if let blocked = blockingRule(token: token, action: .create, vaultID: vault.id, itemType: type, itemTitle: title, reason: reason, tool: name) {
            return (blocked, true)
        }
        let generateSecret = (arguments["generate_secret"] as? Bool) ?? true
        var secretValue = ""
        var submitted = false
        if !generateSecret {
            let raw = (arguments["password"] as? String) ?? (arguments["secret"] as? String) ?? (arguments["api_key"] as? String) ?? ""
            guard !raw.isEmpty else { return ("Provide a secret value or set generate_secret to true.", true) }
            secretValue = raw
            submitted = true
        } else {
            if type == .apiKey {
                secretValue = PasswordGenerator.randomToken(prefix: "key")
            } else {
                secretValue = OnePasswordGenerator.generate(options: ["mode": "random", "length": 20, "numbers": true, "symbols": true])["value"] as? String ?? ""
            }
        }
        var item = Item(vaultID: vault.id, folderID: nil, type: type, title: title)
        item.tags = ["agent-created"]
        item.createdBy = "agent:\(token.name)"
        item.updatedBy = "agent:\(token.name)"
        item.version = 1
        switch type {
        case .login:
            item.username = (arguments["username"] as? String) ?? ""
            item.urls = parseStringArray(arguments["urls"] ?? arguments["url"])
            item.password = secretValue
            item.notes = (arguments["notes"] as? String) ?? ""
        case .password:
            item.password = secretValue
            item.notes = (arguments["notes"] as? String) ?? ""
        case .apiKey:
            item.apiKeySecret = secretValue
            item.apiKeyID = (arguments["key_id"] as? String) ?? ""
            item.apiBaseURL = (arguments["endpoint"] as? String) ?? ""
            item.environment = (arguments["environment"] as? String) ?? ""
            item.notes = (arguments["notes"] as? String) ?? ""
        default:
            break
        }
        let detail = submitted ? "Secret submitted by the agent (\(fingerprint(secretValue)))." : "Secret generated by OpenPassword and never shown to the agent."
        let outcome = await requestAgentApproval(ApprovalSpec(
            kind: "create",
            token: token,
            tool: name,
            itemTitle: title,
            vaultName: vault.name,
            reason: reason,
            riskText: "A new \(type.title == "API key" ? type.title : type.title.lowercased()) item will be saved in \(vault.name). \(detail)",
            options: [],
            detail: "Type: \(type.title) · Vault: \(vault.name)"
        ))
        guard outcome.approved else {
            recordAgentActivity(kind: .agentDenied, title: "Denied creating \(title)", token: token, outcome: "denied", reason: reason, tool: name, vaultID: vault.id)
            return ("The user denied this request in OpenPassword.", true)
        }
        guard var current = state else { return ("Vault is locked.", true) }
        current.items.append(item)
        state = current
        recordAgentActivity(kind: .agentCreate, title: "Agent created \(title)", detail: "\(vault.name) · \(submitted ? "agent-submitted secret" : "generated secret")", token: token, reason: reason, tool: name, vaultID: vault.id, itemID: item.id, fields: submitted ? ["submitted"] : ["generated"], durationMs: elapsed())
        persist()
        let payload: [String: Any] = [
            "id": item.id.uuidString,
            "title": item.title,
            "type": item.type.rawValue,
            "vault": vault.name,
            "secret_generated": !submitted,
            "note": submitted ? "Secret was submitted by the agent and is now stored encrypted." : "OpenPassword generated the secret. It is not included in this response. Use request_lease to use it.",
            "env_name_hint": defaultEnvName(title: title, field: type == .apiKey ? "apiKeySecret" : "password"),
        ]
        return (jsonString(payload), false)
    }

    /// Old and new value of every changed metadata field, so the user sees exactly what an
    /// agent edit does (for example a changed login URL) before approving it. Values are never
    /// cut: update_item limits their size, so the whole change always fits.
    static func updateApprovalDetail(before: Item, after: Item, changes: [String]) -> String {
        func safe(_ value: String) -> String {
            let cleaned = value.unicodeScalars.map { scalar -> String in
                if Self.isBlankLike(scalar) { return " " }
                switch scalar.properties.generalCategory {
                case .control, .format, .lineSeparator, .paragraphSeparator, .spaceSeparator: return " "
                default: return String(scalar)
                }
            }.joined()
            var single = ""
            for scalar in cleaned.unicodeScalars where !(scalar == " " && (single.unicodeScalars.last == " " || single.isEmpty)) {
                single.unicodeScalars.append(scalar)
            }
            if single.unicodeScalars.last == " " { single.unicodeScalars.removeLast() }
            return single.isEmpty ? "(empty)" : single
        }
        func listDiff(_ label: String, _ old: [String], _ new: [String]) -> [String] {
            let removed = old.filter { !new.contains($0) }
            let added = new.filter { !old.contains($0) }
            var out = removed.map { "\(label) removed: \(safe($0))" } + added.map { "\(label) added: \(safe($0))" }
            if out.isEmpty { out.append("\(label): order changed") }
            return out
        }
        // Destinations first (websites, endpoint), then identity fields, notes and tags last.
        var top: [String] = [], middle: [String] = [], bottom: [String] = []
        for field in changes {
            switch field {
            case "urls": top += listDiff("Website", before.urls, after.urls).sorted { $0.contains(" added: ") && !$1.contains(" added: ") }
            case "endpoint": top += ["Endpoint after: \(safe(after.apiBaseURL))", "Endpoint before: \(safe(before.apiBaseURL))"]
            case "title": middle += ["Title before: \(safe(before.title))", "Title after: \(safe(after.title))"]
            case "username": middle += ["Username before: \(safe(before.username))", "Username after: \(safe(after.username))"]
            case "environment": middle += ["Environment before: \(safe(before.environment))", "Environment after: \(safe(after.environment))"]
            case "key_id": middle += ["Key ID before: \(safe(before.apiKeyID))", "Key ID after: \(safe(after.apiKeyID))"]
            case "tags": bottom += listDiff("Tag", before.tags, after.tags)
            case "notes":
                if !before.notes.isEmpty { bottom.append("Notes replaced: the current notes (\(before.notes.count) characters) are overwritten") }
                bottom.append("Notes after: \(safe(after.notes))")
            default: middle.append(field)
            }
        }
        let lines = top + middle + bottom
        return lines.joined(separator: "\n")
    }

    private func toolUpdateItem(arguments: [String: Any], token: AgentToken, started: Date) async -> (String, Bool) {
        let elapsed = { Int(Date().timeIntervalSince(started) * 1000) }
        guard token.template.canWrite else { return ("This token cannot update items.", true) }
        if let reasonError = requireReason(arguments, action: "update_item") { return (reasonError, true) }
        let reason = (arguments["reason"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let idString = arguments["id"] as? String, let id = UUID(uuidString: idString), var item = scopedAgentItem(id: id, token: token) else { return ("Item not found.", true) }
        for forbidden in ["password", "apiKeySecret", "api_key", "secret", "sshPrivateKey", "private_key", "cardNumber", "card_number", "cardCVV", "cvv", "totpSecret", "notes_secret"] {
            if arguments[forbidden] != nil && !(forbidden == "notes_secret") {
                return ("Use rotate_secret to change secret fields.", true)
            }
        }
        if let blocked = blockingRule(token: token, action: .update, vaultID: item.vaultID, itemType: item.type, itemTitle: item.title, reason: reason, tool: "update_item") {
            return (blocked, true)
        }
        var changes: [String] = []
        let originalTitle = item.title
        let before = item
        if let value = arguments["title"] as? String {
            let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return ("Title cannot be empty.", true) }
            guard clean.count <= 200 else { return ("Title is too long (max 200 characters).", true) }
            guard !Self.hasControlCharacters(clean) else { return ("Title must be one line without control characters.", true) }
            if clean != item.title { item.title = clean; changes.append("title") }
        }
        // Every value must fit the approval popup in full and stay on one line.
        // Every value must fit the approval popup in full, on one line, with no blank tricks.
        func oneLine(_ value: String, max: Int) -> Bool {
            value.unicodeScalars.count <= max && !Self.hasControlCharacters(value) && !value.unicodeScalars.contains(where: Self.isBlankLike)
        }
        for key in ["username", "endpoint", "environment", "key_id"] {
            if let value = arguments[key] as? String, !oneLine(value, max: 200) {
                return ("\(key) must be one line of at most 200 characters.", true)
            }
        }
        if let raw = arguments["urls"] ?? arguments["url"] {
            let urls = parseStringArray(raw)
            guard urls.count <= 8, urls.allSatisfy({ oneLine($0, max: 300) }) else {
                return ("urls: at most 8 one-line URLs of at most 300 characters.", true)
            }
        }
        if let rawTags = arguments["tags"] as? [String] {
            guard rawTags.count <= 20, rawTags.allSatisfy({ oneLine($0, max: 40) }) else {
                return ("tags: at most 20 one-line tags of at most 40 characters.", true)
            }
        }
        if let notes = arguments["notes"] as? String, notes.unicodeScalars.count > 1000 {
            return ("notes: at most 1000 characters.", true)
        }
        if let value = arguments["username"] as? String { if value != item.username { item.username = value; changes.append("username") } }
        if arguments["urls"] != nil || arguments["url"] != nil {
            let urls = parseStringArray(arguments["urls"] ?? arguments["url"])
            if urls != item.urls { item.urls = urls; changes.append("urls") }
        }
        if let value = arguments["notes"] as? String { if value != item.notes { item.notes = value; changes.append("notes") } }
        if let rawTags = arguments["tags"] as? [String] {
            let tags = rawTags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }
            if tags != item.tags { item.tags = tags; changes.append("tags") }
        }
        if let value = arguments["endpoint"] as? String { if value != item.apiBaseURL { item.apiBaseURL = value; changes.append("endpoint") } }
        if let value = arguments["environment"] as? String { if value != item.environment { item.environment = value; changes.append("environment") } }
        if let value = arguments["key_id"] as? String { if value != item.apiKeyID { item.apiKeyID = value; changes.append("key_id") } }
        guard !changes.isEmpty else { return ("No supported changes were provided.", true) }
        item.version += 1
        item.updatedAt = Date()
        item.updatedBy = "agent:\(token.name)"
        let outcome = await requestAgentApproval(ApprovalSpec(
            kind: "update",
            token: token,
            tool: "update_item",
            itemTitle: originalTitle,
            vaultName: vaultName(item.vaultID),
            reason: reason,
            riskText: "The item's metadata will be updated. Secret values are not changed.",
            options: [],
            detail: Self.updateApprovalDetail(before: before, after: item, changes: changes)
        ))
        guard outcome.approved else {
            recordAgentActivity(kind: .agentDenied, title: "Denied updating \(item.title)", token: token, outcome: "denied", reason: reason, tool: "update_item", vaultID: item.vaultID, itemID: item.id)
            return ("The user denied this request in OpenPassword.", true)
        }
        guard var current = state, let index = current.items.firstIndex(where: { $0.id == id }),
              allowedVaultIDs(for: token).contains(current.items[index].vaultID) else { return ("Item not found.", true) }
        // Never overwrite an edit that happened while the approval card was open.
        guard current.items[index].version == item.version - 1 else {
            return ("The item changed while the request waited for approval. Read it again and retry.", true)
        }
        current.items[index] = item
        state = current
        recordAgentActivity(kind: .agentUpdate, title: "Agent updated \(item.title)", detail: "Fields: \(changes.joined(separator: ", "))", token: token, reason: reason, tool: "update_item", vaultID: item.vaultID, itemID: item.id, fields: changes, durationMs: elapsed())
        persist()
        let payload: [String: Any] = ["id": item.id.uuidString, "title": item.title, "version": item.version, "updated_fields": changes]
        return (jsonString(payload), false)
    }

    private func toolRotateSecret(arguments: [String: Any], token: AgentToken, started: Date) async -> (String, Bool) {
        let elapsed = { Int(Date().timeIntervalSince(started) * 1000) }
        guard token.template.canWrite else { return ("This token cannot rotate secrets.", true) }
        if let reasonError = requireReason(arguments, action: "rotate_secret") { return (reasonError, true) }
        let reason = (arguments["reason"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let idString = arguments["id"] as? String, let id = UUID(uuidString: idString), var item = scopedAgentItem(id: id, token: token) else { return ("Item not found.", true) }
        guard item.type == .login || item.type == .password || item.type == .apiKey else {
            return ("rotate_secret supports logins, passwords, and API keys.", true)
        }
        if let blocked = blockingRule(token: token, action: .rotate, vaultID: item.vaultID, itemType: item.type, itemTitle: item.title, reason: reason, tool: "rotate_secret") {
            return (blocked, true)
        }
        let outcome = await requestAgentApproval(ApprovalSpec(
            kind: "rotate",
            token: token,
            tool: "rotate_secret",
            itemTitle: item.title,
            vaultName: vaultName(item.vaultID),
            reason: reason,
            riskText: "OpenPassword will generate a new secret. The old value moves to history. The agent never sees the new value.",
            options: [],
            detail: "Type: \(item.type.title)"
        ))
        guard outcome.approved else {
            recordAgentActivity(kind: .agentDenied, title: "Denied rotating \(item.title)", token: token, outcome: "denied", reason: reason, tool: "rotate_secret", vaultID: item.vaultID, itemID: item.id)
            return ("The user denied this request in OpenPassword.", true)
        }
        let now = Date()
        if item.type == .apiKey {
            if !item.apiKeySecret.isEmpty { item.passwordHistory.append(PasswordHistoryEntry(password: item.apiKeySecret, changedAt: now)) }
            item.apiKeySecret = PasswordGenerator.randomToken(prefix: "key")
        } else {
            if !item.password.isEmpty { item.passwordHistory.append(PasswordHistoryEntry(password: item.password, changedAt: now)) }
            item.password = OnePasswordGenerator.generate(options: ["mode": "random", "length": 20, "numbers": true, "symbols": true])["value"] as? String ?? ""
        }
        if item.passwordHistory.count > 20 { item.passwordHistory.removeFirst(item.passwordHistory.count - 20) }
        item.version += 1
        item.updatedAt = now
        item.updatedBy = "agent:\(token.name)"
        guard var current = state, let index = current.items.firstIndex(where: { $0.id == id }),
              allowedVaultIDs(for: token).contains(current.items[index].vaultID) else { return ("Item not found.", true) }
        // Never overwrite an edit that happened while the approval card was open.
        guard current.items[index].version == item.version - 1 else {
            return ("The item changed while the request waited for approval. Read it again and retry.", true)
        }
        current.items[index] = item
        state = current
        recordAgentActivity(kind: .agentRotate, title: "Agent rotated \(item.title)", detail: "Old secret moved to history", token: token, reason: reason, tool: "rotate_secret", vaultID: item.vaultID, itemID: item.id, durationMs: elapsed())
        persist()
        let payload: [String: Any] = ["id": item.id.uuidString, "title": item.title, "version": item.version, "rotated": true, "note": "The new secret is stored in OpenPassword and is not included in this response."]
        return (jsonString(payload), false)
    }

    private func toolTrashItem(arguments: [String: Any], token: AgentToken, started: Date) async -> (String, Bool) {
        let elapsed = { Int(Date().timeIntervalSince(started) * 1000) }
        guard token.template.canWrite else { return ("This token cannot trash items.", true) }
        if let reasonError = requireReason(arguments, action: "trash_item") { return (reasonError, true) }
        let reason = (arguments["reason"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let idString = arguments["id"] as? String, let id = UUID(uuidString: idString), var item = scopedAgentItem(id: id, token: token) else { return ("Item not found.", true) }
        if let blocked = blockingRule(token: token, action: .trash, vaultID: item.vaultID, itemType: item.type, itemTitle: item.title, reason: reason, tool: "trash_item") {
            return (blocked, true)
        }
        let outcome = await requestAgentApproval(ApprovalSpec(
            kind: "trash",
            token: token,
            tool: "trash_item",
            itemTitle: item.title,
            vaultName: vaultName(item.vaultID),
            reason: reason,
            riskText: "The item will be moved to Trash. You can restore it later. Agents cannot empty Trash.",
            options: [],
            detail: "Type: \(item.type.title)"
        ))
        guard outcome.approved else {
            recordAgentActivity(kind: .agentDenied, title: "Denied trashing \(item.title)", token: token, outcome: "denied", reason: reason, tool: "trash_item", vaultID: item.vaultID, itemID: item.id)
            return ("The user denied this request in OpenPassword.", true)
        }
        item.deletedAt = Date()
        item.updatedAt = Date()
        item.updatedBy = "agent:\(token.name)"
        item.version += 1
        guard var current = state, let index = current.items.firstIndex(where: { $0.id == id }),
              allowedVaultIDs(for: token).contains(current.items[index].vaultID) else { return ("Item not found.", true) }
        // Never overwrite an edit that happened while the approval card was open.
        guard current.items[index].version == item.version - 1 else {
            return ("The item changed while the request waited for approval. Read it again and retry.", true)
        }
        current.items[index] = item
        state = current
        recordAgentActivity(kind: .agentTrash, title: "Agent moved \(item.title) to Trash", token: token, reason: reason, tool: "trash_item", vaultID: item.vaultID, itemID: item.id, durationMs: elapsed())
        persist()
        return (jsonString(["id": item.id.uuidString, "title": item.title, "trashed": true]), false)
    }
}

/// Converts a JSON number to an Int inside `range` without trapping on huge, fractional, NaN,
/// or infinite values.
func clampedInt(_ value: Any?, default fallback: Int, range: ClosedRange<Int>) -> Int {
    let raw: Double
    if let int = value as? Int { raw = Double(int) }
    else if let double = value as? Double, double.isFinite { raw = double.rounded(.down) }
    else { return min(max(fallback, range.lowerBound), range.upperBound) }
    return Int(min(max(raw, Double(range.lowerBound)), Double(range.upperBound)))
}
