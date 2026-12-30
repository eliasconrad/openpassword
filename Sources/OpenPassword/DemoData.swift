import Foundation

enum DemoData {
    static func makeState(now: Date = Date()) -> AppState {
        func daysAgo(_ days: Double) -> Date {
            now.addingTimeInterval(-days * 24 * 60 * 60)
        }

        let owner = Member(name: "Alex Morgan", email: "alex@example.com", role: .owner, colorHex: "6BD586", createdAt: daysAgo(420), lastActiveAt: now)
        let maya = Member(name: "Maya Chen", email: "maya@openpassword.dev", role: .admin, colorHex: "F2CF76", createdAt: daysAgo(300), lastActiveAt: daysAgo(0.4))
        let jonas = Member(name: "Jonas Weber", email: "jonas@openpassword.dev", role: .member, colorHex: "A2BCFF", createdAt: daysAgo(180), lastActiveAt: daysAgo(1.2))
        let sofia = Member(name: "Sofia Rossi", email: "sofia@openpassword.dev", role: .viewer, colorHex: "C4A7FF", createdAt: daysAgo(40), lastActiveAt: daysAgo(3))

        let personal = Vault(name: "Personal", symbol: "person.fill", tintHex: "6BD586", createdAt: daysAgo(420))
        let inbox = Vault(name: "Agent inbox", symbol: "tray.fill", tintHex: "A2BCFF", createdAt: daysAgo(60))
        let team = Vault(
            name: "OpenCode Team",
            symbol: "person.2.fill",
            tintHex: "F2CF76",
            shares: [
                VaultShare(memberID: maya.id, role: .manager),
                VaultShare(memberID: jonas.id, role: .editor),
                VaultShare(memberID: sofia.id, role: .viewer),
            ],
            createdAt: daysAgo(300)
        )
        let infra = Vault(
            name: "Infrastructure",
            symbol: "server.rack",
            tintHex: "A2BCFF",
            shares: [
                VaultShare(memberID: maya.id, role: .manager),
                VaultShare(memberID: jonas.id, role: .viewer),
            ],
            createdAt: daysAgo(200)
        )

        let work = Folder(name: "Work", vaultID: personal.id)
        let finance = Folder(name: "Finance", vaultID: personal.id)
        let engineering = Folder(name: "Engineering", vaultID: team.id)
        let operations = Folder(name: "Operations", vaultID: team.id)
        let production = Folder(name: "Production", vaultID: infra.id)

        var items: [Item] = []

        // Personal vault
        items.append(Item(
            vaultID: personal.id,
            folderID: work.id,
            type: .login,
            title: "GitHub",
            username: "alex-dev",
            password: "vK8#mP2@xL9!qR5$wN7z",
            urls: ["https://github.com"],
            totpSecret: "JBSWY3DPEHPK3PXP",
            tags: ["dev", "work"],
            isFavorite: true,
            createdAt: daysAgo(400),
            updatedAt: daysAgo(3)
        ))
        items.append(Item(
            vaultID: personal.id,
            folderID: work.id,
            type: .login,
            title: "Google",
            username: "alex@example.com",
            password: "gT7!pM4#xQ9@vL2$bN6&",
            urls: ["https://accounts.google.com"],
            totpSecret: "KRSXG5CTMVRXEZLUKN2XAZLSKNSWG4TFOQ",
            tags: ["personal", "email"],
            isFavorite: true,
            createdAt: daysAgo(410),
            updatedAt: daysAgo(5)
        ))
        items.append(Item(
            vaultID: personal.id,
            folderID: work.id,
            type: .login,
            title: "Apple ID",
            username: "alex@example.com",
            password: "Aq9$wE3!rT7@yU2#iO5%",
            urls: ["https://appleid.apple.com"],
            totpSecret: "MZXW6YTBOI7GK3DBNR2GK4TTFQQGC3TE",
            tags: ["personal", "apple"],
            createdAt: daysAgo(380),
            updatedAt: daysAgo(40)
        ))
        items.append(Item(
            vaultID: personal.id,
            folderID: work.id,
            type: .login,
            title: "X / Twitter",
            username: "@alexbuilds",
            password: "Orbit-Pine-92!Cedar",
            urls: ["https://x.com"],
            tags: ["social"],
            createdAt: daysAgo(350),
            updatedAt: daysAgo(60)
        ))
        items.append(Item(
            vaultID: personal.id,
            folderID: work.id,
            type: .login,
            title: "Hetzner Console",
            username: "alex@example.com",
            password: "password123",
            urls: ["https://console.hetzner.cloud"],
            notes: "Demo item with a weak password for Watchtower.",
            tags: ["dev", "hosting"],
            createdAt: daysAgo(220),
            updatedAt: daysAgo(15)
        ))
        items.append(Item(
            vaultID: personal.id,
            folderID: finance.id,
            type: .creditCard,
            title: "Visa Platinum",
            notes: "Demo card number. Not a real card.",
            cardholder: "ALEX MORGAN",
            cardNumber: "4242 4242 4242 4242",
            cardExpiry: "09/29",
            cardCVV: "123",
            tags: ["finance"],
            createdAt: daysAgo(330),
            updatedAt: daysAgo(90)
        ))
        items.append(Item(
            vaultID: personal.id,
            type: .identity,
            title: "Passport",
            fullName: "Alex Morgan",
            email: "alex@example.com",
            phone: "+49 151 00000000",
            address: "Musterstrasse 1, 10115 Berlin, Germany",
            tags: ["personal", "travel"],
            createdAt: daysAgo(300),
            updatedAt: daysAgo(200)
        ))
        items.append(Item(
            vaultID: personal.id,
            folderID: finance.id,
            type: .secureNote,
            title: "Recovery Kit",
            notes: "Demo recovery information.\n\nRecovery email: alex@example.com\nBackup phrase: ember-falcon-42-maple-91\nKeep a printed copy in a safe place.",
            customFields: [
                CustomField(label: "Recovery email", value: "alex@example.com", isSecret: false),
                CustomField(label: "Backup phrase", value: "ember-falcon-42-maple-91", isSecret: true),
            ],
            tags: ["backup", "important"],
            isFavorite: true,
            createdAt: daysAgo(250),
            updatedAt: daysAgo(120)
        ))

        // OpenCode Team vault
        items.append(Item(
            vaultID: team.id,
            folderID: engineering.id,
            type: .apiKey,
            title: "OpenAI API Key",
            notes: "Demo key for local agent testing.",
            apiKeyID: "proj_demo_7f3a2c91",
            apiKeySecret: "sk-proj-demo-9f2Kx7QpLm4Rt8Vw3Yz6Bc1Nd5Hj0GsA",
            apiBaseURL: "https://api.openai.com/v1",
            environment: "Production",
            tags: ["ai", "api"],
            isFavorite: true,
            createdAt: daysAgo(120),
            updatedAt: daysAgo(2)
        ))
        items.append(Item(
            vaultID: team.id,
            folderID: engineering.id,
            type: .apiKey,
            title: "Stripe API Key",
            notes: "Demo test key. It cannot charge a card.",
            apiKeyID: "acct_demo_41c8",
            apiKeySecret: "sk_test_demo_51Qm8Zx3Np7Rv2Lk9Td4Wc6Yb",
            apiBaseURL: "https://api.stripe.com/v1",
            environment: "Test",
            tags: ["payments", "api"],
            createdAt: daysAgo(110),
            updatedAt: daysAgo(12)
        ))
        items.append(Item(
            vaultID: team.id,
            folderID: operations.id,
            type: .apiKey,
            title: "Cloudflare API Token",
            apiKeyID: "cf_demo_token",
            apiKeySecret: "cf_demo_8Xr2Lm6Qp9Vw4Tz7Kc1Nd3Hb5Yj",
            apiBaseURL: "https://api.cloudflare.com/client/v4",
            environment: "Production",
            tags: ["infra", "api"],
            createdAt: daysAgo(90),
            updatedAt: daysAgo(7)
        ))
        items.append(Item(
            vaultID: team.id,
            folderID: operations.id,
            type: .login,
            title: "Notion",
            username: "alex@example.org",
            password: "Orbit-Pine-92!Cedar",
            urls: ["https://www.notion.so"],
            tags: ["docs"],
            createdAt: daysAgo(200),
            updatedAt: daysAgo(30)
        ))
        items.append(Item(
            vaultID: team.id,
            folderID: operations.id,
            type: .password,
            title: "Office WiFi",
            password: "Juniper-Falcon-47!Maple",
            notes: "SSID: OpenPassword-Office · Demo password.",
            tags: ["office"],
            createdAt: daysAgo(500),
            updatedAt: daysAgo(500)
        ))
        items.append(Item(
            vaultID: team.id,
            folderID: engineering.id,
            type: .secureNote,
            title: "Deploy Notes",
            notes: "Demo runbook.\n\n1. Run the test suite.\n2. Tag the release.\n3. Ask an agent for the production API keys with the OpenPassword MCP server.\n4. Deploy and check the health endpoint.",
            tags: ["runbook", "dev"],
            createdAt: daysAgo(60),
            updatedAt: daysAgo(20)
        ))

        // Infrastructure vault
        items.append(Item(
            vaultID: infra.id,
            folderID: production.id,
            type: .login,
            title: "Prod Postgres",
            username: "vault_app",
            password: "pG8!xN3@kM6%vT2&zR9$",
            urls: ["https://console.aws.amazon.com/rds"],
            notes: "Read-only role for the dashboard.",
            totpSecret: "MFRGGZDFMZTWQ2LKNNWG23TPOBYXE43U",
            tags: ["database", "prod"],
            isFavorite: true,
            createdAt: daysAgo(180),
            updatedAt: daysAgo(6)
        ))
        items.append(Item(
            vaultID: infra.id,
            folderID: production.id,
            type: .sshKey,
            title: "SSH Bastion",
            username: "ubuntu",
            notes: "Demo key material only. It does not open any server.",
            sshPublicKey: "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDemoPublicKeyOpenPasswordExample000000000000 bastion@openpassword",
            sshPrivateKey: "-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW\nQyNTUxOQAAACDDemoKeyMaterialForOpenPasswordOnlyDoNotUse000000000000000\n-----END OPENSSH PRIVATE KEY-----",
            tags: ["ssh", "prod"],
            createdAt: daysAgo(170),
            updatedAt: daysAgo(10)
        ))
        items.append(Item(
            vaultID: infra.id,
            folderID: production.id,
            type: .login,
            title: "AWS Console",
            username: "openpassword-admin",
            password: "Wm5#qT8!yU2@iO7$pL3%",
            urls: ["https://console.aws.amazon.com"],
            totpSecret: "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ",
            tags: ["cloud", "prod"],
            createdAt: daysAgo(900),
            updatedAt: daysAgo(800)
        ))
        items.append(Item(
            vaultID: infra.id,
            folderID: production.id,
            type: .apiKey,
            title: "Datadog API Key",
            apiKeyID: "dd_demo_app_key",
            apiKeySecret: "dd_demo_3Kp7Xr9Lm2Qw5Vz8Tc1Nb4Hj",
            apiBaseURL: "https://api.datadoghq.eu",
            environment: "Production",
            tags: ["monitoring", "api"],
            createdAt: daysAgo(150),
            updatedAt: daysAgo(25)
        ))

        let claudeSecret = "op_demo_claude_7f3a9c2e2b6d4a81"
        let deploySecret = "op_demo_ci_5b1e8f4a9c7d2e63"
        let docsSecret = "op_demo_docs_2c9d7e4f1a6b3c58"
        let claudeToken = AgentToken(
            name: "Claude Code",
            prefix: "op_demo_claude_7",
            secretHash: VaultCrypto.sha256Hex(claudeSecret),
            template: .createRotate,
            vaultIDs: [],
            createdAt: daysAgo(30),
            expiresAt: now.addingTimeInterval(7 * 24 * 60 * 60),
            lastUsedAt: daysAgo(0.08),
            enabled: true,
            allowWhileLocked: true,
            maxLeaseMinutes: 480
        )
        let deployToken = AgentToken(
            name: "CI deploy bot",
            prefix: "op_demo_ci_5b1e8",
            secretHash: VaultCrypto.sha256Hex(deploySecret),
            template: .useOnly,
            vaultIDs: [infra.id],
            createdAt: daysAgo(12),
            expiresAt: now.addingTimeInterval(30 * 24 * 60 * 60),
            lastUsedAt: daysAgo(1),
            enabled: true,
            allowWhileLocked: true,
            maxLeaseMinutes: 480
        )
        let docsToken = AgentToken(
            name: "Docs assistant",
            prefix: "op_demo_docs_2c9d",
            secretHash: VaultCrypto.sha256Hex(docsSecret),
            template: .metadata,
            vaultIDs: [team.id],
            createdAt: daysAgo(8),
            lastUsedAt: nil,
            enabled: true
        )

        let rules: [AgentRule] = [
            AgentRule(
                name: "Agents never reveal secrets during the night",
                effect: .deny,
                actions: [.reveal],
                windowStart: 22 * 60,
                windowEnd: 7 * 60,
                createdAt: daysAgo(6),
                updatedAt: daysAgo(6)
            ),
            AgentRule(
                name: "Daily agent budget",
                effect: .deny,
                dailyLimit: 60,
                createdAt: daysAgo(5),
                updatedAt: daysAgo(5)
            ),
            AgentRule(
                name: "Docs assistant reads only",
                effect: .deny,
                subjectTokenIDs: [docsToken.id],
                actions: [.use, .create, .update, .rotate, .trash, .reveal],
                createdAt: daysAgo(4),
                updatedAt: daysAgo(4)
            )
        ]

        let events: [AuditEvent] = [
            AuditEvent(date: daysAgo(0.08), kind: .agentAccess, title: "Agent read Stripe API Key", detail: "Token: Claude Code · OpenCode Team", actor: "Agent · Claude Code", vaultID: team.id, actorKind: "agent"),
            AuditEvent(date: daysAgo(0.32), kind: .secretCopied, title: "Copied API key", detail: "OpenAI API Key", actor: owner.name, vaultID: team.id),
            AuditEvent(date: daysAgo(1.1), kind: .itemUpdated, title: "Updated GitHub", detail: "Personal · password rotated", actor: owner.name, vaultID: personal.id),
            AuditEvent(date: daysAgo(2.2), kind: .shareChanged, title: "Shared Infrastructure", detail: "Jonas Weber · View only", actor: maya.name, vaultID: infra.id),
            AuditEvent(date: daysAgo(3.1), kind: .itemCreated, title: "Added Cloudflare API Token", detail: "OpenCode Team", actor: owner.name, vaultID: team.id),
            AuditEvent(date: daysAgo(4.0), kind: .secretCopied, title: "Copied password", detail: "Prod Postgres", actor: owner.name, vaultID: infra.id),
            AuditEvent(date: daysAgo(5.3), kind: .memberAdded, title: "Added Sofia Rossi", detail: "Role: Viewer", actor: owner.name),
            AuditEvent(date: daysAgo(6.0), kind: .unlock, title: "Unlocked vault", detail: "Master password", actor: owner.name),
            AuditEvent(date: daysAgo(6.2), kind: .agentAccess, title: "Agent read Prod Postgres", detail: "Token: CI deploy bot · Infrastructure", actor: "Agent · CI deploy bot", vaultID: infra.id, actorKind: "agent"),
        ]

        var state = AppState(
            currentUserID: owner.id,
            members: [owner, maya, jonas, sofia],
            vaults: [personal, team, infra, inbox],
            folders: [work, finance, engineering, operations, production],
            items: items,
            agentTokens: demoTokensForBuild([claudeToken, deployToken, docsToken]),
            agentRules: rules,
            auditEvents: events,
            settings: AppSettings()
        )
        if let apple = items.first(where: { $0.title == "Apple ID" }) {
            state.breachMatches[apple.id.uuidString] = 4
            state.breachCheckedAt = daysAgo(2)
        }
        state.auditEvents = sealAuditChain(events)
        return state
    }

