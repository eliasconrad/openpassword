import AuthenticationServices
import Foundation
import AppKit
import CryptoKit
import UniformTypeIdentifiers

@MainActor
extension VaultStore {
    // MARK: - Snapshot (secrets are redacted; values are fetched per field on demand)

    private func encodeDict<T: Encodable>(_ value: T) -> [String: Any]? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        guard let data = try? encoder.encode(value), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object
    }

    func webSnapshot() -> [String: Any] {
        var snapshot: [String: Any] = [:]
        snapshot["phase"] = isUnlocked ? "unlocked" : (vaultExists ? "locked" : "setup")
        snapshot["vaultExists"] = vaultExists
        snapshot["vaultPath"] = vaultFileURL.path
        snapshot["version"] = "0.2.0"
        snapshot["vaultID"] = vaultID
        snapshot["needsSecretKey"] = !isUnlocked && vaultExists && needsSecretKey
        snapshot["secretKeyStored"] = !vaultID.isEmpty && KeychainStore.hasData(account: KeychainStore.secretKeyAccount(vaultID))
        snapshot["biometricAvailable"] = !isUnlocked ? biometricUnlockAvailable : (settings.biometricUnlockEnabled && KeychainStore.canUseSystemAuth)
        // Quick unlock works with Touch ID, or with the Mac login password on Macs without it.
        snapshot["biometricHardware"] = KeychainStore.canUseSystemAuth
        snapshot["touchIDHardware"] = KeychainStore.canUseBiometrics
        snapshot["recoveryEnabled"] = hasRecoveryCode
        if let folder = syncFolderURL {
            var sync: [String: Any] = ["folder": folder.path, "status": syncStatus]
            if let syncError { sync["error"] = syncError }
            if let lastSyncedAt { sync["lastSyncedAt"] = lastSyncedAt.timeIntervalSince1970 * 1000 }
            snapshot["sync"] = sync
        }
        if let suggested = VaultStore.suggestedSyncFolder { snapshot["syncSuggested"] = suggested.path }
        snapshot["usageEventsEnabled"] = usageEvents.enabled
        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
            let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
            snapshot["appVersion"] = build.map { "\(version) (\($0))" } ?? version
        }
        snapshot["updatesConfigured"] = AppUpdater.shared.isConfigured
        snapshot["autoUpdates"] = AppUpdater.shared.automaticallyChecks
        if let version = AppUpdater.shared.availableVersion {
            snapshot["update"] = ["version": version, "ready": AppUpdater.shared.readyToInstall]
        }

        if let attributes = try? FileManager.default.attributesOfItem(atPath: vaultFileURL.path),
           let size = attributes[.size] as? NSNumber {
            snapshot["vaultSize"] = size.intValue
        }
        if let saved = lastSavedAt {
            snapshot["lastSavedAt"] = saved.timeIntervalSince1970 * 1000
        }
        snapshot["retainedLeaseCount"] = retainedLeases.count
        snapshot["retainedLeases"] = retainedLeases.values.map { lease -> [String: Any] in
            ["tokenName": lease.tokenName, "itemTitles": lease.itemTitles, "expiresAt": lease.expiresAt.timeIntervalSince1970 * 1000]
        }

        if let state {
            if var obj = sanitizedStateDict(state) {
                // Never send token hashes to the page.
                if var rawTokens = obj["agentTokens"] as? [[String: Any]] {
                    for index in rawTokens.indices { rawTokens[index].removeValue(forKey: "secretHash") }
                    obj["agentTokens"] = rawTokens
                }
                // Leases in the snapshot are metadata only.
                if var rawLeases = obj["agentLeases"] as? [[String: Any]] {
                    for index in rawLeases.indices {
                        if let secrets = rawLeases[index]["secrets"] as? [String: Any] {
                            rawLeases[index]["envNames"] = secrets.keys.sorted()
                        }
                        rawLeases[index].removeValue(forKey: "secrets")
                        rawLeases[index].removeValue(forKey: "tokenHash")
                    }
                    obj["agentLeases"] = rawLeases
                }
                // Generator history goes to the page as metadata only; values come per entry on request.
                if let history = state.generatorHistory {
                    obj["generatorHistory"] = history.map { entry -> [String: Any] in
                        ["id": entry.id.uuidString, "kind": entry.kind, "length": entry.value.count, "createdAt": entry.createdAt.timeIntervalSince1970 * 1000]
                    }
                }
                snapshot["state"] = obj
            }
        }

        let report = health
        snapshot["health"] = [
            "weak": report.weak.map { $0.uuidString },
            "reused": report.reused.map { $0.uuidString },
            "old": report.old.map { $0.uuidString },
            "missing2FA": report.missing2FA.map { $0.uuidString },
            "twoFactorGuides": Dictionary(uniqueKeysWithValues: report.twoFactorGuides.map { ($0.key.uuidString, $0.value) }),
            "breached": report.breached.map { $0.uuidString },
            "unsecured": report.unsecured.map { $0.uuidString },
            "totalSecrets": report.totalSecrets,
            "totalLogins": report.totalLogins,
            "score": report.score,
            "band": SecurityScore.band(report.score),
            "ignoredCount": report.ignoredCount,
        ] as [String: Any]

        snapshot["server"] = [
            "running": serverRunning,
            "error": serverError ?? NSNull(),
            "enabled": state?.settings.agentEnabled ?? true,
            "port": state?.settings.agentPort ?? 47820,
        ] as [String: Any]

        return snapshot
    }

    /// Page-side copy of the state. Item dictionaries are cached by value, so an unchanged
    /// item is not encoded again on every snapshot (large vaults: thousands of items).
    private func sanitizedStateDict(_ state: AppState) -> [String: Any]? {
        var shell = state
        shell.items = []
        guard var obj = encodeDict(shell) else { return nil }
        var rawItems: [[String: Any]] = []
        rawItems.reserveCapacity(state.items.count)
        var nextCache: [UUID: SnapshotItemCacheEntry] = [:]
        for item in state.items {
            if let cached = snapshotItemCache[item.id], cached.item == item {
                rawItems.append(cached.dict)
                nextCache[item.id] = cached
                continue
            }
            guard let encoded = encodeDict(item) else { continue }
            let dict = sanitizedItemDict(encoded, original: item)
            rawItems.append(dict)
            nextCache[item.id] = SnapshotItemCacheEntry(item: item, dict: dict)
        }
        snapshotItemCache = nextCache
        obj["items"] = rawItems
        return obj
    }

    private func sanitizedItemDict(_ encoded: [String: Any], original: Item) -> [String: Any] {
        var dict = encoded
        dict.removeValue(forKey: "watchtowerIgnoredFingerprint")
        dict["password"] = ""
        dict["hasPassword"] = !original.password.isEmpty
        dict["passwordLength"] = original.password.count
        dict["notes"] = ""
        dict["hasNotes"] = !original.notes.isEmpty
        dict["notesLength"] = original.notes.count
        dict["totpSecret"] = ""
        dict["hasTOTP"] = !original.totpSecret.isEmpty
        dict["apiKeySecret"] = ""
        dict["hasApiKeySecret"] = !original.apiKeySecret.isEmpty
        dict["apiKeySecretLength"] = original.apiKeySecret.count
        dict["sshPrivateKey"] = ""
        dict["hasSshPrivateKey"] = !original.sshPrivateKey.isEmpty
        dict["cardNumber"] = ""
        dict["hasCardNumber"] = !original.cardNumber.isEmpty
        dict["cardNumberLength"] = original.cardNumber.count
        dict["cardCVV"] = ""
        dict["hasCardCVV"] = !original.cardCVV.isEmpty
        if let extra = original.extra {
            var safe: [String: String] = [:]
            var secretLengths: [String: Int] = [:]
            // Fail closed: only keys the current type lists as non-secret are sent as plain text.
            let plainKeys = Set(original.type.extraFields.filter { !$0.secret }.map(\.key))
            for (key, value) in extra {
                if plainKeys.contains(key) { safe[key] = value }
                else if !value.isEmpty { secretLengths[key] = value.count }
            }
            dict["extra"] = safe
            dict["extraSecret"] = secretLengths
        }
        if let files = original.attachments {
            dict["attachments"] = files.map { ["id": $0.id.uuidString, "name": $0.name, "size": $0.size, "mime": $0.mime, "addedAt": $0.addedAt.timeIntervalSince1970 * 1000] as [String: Any] }
        }
        if let keys = original.passkeys {
            dict["passkeys"] = keys.map { key -> [String: Any] in
                var row: [String: Any] = ["id": key.id.uuidString, "rpID": key.rpID, "rpName": key.rpName, "userName": key.userName, "createdAt": key.createdAt.timeIntervalSince1970 * 1000, "signCount": key.signCount]
                if let used = key.lastUsedAt { row["lastUsedAt"] = used.timeIntervalSince1970 * 1000 }
                return row
            }
        }
        if let rawCF = dict["customFields"] as? [[String: Any]] {
            var safeCF: [[String: Any]] = []
            for (cfIndex, var field) in rawCF.enumerated() {
                let originalField = cfIndex < original.customFields.count ? original.customFields[cfIndex] : nil
                if (field["isSecret"] as? Bool) == true {
                    field["value"] = ""
                    field["hasValue"] = !(originalField?.value.isEmpty ?? true)
                } else {
                    field["hasValue"] = !((field["value"] as? String) ?? "").isEmpty
                }
                safeCF.append(field)
            }
            dict["customFields"] = safeCF
        }
        if let rawHistory = dict["passwordHistory"] as? [[String: Any]] {
            let historyByID = Dictionary(original.passwordHistory.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
            var safeHistory: [[String: Any]] = []
            for var entry in rawHistory {
                if let entryID = entry["id"] as? String, let originalEntry = historyByID[entryID] {
                    entry["password"] = ""
                    entry["length"] = originalEntry.password.count
                }
                safeHistory.append(entry)
            }
            dict["passwordHistory"] = safeHistory
        }
        return dict
    }

    // MARK: - Web actions

    private func webOK(_ extra: [String: Any] = [:]) -> [String: Any] {
        var response: [String: Any] = ["ok": true, "snapshot": webSnapshot()]
        for (key, value) in extra { response[key] = value }
        return response
    }

    private func webFail(_ message: String) -> [String: Any] {
        ["ok": false, "error": message, "snapshot": webSnapshot()]
    }

    private func parseUUID(_ value: Any?) -> UUID? {
        guard let string = value as? String else { return nil }
        return UUID(uuidString: string)
    }

    private func parseUUIDArray(_ value: Any?) -> [UUID] {
        (value as? [String] ?? []).compactMap { UUID(uuidString: $0) }
    }

    private func intOrNil(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    /// Activity export cell: always quoted, and a leading formula character is neutralized so a
    /// spreadsheet never runs agent-supplied text (reasons, titles) as a formula.
    func csvSafeCell(_ raw: String) -> String {
        var text = raw
        if let first = text.first, ["=", "+", "-", "@", "\t", "\r"].contains(first) { text = "'" + text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private func csvEscape(_ raw: String) -> String {
        let needsQuotes = raw.contains(",") || raw.contains("\"") || raw.contains("\n") || raw.contains("\r")
        let escaped = raw.replacingOccurrences(of: "\"", with: "\"\"")
        return needsQuotes ? "\"\(escaped)\"" : escaped
    }

    func handleWebAction(action: String, payload: [String: Any]) async -> [String: Any] {
        switch action {
        case "bootstrap":
            return webOK()

        #if DEBUG
        // Debug builds only: the polish audit script writes its measurements here.
        case "debugReport":
            if let path = ProcessInfo.processInfo.environment["OPENPASSWORD_DEBUG_OUT"], !path.isEmpty,
               let text = payload["text"] as? String {
                // "step" names the screen on show, so the audit script can take its screenshot.
                let target = (payload["step"] as? Bool) == true ? path + ".step" : path
                try? text.write(toFile: target, atomically: true, encoding: .utf8)
            }
            return webOK()
        #endif

        case "createVault":
            let password = payload["password"] as? String ?? ""
            let demo = (payload["demo"] as? Bool) ?? false
            if createVault(password: password, demo: demo) {
                let display = secureSecretKey(vaultID: vaultID).map { SecretKey.display($0) } ?? ""
                return webOK(["secretKey": display, "vaultId": vaultID])
            }
            return webFail(unlockError ?? "Could not create the vault.")

        case "unlock":
            let password = payload["password"] as? String ?? ""
            let secretKeyInput = payload["secretKey"] as? String
            if unlock(password: password, secretKeyInput: secretKeyInput) {
                usageEvents.record("vault:unlock-password", source: "app")
                return webOK()
            }
            usageEvents.record("vault:unlock-failed", source: "app")
            return webFail(unlockError ?? "Wrong master password. Try again.")

        case "unlockBiometric":
            if await unlockWithBiometrics() {
                usageEvents.record("vault:unlock-touch-id", source: "app")
                return webOK()
            }
            usageEvents.record("vault:unlock-touch-id-failed", source: "app")
            return webFail(unlockError ?? "Touch ID failed.")

        case "lock":
            lock()
            return webOK()

        case "panicLock":
            panicLock()
            return webOK()

        case "enableBiometric":
            let ok = await enableBiometricUnlock()
            return ok ? webOK() : webFail("Could not enable Touch ID unlock.")

        case "disableBiometric":
            disableBiometricUnlock()
            return webOK()

        case "revealSecretKey":
            guard isUnlocked, let raw = secureSecretKey(vaultID: vaultID) else { return webFail("Secret Key is not available on this Mac.") }
            addAudit(.secretRevealed, title: "Revealed Secret Key", fields: ["secretKey"])
            persist()
            return webOK(["secretKey": SecretKey.display(raw)])

        case "saveRecoverySheet":
            guard isUnlocked, let raw = secureSecretKey(vaultID: vaultID) else { return webFail("Secret Key is not available on this Mac.") }
            // The recovery code is only known right after it is made, so the page passes it back once.
            let code = (payload["recoveryCode"] as? String).flatMap { RecoveryCode.normalize($0) }.map { RecoveryCode.display($0) }
            return saveRecoverySheet(secretKey: raw, recoveryCode: code)

        case "createRecoveryCode":
            guard isUnlocked else { return webFail("Unlock the vault first.") }
            guard let code = createRecoveryCode(masterPassword: payload["password"] as? String ?? "") else { return webFail("The master password is not correct.") }
            return webOK(["code": code])

        case "removeRecoveryCode":
            guard removeRecoveryCode(masterPassword: payload["password"] as? String ?? "") else { return webFail("The master password is not correct.") }
            showToast("Recovery code removed", symbol: "key.fill")
            return webOK()

        case "recoverAccount":
            do {
                let next = try recoverAccount(code: payload["code"] as? String ?? "", newPassword: payload["newPassword"] as? String ?? "", secretKeyInput: payload["secretKey"] as? String)
                return webOK(["code": next])
            } catch {
                return webFail(error.localizedDescription)
            }

        case "getSecret":
            guard isUnlocked, let id = parseUUID(payload["id"]), let key = payload["key"] as? String else { return webFail("Invalid request.") }
            guard let value = revealField(itemID: id, key: key) else { return webFail("This field is empty.") }
            return webOK(["value": value])

        case "getItemForEdit":
            guard isUnlocked, let id = parseUUID(payload["id"]), let item = item(id: id), var dict = encodeDict(item) else { return webFail("Item not found.") }
            // File keys and passkey private keys never reach the page. upsertItem keeps the stored ones.
            dict.removeValue(forKey: "attachments")
            dict.removeValue(forKey: "passkeys")
            return webOK(["item": dict])

        case "addAttachment":
            guard isUnlocked, let id = parseUUID(payload["itemId"]) else { return webFail("Invalid request.") }
            let panel = NSOpenPanel()
            panel.title = "Attach a file"
            panel.prompt = "Attach"
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = true
            guard panel.runModal() == .OK else { return webOK(["added": 0]) }
            var added = 0
            for url in panel.urls {
                do { try addAttachment(itemID: id, fileURL: url); added += 1 }
                catch { return webFail("\(url.lastPathComponent): \(error.localizedDescription)") }
            }
            if added > 0 { showToast(added == 1 ? "File attached" : "\(added) files attached", symbol: "paperclip") }
            return webOK(["added": added])

        case "saveAttachment":
            guard isUnlocked, let id = parseUUID(payload["itemId"]), let fileID = parseUUID(payload["attachmentId"]),
                  let file = item(id: id)?.attachments?.first(where: { $0.id == fileID }) else { return webFail("File not found.") }
            let panel = NSSavePanel()
            panel.title = "Save file"
            panel.nameFieldStringValue = file.name
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return webOK(["saved": false]) }
            do { try saveAttachment(itemID: id, attachmentID: fileID, to: url) } catch { return webFail(error.localizedDescription) }
            showToast("File saved", symbol: "square.and.arrow.down")
            return webOK(["saved": true])

        case "removeAttachment":
            guard isUnlocked, let id = parseUUID(payload["itemId"]), let fileID = parseUUID(payload["attachmentId"]) else { return webFail("Invalid request.") }
            removeAttachment(itemID: id, attachmentID: fileID)
            return webOK()

        case "shareItem":
            guard isUnlocked, let id = parseUUID(payload["itemId"]), let original = item(id: id) else { return webFail("Item not found.") }
            do {
                let share = try makeShare(itemID: id, expiresInDays: intOrNil(payload["days"]) ?? 7, includeFiles: (payload["includeFiles"] as? Bool) ?? true)
                let panel = NSSavePanel()
                panel.title = "Save share file"
                panel.nameFieldStringValue = VaultStore.safeFileName(original.title) + ".opshare"
                panel.canCreateDirectories = true
                guard panel.runModal() == .OK, let url = panel.url else { return webOK(["saved": false]) }
                try share.file.write(to: url, options: .atomic)
                return webOK(["saved": true, "code": share.code, "fileName": url.lastPathComponent])
            } catch {
                return webFail(error.localizedDescription)
            }

        case "addVault":
            guard let vault = createVaultEntry(name: payload["name"] as? String ?? "") else { return webFail("Enter a name for the vault.") }
            return webOK(["vaultId": vault.id.uuidString])

        case "renameVault":
            guard let id = UUID(uuidString: payload["id"] as? String ?? ""), renameVault(id, to: payload["name"] as? String ?? "") else { return webFail("Enter a name for the vault.") }
            return webOK()

        case "deleteVault":
            guard let id = UUID(uuidString: payload["id"] as? String ?? "") else { return webFail("Unknown vault.") }
            do { try deleteVault(id); return webOK() } catch { return webFail(error.localizedDescription) }

        case "setVaultTravelSafe":
            guard let id = UUID(uuidString: payload["id"] as? String ?? "") else { return webFail("Unknown vault.") }
            setVaultSafeForTravel(id, (payload["on"] as? Bool) ?? false)
            return webOK()

        case "enableTravelMode":
            let panel = NSSavePanel()
            panel.title = "Save the travel archive"
            panel.message = "Save it OFF this Mac: on a USB stick you leave at home, or on another computer. You need it and the travel code to bring the vaults back."
            panel.nameFieldStringValue = "OpenPassword-Travel-\(ISO8601DateFormatter().string(from: Date()).prefix(10)).optravel"
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return webOK(["saved": false]) }
            do {
                let code = try enableTravelMode(masterPassword: payload["password"] as? String ?? "", archiveURL: url)
                return webOK(["saved": true, "code": code, "fileName": url.lastPathComponent])
            } catch {
                return webFail(error.localizedDescription)
            }

        case "disableTravelMode":
            let panel = NSOpenPanel()
            panel.title = "Open the travel archive"
            panel.canChooseDirectories = false
            panel.allowsOtherFileTypes = true
            guard panel.runModal() == .OK, let url = panel.url else { return webOK(["opened": false]) }
            guard let data = try? Data(contentsOf: url), data.count < 200 * 1024 * 1024 else { return webFail("This is not a travel archive.") }
            do {
                try disableTravelMode(archiveData: data, code: payload["code"] as? String ?? "")
                return webOK(["opened": true])
            } catch {
                return webFail(error.localizedDescription)
            }

        case "chooseSyncFolder":
            guard isUnlocked else { return webFail("Unlock the vault first.") }
            let panel = NSOpenPanel()
            panel.title = "Choose a sync folder"
            panel.message = "Choose a folder that your other Macs also see, for example in iCloud Drive. Only encrypted files go there."
            panel.prompt = "Use folder"
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            if let suggested = VaultStore.suggestedSyncFolder {
                try? FileManager.default.createDirectory(at: suggested, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                panel.directoryURL = suggested
            }
            guard panel.runModal() == .OK, let url = panel.url else { return webOK(["chosen": false]) }
            do {
                try enableSync(folder: url)
                showToast("Sync is on", symbol: "arrow.triangle.2.circlepath")
                return webOK(["chosen": true])
            } catch {
                return webFail(error.localizedDescription)
            }

        case "disableSync":
            disableSync()
            return webOK()

        case "syncNow":
            do {
                try syncNow()
                return webOK()
            } catch {
                return webFail(error.localizedDescription)
            }

        case "adoptSyncFolder":
            guard !vaultExists else { return webFail("This Mac already has a vault.") }
            let panel = NSOpenPanel()
            panel.title = "Open your sync folder"
            panel.message = "Choose the folder where your other Mac syncs OpenPassword. It has a file named vault.opv."
            panel.prompt = "Open"
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            if let suggested = VaultStore.suggestedSyncFolder, FileManager.default.fileExists(atPath: suggested.path) { panel.directoryURL = suggested }
            guard panel.runModal() == .OK, let url = panel.url else { return webOK(["chosen": false]) }
            guard FileManager.default.fileExists(atPath: url.appendingPathComponent("vault.opv").path) else {
                return webFail("This folder has no OpenPassword vault. Choose the folder that has vault.opv.")
            }
            do {
                try adoptVault(fromSyncFolder: url)
                return webOK(["chosen": true])
            } catch {
                return webFail("The vault in this folder could not be read.")
            }

        case "chooseShareFile":
            guard isUnlocked else { return webFail("Unlock the vault first.") }
            let panel = NSOpenPanel()
            panel.title = "Open a share file"
            panel.allowedContentTypes = []
            panel.allowsOtherFileTypes = true
            panel.canChooseDirectories = false
            guard panel.runModal() == .OK, let url = panel.url else { return webOK(["chosen": false]) }
            guard let data = try? Data(contentsOf: url), data.count < 40 * 1024 * 1024 else { return webFail("This is not an OpenPassword share file.") }
            pendingShareFile = data
            pendingShare = nil
            return webOK(["chosen": true, "fileName": url.lastPathComponent])

        case "openShare":
            guard isUnlocked, let file = pendingShareFile else { return webFail("Choose a share file first.") }
            do {
                let (package, opened) = try VaultStore.openShare(file: file, code: payload["code"] as? String ?? "")
                pendingShare = opened
                let shared = opened.item
                return webOK(["preview": [
                    "title": shared.title, "type": shared.type.rawValue, "typeTitle": shared.type.title,
                    "sharedBy": opened.sharedBy, "files": opened.files.map(\.name),
                    "expiresAt": package.expiresAt.timeIntervalSince1970 * 1000,
                    "username": shared.username, "urls": shared.urls,
                ] as [String: Any]])
            } catch {
                return webFail(error.localizedDescription)
            }

        case "acceptShare":
            guard isUnlocked, let opened = pendingShare, let vaultID = parseUUID(payload["vaultId"]) else { return webFail("Open the share first.") }
            do {
                let saved = try acceptShare(opened, intoVault: vaultID)
                pendingShare = nil
                pendingShareFile = nil
                return webOK(["itemId": saved.id.uuidString])
            } catch {
                return webFail(error.localizedDescription)
            }

        case "removePasskey":
            guard isUnlocked, let id = parseUUID(payload["itemId"]), let keyID = parseUUID(payload["passkeyId"]) else { return webFail("Invalid request.") }
            removePasskey(itemID: id, passkeyID: keyID)
            return webOK()

        case "recordGenerated":
            let value = payload["value"] as? String ?? ""
            guard !value.isEmpty else { return webFail("Nothing to remember.") }
            recordGenerated(value, kind: payload["kind"] as? String ?? "password")
            return webOK()
        case "revealGenerated":
            guard let id = parseUUID(payload["id"]), let value = generatedValue(id: id) else { return webFail("This password is no longer in the history.") }
            addAudit(.secretRevealed, title: "Revealed generated password", fields: ["generatorHistory"])
            persist()
            return webOK(["value": value])
        case "copyGenerated":
            guard let id = parseUUID(payload["id"]), let value = generatedValue(id: id) else { return webFail("This password is no longer in the history.") }
            copySecret(value, label: "generated password", item: nil)
            return webOK()
        case "clearGeneratorHistory":
            clearGeneratorHistory()
            return webOK()
        case "setWatchtowerIgnored":
            guard let idString = payload["itemId"] as? String, let id = UUID(uuidString: idString),
                  let key = payload["key"] as? String else { return webFail("Invalid alert.") }
            guard setWatchtowerIgnored(itemID: id, key: key, ignored: (payload["ignored"] as? Bool) ?? true) else { return webFail("Could not change this alert.") }
            return webOK([:])
        case "upsertItem":
            guard let dictionary = payload["item"] as? [String: Any],
                  JSONSerialization.isValidJSONObject(dictionary),
                  let data = try? JSONSerialization.data(withJSONObject: dictionary) else {
                return webFail("Invalid item data.")
            }
            do {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .millisecondsSince1970
                let item = try decoder.decode(Item.self, from: data)
                guard vault(id: item.vaultID) != nil else { return webFail("Choose a vault for this item.") }
                let saved = upsertItem(item)
                return webOK(["itemId": saved.id.uuidString])
            } catch {
                return webFail("Could not read the item: \(error.localizedDescription)")
            }

        case "deleteItem":
            guard let id = parseUUID(payload["id"]) else { return webFail("Invalid item.") }
            moveToTrash(id)
            return webOK()

        case "restoreItem":
            guard let id = parseUUID(payload["id"]) else { return webFail("Invalid item.") }
            restoreItem(id)
            return webOK()

        case "purgeItem":
            guard let id = parseUUID(payload["id"]) else { return webFail("Invalid item.") }
            purgeItem(id)
            return webOK()

        case "emptyTrash":
            emptyTrash()
            return webOK()

        case "toggleFavorite":
            guard let id = parseUUID(payload["id"]) else { return webFail("Invalid item.") }
            toggleFavorite(id)
            return webOK()

        case "togglePinned":
            guard let id = parseUUID(payload["id"]) else { return webFail("Invalid item.") }
            togglePinned(id)
            return webOK()

        case "copySecret":
            let label = payload["label"] as? String ?? "value"
            if let id = parseUUID(payload["itemId"]), let key = payload["key"] as? String, let target = item(id: id) {
                guard let value = secretFieldValue(for: target, key: key), !value.isEmpty else { return webFail("This field is empty.") }
                copySecret(value, label: label, item: target)
                return webOK()
            }
            let value = payload["value"] as? String ?? ""
            guard !value.isEmpty else { return webFail("Nothing to copy.") }
            let target = parseUUID(payload["itemId"]).flatMap { item(id: $0) }
            copySecret(value, label: label, item: target)
            return webOK()

        case "totp":
            guard let id = parseUUID(payload["itemId"]), let result = totpCode(for: id) else {
                return ["ok": false, "error": "Invalid TOTP secret."]
            }
            return ["ok": true, "code": result.code, "remaining": result.remaining, "period": result.period]

        case "generate":
            let options = payload["options"] as? [String: Any] ?? [:]
            var response = OnePasswordGenerator.generate(options: options)
            response["ok"] = true
            return response

        case "openExternal":
            guard let raw = payload["url"] as? String else { return ["ok": false] }
            var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.contains("://") { value = "https://" + value }
            guard let url = URL(string: value), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                return ["ok": false]
            }
            NSWorkspace.shared.open(url)
            return ["ok": true]

        case "addMember":
            let name = payload["name"] as? String ?? ""
            let email = payload["email"] as? String ?? ""
            let role = MemberRole(rawValue: payload["role"] as? String ?? "member") ?? .member
            guard let member = addMember(name: name, email: email, role: role) else {
                return webFail("A member with this email already exists.")
            }
            return webOK(["memberName": member.name])

        case "updateMemberRole":
            guard let id = parseUUID(payload["id"]), let role = MemberRole(rawValue: payload["role"] as? String ?? "") else {
                return webFail("Invalid role.")
            }
            updateMemberRole(id: id, role: role)
            return webOK()

        case "removeMember":
            guard let id = parseUUID(payload["id"]) else { return webFail("Invalid member.") }
            removeMember(id: id)
            return webOK()

        case "setShare":
            guard let vaultID = parseUUID(payload["vaultId"]), let memberID = parseUUID(payload["memberId"]) else {
                return webFail("Invalid vault or member.")
            }
            let roleString = payload["role"] as? String
            let role = roleString.flatMap { VaultRole(rawValue: $0) }
            setShare(vaultID: vaultID, memberID: memberID, role: role)
            return webOK()

        case "createToken":
            let name = payload["name"] as? String ?? ""
            let ids = parseUUIDArray(payload["vaultIDs"])
            let template = TokenTemplate(rawValue: payload["template"] as? String ?? "useOnly") ?? .useOnly
            let hours = intOrNil(payload["expiresInHours"]) ?? 168
            let expiresAt = hours > 0 ? Date().addingTimeInterval(Double(hours) * 3600) : nil
            let allowWhileLocked = (payload["allowWhileLocked"] as? Bool) ?? false
            let maxLease = intOrNil(payload["maxLeaseMinutes"]) ?? 60
            guard let created = createAgentToken(name: name, vaultIDs: ids, template: template, expiresAt: expiresAt, allowWhileLocked: allowWhileLocked, maxLeaseMinutes: maxLease) else {
                return webFail("Could not create the token.")
            }
            let tokenDict: [String: Any] = [
                "id": created.token.id.uuidString,
                "name": created.token.name,
                "prefix": created.token.prefix,
                "secret": created.secret,
                "template": created.token.template.rawValue,
                "expiresAt": created.token.expiresAt.map { $0.timeIntervalSince1970 * 1000 } ?? NSNull(),
            ]
            return webOK(["createdTokenId": created.token.id.uuidString, "token": tokenDict])

        case "agentsScan":
            return webOK(["agents": AgentDiscovery.scan(), "bridgePath": AgentDiscovery.bridgePath])

        case "revokeToken":
            guard let id = parseUUID(payload["id"]) else { return webFail("Invalid token.") }
            revokeAgentToken(id: id)
            return webOK()

        case "revokeLease":
            guard let id = parseUUID(payload["id"]) else { return webFail("Invalid lease.") }
            revokeLease(id: id)
            return webOK()

        case "revokeAllLeases":
            revokeAllLeases()
            return webOK()

        case "createRule", "updateRule":
            guard let rawRule = payload["rule"] as? [String: Any] else { return webFail("Invalid rule.") }
            let existingID = parseUUID(rawRule["id"])
            let existing = existingID.flatMap { id in agentRules.first(where: { $0.id == id }) }
            guard let rule = ruleFromPayload(rawRule, existing: existing) else { return webFail("Could not read the rule.") }
            if existing != nil {
                updateAgentRule(rule)
                return webOK(["ruleId": rule.id.uuidString])
            }
            guard let created = createAgentRule(rule) else { return webFail("Could not create the rule.") }
            return webOK(["ruleId": created.id.uuidString])

        case "toggleRule":
            guard let id = parseUUID(payload["id"]) else { return webFail("Invalid rule.") }
            toggleAgentRule(id: id)
            return webOK()

        case "deleteRule":
            guard let id = parseUUID(payload["id"]) else { return webFail("Invalid rule.") }
            deleteAgentRule(id: id)
            return webOK()

        case "agentDecision":
            let id = payload["id"] as? String ?? ""
            let approved = (payload["approved"] as? Bool) ?? false
            let duration = intOrNil(payload["durationMinutes"])
            let result = await decideAgentPrompt(id: id, approved: approved, durationMinutes: duration, password: payload["password"] as? String)
            return result.ok ? ["ok": true] : ["ok": false, "error": result.error ?? "Could not complete the request."]

        case "setKeepInMenuBar":
            setKeepInMenuBar(payload["enabled"] as? Bool ?? true)
            return webOK()

        case "trackEvents":
            // Names only; anything that is not an `area:action` name is dropped.
            let events = (payload["events"] as? [[String: Any]] ?? []).prefix(100)
            for event in events {
                guard let name = event["name"] as? String else { continue }
                usageEvents.record(name, page: event["page"] as? String)
            }
            return ["ok": true]

        case "usageEventsSummary":
            let summary = usageEvents.summary()
            return ["ok": true, "summary": [
                "enabled": usageEvents.enabled,
                "total": summary.total,
                "lastSevenDays": summary.lastSevenDays,
                "top": summary.top.map { ["name": $0.name, "count": $0.count] },
                "firstAt": summary.firstAt.map { ISO8601DateFormatter().string(from: $0) } as Any,
                "path": usageEvents.fileURL.path
            ]]

        case "setUsageEvents":
            usageEvents.setEnabled(payload["enabled"] as? Bool ?? true)
            return webOK()

        case "clearUsageEvents":
            usageEvents.clear()
            if isUnlocked {
                addAudit(.settingsChanged, title: "Cleared usage events")
                persist()
            }
            return webOK()

        case "revealVaultFile":
            guard FileManager.default.fileExists(atPath: vaultFileURL.path) else { return webFail("The vault file does not exist yet.") }
            NSWorkspace.shared.activateFileViewerSelecting([vaultFileURL])
            return ["ok": true]

        case "checkForUpdates":
            guard AppUpdater.shared.isConfigured else { return webFail("This build has no update feed.") }
            AppUpdater.shared.checkForUpdates(nil)
            return ["ok": true]

        case "updateNow":
            guard AppUpdater.shared.isConfigured else { return webFail("This build has no update feed.") }
            AppUpdater.shared.updateNow(nil)
            return ["ok": true]

        case "setAutoUpdates":
            guard AppUpdater.shared.isConfigured else { return webFail("This build has no update feed.") }
            AppUpdater.shared.automaticallyChecks = payload["enabled"] as? Bool ?? true
            return webOK()

        case "revealUsageEvents":
            NSWorkspace.shared.activateFileViewerSelecting([usageEvents.fileURL])
            return ["ok": true]

        case "setLockOnDisplaySleep":
            setLockOnDisplaySleep(payload["enabled"] as? Bool ?? true)
            return webOK()

        case "setAgentEnabled":
            setAgentEnabled(payload["enabled"] as? Bool ?? false)
            return webOK()

        case "setAutoLock":
            guard let minutes = intOrNil(payload["minutes"]) else { return webFail("Invalid value.") }
            setAutoLockMinutes(minutes)
            return webOK()

        case "setClipboard":
            guard let seconds = intOrNil(payload["seconds"]) else { return webFail("Invalid value.") }
            setClipboardClearSeconds(seconds)
            return webOK()

        case "changePassword":
            let current = payload["current"] as? String ?? ""
            let new = payload["new"] as? String ?? ""
            if changeMasterPassword(current: current, new: new) { return webOK() }
            return webFail("The current password is not correct.")

        case "exportBackup":
            let panel = NSSavePanel()
            panel.title = "Export encrypted backup"
            panel.nameFieldStringValue = "OpenPassword-Backup.opv"
            panel.canCreateDirectories = true
            panel.showsTagField = false
            if panel.runModal() == .OK, let url = panel.url {
                exportBackup(to: url)
                return webOK(["saved": true])
            }
            return webOK(["saved": false])

        case "exportCSV":
            return exportPlaintext(format: "csv")

        case "exportJSON":
            return exportPlaintext(format: "json")

        case "exportActivity":
            return exportActivityCSV()

        case "chooseImportFile":
            return chooseImportFile()

        case "commitImport":
            let count = pendingImportItems.count
            let source = pendingImportSummary["format"] as? String ?? "file"
            addImportedItems(pendingImportItems, source: source)
            pendingImportItems = []
            pendingImportSummary = [:]
            return webOK(["imported": count])

        case "cancelImport":
            pendingImportItems = []
            pendingImportSummary = [:]
            return webOK()

        case "checkBreaches":
            return await checkBreaches()

        // MARK: Browser extension (BrowserBridge.swift)
        case "browserStatus":
            return webOK(["browser": browserSettingsStatus()])

        case "installBrowserSupport":
            return installBrowserSupport()

        case "autofillStatus":
            return webOK(["autofill": await autoFillSettingsStatus()])

        case "autofillTurnOn":
            return await autoFillTurnOn()

        case "autofillOpenSettings":
            try? await ASSettingsHelper.openCredentialProviderAppSettings()
            return webOK()

        case "setAutofillSuggestions":
            setAutoFillSuggestions(payload["enabled"] as? Bool ?? true)
            return webOK(["autofill": await autoFillSettingsStatus()])

        default:
            return webFail("Unknown action: \(action)")
        }
    }

    // MARK: - Helpers

    private func ruleFromPayload(_ raw: [String: Any], existing: AgentRule?) -> AgentRule? {
        let name = (raw["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let effect = RuleEffect(rawValue: raw["effect"] as? String ?? "deny") ?? .deny
        let subjects = (raw["subjectTokenIDs"] as? [String] ?? []).compactMap { UUID(uuidString: $0) }
        let actions = (raw["actions"] as? [String] ?? []).compactMap { AgentAction(rawValue: $0) }
        let vaults = (raw["vaultIDs"] as? [String] ?? []).compactMap { UUID(uuidString: $0) }
        let itemTypes = raw["itemTypes"] as? [String] ?? []
        var windowStart = intOrNil(raw["windowStart"])
        var windowEnd = intOrNil(raw["windowEnd"])
        if windowStart == nil || windowEnd == nil { windowStart = nil; windowEnd = nil }
        let dailyLimit = intOrNil(raw["dailyLimit"]).flatMap { $0 > 0 ? $0 : nil }
        let enabled = (raw["enabled"] as? Bool) ?? existing?.enabled ?? true
        return AgentRule(
            id: existing?.id ?? UUID(),
            name: name,
            enabled: enabled,
            effect: effect,
            subjectTokenIDs: subjects,
            actions: actions,
            vaultIDs: vaults,
            itemTypes: itemTypes,
            windowStart: windowStart,
            windowEnd: windowEnd,
            dailyLimit: dailyLimit,
            createdAt: existing?.createdAt ?? Date(),
            updatedAt: Date()
        )
    }

    /// Writes a private (0600) text file chosen by the user.
    private func writeKitFile(_ text: String, to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        guard FileManager.default.createFile(atPath: url.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    private func saveRecoverySheet(secretKey: String, recoveryCode: String? = nil) -> [String: Any] {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.showsTagField = false
        let stamp = ISO8601DateFormatter().string(from: Date())
        let text: String
        if let recoveryCode {
            // The recovery code goes into its own document, never next to the Secret Key.
            panel.title = "Save recovery code"
            panel.nameFieldStringValue = "OpenPassword-Recovery-Code.txt"
            text = """
            OpenPassword Recovery Code
            ==========================
            Vault ID:       \(vaultID)
            Recovery code:  \(recoveryCode)

            This code works once. Together with your Secret Key it sets a new master
            password if you forget it. Keep it apart from your Secret Key, for example
            printed in a different place. After you use it, OpenPassword gives you a new one.

            Generated: \(stamp)
            """
        } else {
            panel.title = "Save Emergency Kit"
            panel.nameFieldStringValue = "OpenPassword-Emergency-Kit.txt"
            text = """
            OpenPassword Emergency Kit
            ==========================
            Vault ID:    \(vaultID)
            Secret Key:  \(SecretKey.display(secretKey))
            Vault file:  \(vaultFileURL.path)

            Master password: ______________________________ (write it here by hand, or keep it in your head)

            Keep this kit offline, in a safe place. Anyone with this kit, your master
            password and a copy of the vault file can open the vault. There is no backdoor
            and no server.

            To restore on another Mac:
            1. Install OpenPassword and open the app.
            2. Put your vault file in ~/Library/Application Support/OpenPassword/vault.opv,
               or choose your sync folder.
            3. Enter the Secret Key above when the lock screen asks for it.
            4. Enter your master password.

            Generated: \(stamp)
            """
        }
        guard panel.runModal() == .OK, let url = panel.url else { return webOK(["saved": false]) }
        do {
            try writeKitFile(text, to: url)
            addAudit(.export, title: recoveryCode == nil ? "Saved Emergency Kit" : "Saved recovery code", detail: url.lastPathComponent)
            persist()
            showToast(recoveryCode == nil ? "Emergency Kit saved" : "Recovery code saved", symbol: "square.and.arrow.up")
            return webOK(["saved": true])
        } catch {
            return webFail("Could not save the file.")
        }
    }

    private func exportPlaintext(format: String) -> [String: Any] {
        guard isUnlocked else { return webFail("Unlock the vault first.") }
        let panel = NSSavePanel()
        panel.title = "Export unencrypted \(format.uppercased())"
        panel.nameFieldStringValue = format == "csv" ? "OpenPassword-Export.csv" : "OpenPassword-Export.json"
        panel.canCreateDirectories = true
        panel.showsTagField = false
        guard panel.runModal() == .OK, let url = panel.url else { return webOK(["saved": false]) }
        let items = exportItemRows()
        do {
            if format == "csv" {
                let headers = ["title", "type", "vault", "folder", "username", "password", "urls", "notes", "totp_secret", "totp_algorithm", "totp_digits", "totp_period", "api_key_id", "api_key_secret", "api_base_url", "environment", "cardholder", "card_number", "card_expiry", "card_cvv", "full_name", "email", "phone", "address", "ssh_public_key", "ssh_private_key", "tags", "custom_fields", "created_by", "updated_by"]
                var lines = [headers.joined(separator: ",")]
                for item in items {
                    let custom = item.customFields.map { "\($0.label): \($0.value)" }.joined(separator: "; ")
                    let row = [
                        item.title, item.type.rawValue, vaultName(item.vaultID), folderName(item.folderID) ?? "", item.username, item.password,
                        item.urls.joined(separator: " "), item.notes, item.totpSecret, item.totpAlgorithm, String(item.totpDigits), String(item.totpPeriod),
                        item.apiKeyID, item.apiKeySecret, item.apiBaseURL, item.environment, item.cardholder, item.cardNumber, item.cardExpiry, item.cardCVV,
                        item.fullName, item.email, item.phone, item.address, item.sshPublicKey, item.sshPrivateKey, item.tags.joined(separator: ","),
                        custom, item.createdBy, item.updatedBy,
                    ]
                    lines.append(row.map(csvEscape).joined(separator: ","))
                }
                try writePlaintextFile(Data(lines.joined(separator: "\n").utf8), to: url)
            } else {
                let objects: [[String: Any]] = items.map { item in
                    [
                        "title": item.title, "type": item.type.rawValue, "vault": vaultName(item.vaultID), "folder": folderName(item.folderID) ?? "",
                        "username": item.username, "password": item.password, "urls": item.urls, "notes": item.notes,
                        "totpSecret": item.totpSecret, "totpAlgorithm": item.totpAlgorithm, "totpDigits": item.totpDigits, "totpPeriod": item.totpPeriod,
                        "apiKeyID": item.apiKeyID, "apiKeySecret": item.apiKeySecret, "apiBaseURL": item.apiBaseURL, "environment": item.environment,
                        "cardholder": item.cardholder, "cardNumber": item.cardNumber, "cardExpiry": item.cardExpiry, "cardCVV": item.cardCVV,
                        "fullName": item.fullName, "email": item.email, "phone": item.phone, "address": item.address,
                        "sshPublicKey": item.sshPublicKey, "sshPrivateKey": item.sshPrivateKey,
                        "tags": item.tags, "customFields": item.customFields.map { ["label": $0.label, "value": $0.value, "isSecret": $0.isSecret] },
                        "createdBy": item.createdBy, "updatedBy": item.updatedBy,
                    ]
                }
                let data = try JSONSerialization.data(withJSONObject: objects, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
                try writePlaintextFile(data, to: url)
            }
            addAudit(.export, title: "Exported unencrypted \(format.uppercased())", detail: url.lastPathComponent)
            persist()
            showToast("Export saved", symbol: "square.and.arrow.up")
            return webOK(["saved": true])
        } catch {
            return webFail("Could not write the export file.")
        }
    }

    private func writePlaintextFile(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func exportActivityCSV() -> [String: Any] {
        guard isUnlocked else { return webFail("Unlock the vault first.") }
        let panel = NSSavePanel()
        panel.title = "Export activity log"
        panel.nameFieldStringValue = "OpenPassword-Activity.csv"
        panel.canCreateDirectories = true
        panel.showsTagField = false
        guard panel.runModal() == .OK, let url = panel.url else { return webOK(["saved": false]) }
        let headers = ["time", "actor", "actor_kind", "action", "title", "detail", "outcome", "reason", "tool", "client", "rule", "fields", "vault_id", "item_id", "hash"]
        let formatter = ISO8601DateFormatter()
        var lines = [headers.joined(separator: ",")]
        for event in auditEvents {
            let row = [
                formatter.string(from: event.date), event.actor, event.actorKind, event.kind.rawValue, event.title, event.detail, event.outcome,
                event.reason, event.tool, event.clientName, event.ruleName, event.fields.joined(separator: "; "), event.vaultID?.uuidString ?? "", event.itemID?.uuidString ?? "", event.hash,
            ]
            lines.append(row.map(csvSafeCell).joined(separator: ","))
        }
        do {
            try writePlaintextFile(Data(lines.joined(separator: "\n").utf8), to: url)
            return webOK(["saved": true])
        } catch {
            return webFail("Could not write the activity export.")
        }
    }

    private func chooseImportFile() -> [String: Any] {
        guard isUnlocked else { return webFail("Unlock the vault first.") }
        let panel = NSOpenPanel()
        panel.title = "Import items"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.commaSeparatedText, .json, UTType(filenameExtension: "1pux") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return webOK(["cancelled": true]) }
        do {
            let parsed = try Importers.parse(url: url)
            guard let targetVault = vaultFilterID.flatMap({ vault(id: $0) }) ?? vaults.first else {
                return webFail("Create a vault before importing.")
            }
            var items: [Item] = []
            let now = Date()
            for draft in parsed.drafts {
                var item = Item(vaultID: targetVault.id, folderID: nil, type: draft.type, title: draft.title)
                item.username = draft.username
                item.password = draft.password
                item.urls = draft.urls
                item.notes = draft.notes
                item.totpSecret = draft.totpSecret
                item.tags = draft.tags
                item.apiKeySecret = draft.apiKeySecret
                item.apiKeyID = draft.apiKeyID
                item.apiBaseURL = draft.apiBaseURL
                item.environment = draft.environment
                item.createdAt = now
                item.updatedAt = now
                item.createdBy = "import"
                item.updatedBy = "import"
                items.append(item)
            }
            pendingImportItems = items
            pendingImportSummary = ["format": parsed.format, "count": items.count, "skipped": parsed.skipped, "vault": targetVault.name]
            return webOK(["preview": [
                "format": parsed.format,
                "count": items.count,
                "skipped": parsed.skipped,
                "titles": items.prefix(5).map { $0.title },
                "vault": targetVault.name,
            ] as [String: Any]])
        } catch {
            return webFail(error.localizedDescription)
        }
    }

    private func checkBreaches() async -> [String: Any] {
        guard isUnlocked else { return webFail("Unlock the vault first.") }
        let candidates: [(item: Item, suffix: String)] = activeItems.compactMap { item in
            guard (item.type == .login || item.type == .password), !item.password.isEmpty else { return nil }
            let hash = VaultCrypto.sha1Hex(Data(item.password.utf8)).uppercased()
            return (item, String(hash.dropFirst(5)))
        }
        guard !candidates.isEmpty else {
            state?.settings.breachCheckOptIn = true
            state?.breachMatches = [:]
            state?.breachCheckedAt = Date()
            addAudit(.breachCheck, title: "Checked passwords against known breaches", detail: "No passwords to check")
            persist()
            return webOK(["checked": 0, "found": 0])
        }
        var byPrefix: [String: [String]] = [:]
        for candidate in candidates {
            let prefix = String(VaultCrypto.sha1Hex(Data(candidate.item.password.utf8)).uppercased().prefix(5))
            byPrefix[prefix, default: []].append(candidate.suffix)
        }
        var matchesBySuffix: [String: Int] = [:]
        do {
            for prefix in byPrefix.keys.sorted() {
                guard let url = URL(string: "https://api.pwnedpasswords.com/range/\(prefix)") else { continue }
                var request = URLRequest(url: url)
                request.timeoutInterval = 20
                request.setValue("OpenPassword/0.2 breach check (k-anonymity)", forHTTPHeaderField: "User-Agent")
                request.setValue("true", forHTTPHeaderField: "Add-Padding")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200, let text = String(data: data, encoding: .utf8) else {
                    throw NSError(domain: "OpenPassword", code: 1, userInfo: [NSLocalizedDescriptionKey: "Breach check service returned an error."])
                }
                for line in text.split(whereSeparator: { $0.isNewline }) {
                    let parts = line.split(separator: ":")
                    guard parts.count == 2, let count = Int(parts[1].trimmingCharacters(in: .whitespaces)) else { continue }
                    matchesBySuffix[String(parts[0]).uppercased()] = count
                }
            }
        } catch {
            return webFail("Could not reach the breach check service. Check your internet connection and try again.")
        }
        var results: [String: Int] = [:]
        var found = 0
        for candidate in candidates {
            if let count = matchesBySuffix[candidate.suffix], count > 0 {
                results[candidate.item.id.uuidString] = count
                found += 1
            }
        }
        guard var current = state else { return webFail("Vault is locked.") }
        current.breachMatches = results
        current.breachCheckedAt = Date()
        current.settings.breachCheckOptIn = true
        state = current
        addAudit(.breachCheck, title: "Checked passwords against known breaches", detail: "\(candidates.count) checked · \(found) found in breaches")
        persist()
        return webOK(["checked": candidates.count, "found": found])
    }
}
