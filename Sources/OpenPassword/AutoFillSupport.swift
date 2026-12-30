import AuthenticationServices
import CryptoKit
import Foundation

/// macOS AutoFill (Safari and password fields in every app) through the bundled credential
/// provider extension `OpenPassword AutoFill.appex`.
///
/// - The extension talks to the app over the same signed and sealed `/browser/` channel as
///   the browser host, with its own pairing secret. The secret lives in a data protection
///   Keychain item in this team's access group: only code signed by this team, with that
///   access group in its signature, can read it.
/// - The app tells macOS which logins exist (domain, username, item id) so the system can
///   offer them above the keyboard. Passwords stay in the vault until the user picks one.
enum AutoFillPairing {
    static let accessGroup = "W767M6TSQ7.eu.eliasconrad.openpassword"
    static let keychainService = "eu.eliasconrad.openpassword.autofill"
    static let keychainAccount = "pairing"
    static let extensionName = "OpenPassword AutoFill.appex"

    /// Debug test runs (throwaway data folder) keep the secret in a file there instead.
    static var usesTestFile: Bool {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        return env["OPENPASSWORD_TEST_AUTOFILL"] == "1" && env["OPENPASSWORD_DATA_DIR"] != nil
        #else
        return false
        #endif
    }

    static func secretURL(dataDir: URL) -> URL { dataDir.appendingPathComponent("autofill-pairing.test-secret") }

    private static var keychainQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: keychainService,
         kSecAttrAccount as String: keychainAccount,
         kSecAttrAccessGroup as String: accessGroup,
         kSecUseDataProtectionKeychain as String: true]
    }

    static func readSecret(dataDir: URL) -> String? {
        let data: Data?
        if usesTestFile {
            data = try? Data(contentsOf: secretURL(dataDir: dataDir))
        } else {
            var query = keychainQuery
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            data = SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess ? result as? Data : nil
        }
        guard let data, let text = String(data: data, encoding: .utf8) else { return nil }
        let secret = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return secret.hasPrefix("opa_") ? secret : nil
    }

    static func createSecret(dataDir: URL) throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw CocoaError(.fileWriteUnknown) }
        let secret = "opa_" + WebAuthn.base64URL(Data(bytes))
        if usesTestFile {
            try BrowserPairing.writePrivate(Data(secret.utf8), to: secretURL(dataDir: dataDir))
        } else {
            SecItemDelete(keychainQuery as CFDictionary)
            var add = keychainQuery
            add[kSecValueData as String] = Data(secret.utf8)
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            add[kSecAttrLabel as String] = "OpenPassword AutoFill pairing"
            let status = SecItemAdd(add as CFDictionary, nil)
            guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        }
        return VaultCrypto.sha256Hex(secret)
    }

    static func forget(dataDir: URL) {
        if usesTestFile { try? FileManager.default.removeItem(at: secretURL(dataDir: dataDir)) } else { SecItemDelete(keychainQuery as CFDictionary) }
    }

    /// The extension ships only in signed Developer ID builds. Debug tests opt in.
    static var isBundled: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["OPENPASSWORD_TEST_AUTOFILL"] == "1" { return true }
        #endif
        guard let plugins = Bundle.main.builtInPlugInsURL else { return false }
        return FileManager.default.fileExists(atPath: plugins.appendingPathComponent(extensionName).path)
    }

    /// Whether macOS may suggest this saved URL by its domain. macOS matches suggestions by
    /// domain only, so URLs whose port or address carries meaning are left to the search.
    static func suggestableHost(_ raw: String) -> String? {
        guard let components = BrowserDomain.parseItemURL(raw), components.port == nil,
              let host = components.host?.lowercased(), host.contains("."), host != "localhost",
              !host.hasSuffix(".localhost"), !host.hasSuffix(".local"),
              host.rangeOfCharacter(from: CharacterSet(charactersIn: "0123456789.").inverted) != nil,
              !host.contains(":") else { return nil }
        return host
    }
}

extension VaultStore {
    var approvedAutoFillPairingHash: String? { state?.autofillPairingHash ?? lockedAutoFillPairingHash }

    var autoFillPaired: Bool {
        guard let approved = approvedAutoFillPairingHash, let secret = AutoFillPairing.readSecret(dataDir: dataDir) else { return false }
        return VaultCrypto.constantTimeEquals(approved, VaultCrypto.sha256Hex(secret))
    }

    /// After every unlock: pair the bundled extension (the app makes the secret itself, so no
    /// other program can start a pairing) and refresh the system's list of logins.
    func autoFillAfterUnlock() {
        guard isUnlocked, AutoFillPairing.isBundled else { return }
        if !autoFillPaired, state?.travelMode == nil {
            do {
                let hash = try AutoFillPairing.createSecret(dataDir: dataDir)
                state?.autofillPairingHash = hash
                lockedAutoFillPairingHash = hash
                addAudit(.settingsChanged, title: "Turned on AutoFill in apps", detail: "OpenPassword AutoFill extension paired", actor: "You")
                persist()
            } catch {
                addAudit(.settingsChanged, title: "AutoFill pairing failed", detail: error.localizedDescription, actor: "You", outcome: "failed")
            }
        }
        refreshAutoFillIdentities()
    }