    /// Demo tokens have published secrets. Only debug builds keep them usable (for scripted
    /// MCP tests). Release builds keep the rows as examples, but disabled and with a hash of
    /// random bytes, so no known token value opens the local agent server.
    static func demoTokensForBuild(_ tokens: [AgentToken]) -> [AgentToken] {
        #if DEBUG
        return tokens
        #else
        return tokens.map { token in
            var copy = token
            copy.secretHash = VaultCrypto.sha256Hex(VaultCrypto.randomBytes(32).base64EncodedString())
            copy.prefix = "op_example"
            copy.enabled = false
            copy.allowWhileLocked = false
            return copy
        }
        #endif
    }

    /// First run without demo data: one owner, one empty vault, no sample tokens.
    static func emptyState(now: Date = Date()) -> AppState {
        let owner = Member(name: "You", email: "you@localhost", role: .owner, colorHex: "6BD586", createdAt: now, lastActiveAt: now)
        let personal = Vault(name: "Personal", symbol: "person.fill", tintHex: "6BD586", createdAt: now)
        return AppState(
            currentUserID: owner.id,
            members: [owner],
            vaults: [personal],
            folders: [],
            items: [],
            agentTokens: [],
            auditEvents: []
        )
    }

    static func sealAuditChain(_ events: [AuditEvent]) -> [AuditEvent] {
        var result = events.sorted { $0.date < $1.date }
        var previous = ""
        for index in result.indices {
            result[index].prevHash = previous
            let hash = result[index].computeHash(previous: previous)
            result[index].hash = hash
            previous = hash
        }
        return result.reversed()
    }
}