    /// Replaces the identities macOS shows in its AutoFill suggestions: domain, username and
    /// item id for each login in a vault this Mac shows. No secret values.
    func refreshAutoFillIdentities() {
        guard AutoFillPairing.isBundled, !AutoFillPairing.usesTestFile else { return }
        let showSuggestions = state?.settings.autofillSuggestions ?? true
        var identities: [ASCredentialIdentity] = []
        if isUnlocked, showSuggestions {
            for item in activeItems where item.type == .login {
                let hosts = Set(item.urls.compactMap(AutoFillPairing.suggestableHost))
                for host in hosts.sorted() {
                    let service = ASCredentialServiceIdentifier(identifier: host, type: .domain)
                    if !item.username.isEmpty || !item.password.isEmpty {
                        identities.append(ASPasswordCredentialIdentity(serviceIdentifier: service, user: item.username.isEmpty ? item.title : item.username, recordIdentifier: item.id.uuidString))
                    }
                    if #available(macOS 15.0, *), !item.totpSecret.isEmpty {
                        identities.append(ASOneTimeCodeCredentialIdentity(serviceIdentifier: service, label: item.title, recordIdentifier: item.id.uuidString))
                    }
                }
            }
        }
        let list = identities
        ASCredentialIdentityStore.shared.getState { state in
            guard state.isEnabled else { return }
            if list.isEmpty {
                ASCredentialIdentityStore.shared.removeAllCredentialIdentities { _, _ in }
            } else {
                ASCredentialIdentityStore.shared.replaceCredentialIdentities(list) { _, _ in }
            }
        }
    }

    /// Item changes (and Travel Mode, which removes items) reach macOS two seconds later.
    func scheduleAutoFillRefresh() {
        guard AutoFillPairing.isBundled, isUnlocked else { return }
        autoFillRefreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refreshAutoFillIdentities() }
        autoFillRefreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    /// Panic lock: macOS forgets every OpenPassword login suggestion.
    func clearAutoFillIdentities() {
        guard AutoFillPairing.isBundled, !AutoFillPairing.usesTestFile else { return }
        ASCredentialIdentityStore.shared.removeAllCredentialIdentities { _, _ in }
    }
}

// MARK: - Routes for the AutoFill extension

extension VaultStore {
    static let autoFillActor = "macOS AutoFill"

    /// What macOS says the user is signing in to: website domains or URLs (from Safari, or an
    /// app's associated domains). macOS supplies these, not the page or the app.
    func autoFillServices(_ body: [String: Any]) -> [URL] {
        (body["services"] as? [[String: Any]] ?? []).compactMap { service in
            guard let id = service["id"] as? String, !id.isEmpty else { return nil }
            if service["type"] as? String == "url" {
                guard let url = URL(string: id), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http", url.host != nil else { return nil }
                return url
            }
            let host = id.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            guard !host.isEmpty, !host.contains("/"), !host.contains(" ") else { return nil }
            return URL(string: "https://\(host)")
        }
    }

    func autoFillMatch(_ item: Item, services: [URL]) -> BrowserDomain.MatchLevel? {
        services.map { BrowserDomain.bestMatch(page: $0, item: item) }.max()
    }

    func autoFillRoute(_ route: String, body: [String: Any]) -> [String: Any] {
        switch route {
        case "status":
            return ["ok": true, "unlocked": isUnlocked]
        case "unlock", "open":
            AppLifecycle.shared.showMainWindow()
            return ["ok": true, "unlocked": isUnlocked]
        default:
            break
        }
        guard isUnlocked, state != nil else { return ["ok": false, "code": "locked", "error": "OpenPassword is locked."] }
        touch()
        switch route {
        case "autofill/list": return autoFillList(body)
        case "autofill/fill": return autoFillFill(body, otpOnly: false)
        case "autofill/otp": return autoFillFill(body, otpOnly: true)
        default: return ["ok": false, "code": "unknown", "error": "Unknown route."]
        }
    }

    /// Logins for what macOS named, best match first. With a search text, all logins that
    /// match it. Metadata only.
    private func autoFillList(_ body: [String: Any]) -> [String: Any] {
        let services = autoFillServices(body)
        let query = (body["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let wantOTP = body["otp"] as? Bool ?? false
        let logins = activeItems.filter { $0.type == .login && (!wantOTP || !$0.totpSecret.isEmpty) }
        let rows: [(Item, BrowserDomain.MatchLevel?)] = logins.compactMap { item in
            let match = autoFillMatch(item, services: services).flatMap { $0 >= .subdomain ? $0 : nil }
            if query.isEmpty { return match == nil ? nil : (item, match) }
            let hit = item.title.lowercased().contains(query) || item.username.lowercased().contains(query)
                || item.urls.contains { $0.lowercased().contains(query) }
            return hit ? (item, match) : nil
        }
        let sorted = rows.sorted { lhs, rhs in
            if (lhs.1 ?? .none) != (rhs.1 ?? .none) { return (lhs.1 ?? .none) > (rhs.1 ?? .none) }
            return lhs.0.title.localizedCaseInsensitiveCompare(rhs.0.title) == .orderedAscending
        }
        let items: [[String: Any]] = sorted.prefix(50).map { item, match in
            var row: [String: Any] = [
                "id": item.id.uuidString, "title": item.title, "username": item.username,
                "host": item.urls.compactMap { BrowserDomain.parseItemURL($0)?.host }.first ?? "",
                "hasTOTP": !item.totpSecret.isEmpty, "vault": vaultName(item.vaultID),
            ]
            if let match { row["match"] = match.label }
            return row
        }
        return ["ok": true, "items": items, "services": services.compactMap(\.host)]
    }

    /// Releases a login (or only its one-time code) to the AutoFill extension.
    /// - Matched: the item is saved for a website macOS named.
    /// - Not matched: only when the user picked the item in the AutoFill list, and, when
    ///   macOS named a website, confirmed that the item is not saved for it.
    private func autoFillFill(_ body: [String: Any], otpOnly: Bool) -> [String: Any] {
        guard let raw = body["itemId"] as? String, let id = UUID(uuidString: raw), let item = item(id: id), !item.isDeleted, item.type == .login else {
            return ["ok": false, "code": "item", "error": "Item not found."]
        }
        let services = autoFillServices(body)
        let picked = body["picked"] as? Bool ?? false
        let confirmed = body["confirmedMismatch"] as? Bool ?? false
        let match = autoFillMatch(item, services: services).flatMap { $0 >= .subdomain ? $0 : nil }
        let target = services.compactMap(\.host).first ?? "an app"
        if match == nil {
            let allowed = picked && (services.isEmpty || confirmed)
            guard allowed else {
                addAudit(.browserFill, title: "Refused AutoFill on another site", detail: "\(item.title) · \(target)",
                         actor: Self.autoFillActor, actorKind: "autofill", outcome: "denied", tool: "autofill_fill", vaultID: item.vaultID, itemID: item.id)
                persist()
                return ["ok": false, "code": "domain", "error": "This login is not saved for \(target)."]
            }
        }
        if let paused = browserSecretRateGate(item: item, tool: "autofill_fill") { return paused }
        var result: [String: Any] = ["ok": true]
        var fields: [String] = []
        if otpOnly {
            guard !item.totpSecret.isEmpty, let code = TOTP.code(secret: item.totpSecret, digits: item.totpDigits, period: item.totpPeriod, algorithm: item.totpAlgorithm) else {
                return ["ok": false, "code": "totp", "error": "This login has no one-time code."]
            }
            result["code"] = code
            fields = ["totp"]
        } else {
            result["username"] = item.username
            result["password"] = item.password
            fields = ["username", "password"]
        }
        let how = match != nil ? "" : (services.isEmpty ? " (picked for an app)" : " (picked, not saved for this site)")
        addAudit(.browserFill, title: otpOnly ? "Filled one-time code with AutoFill" : "Filled password with AutoFill",
                 detail: "\(item.title) · \(target)\(how)", actor: Self.autoFillActor, actorKind: "autofill", outcome: "allowed",
                 tool: otpOnly ? "autofill_otp" : "autofill_fill", clientName: "macOS AutoFill", fields: fields, vaultID: item.vaultID, itemID: item.id)
        recordRecent(item.id)
        persist()
        notifyChange()
        return result
    }
}

// MARK: - Settings

extension VaultStore {
    func autoFillSettingsStatus() async -> [String: Any] {
        var result: [String: Any] = [
            "bundled": AutoFillPairing.isBundled,
            "paired": autoFillPaired,
            "suggestions": state?.settings.autofillSuggestions ?? true,
            "canRequest": ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0)),
        ]
        if AutoFillPairing.isBundled, !AutoFillPairing.usesTestFile {
            result["enabled"] = await ASCredentialIdentityStore.shared.state().isEnabled
        } else {
            result["enabled"] = false
        }
        return result
    }

    /// macOS 15 asks with its own prompt; earlier versions open System Settings.
    func autoFillTurnOn() async -> [String: Any] {
        guard AutoFillPairing.isBundled else { return ["ok": false, "error": "AutoFill is part of the signed OpenPassword app only."] }
        if #available(macOS 15.0, *) {
            let enabled = await ASSettingsHelper.requestToTurnOnCredentialProviderExtension()
            addAudit(.settingsChanged, title: enabled ? "Turned on OpenPassword in macOS AutoFill" : "macOS AutoFill was not turned on", actor: "You")
            if enabled { refreshAutoFillIdentities() }
            persist()
            return ["ok": true, "enabled": enabled, "autofill": await autoFillSettingsStatus()]
        }
        try? await ASSettingsHelper.openCredentialProviderAppSettings()
        return ["ok": true, "openedSettings": true, "autofill": await autoFillSettingsStatus()]
    }

    func setAutoFillSuggestions(_ on: Bool) {
        state?.settings.autofillSuggestionsSetting = on
        addAudit(.settingsChanged, title: on ? "Shows logins in macOS AutoFill" : "Hides logins from macOS AutoFill suggestions", actor: "You")
        persist()
        refreshAutoFillIdentities()
    }
}
