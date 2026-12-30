import Foundation
import Security
import LocalAuthentication

/// Keychain storage for the vault Secret Key and the optional Touch ID root key.
///
/// Keys live in the login Keychain as generic passwords with
/// `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`. Touch ID is enforced by
/// LocalAuthentication before the root key is read. A future Developer ID build can move
/// the biometric item to the data protection Keychain with a user-presence access control.
enum KeychainStore {
    static let service = "eu.eliasconrad.openpassword"

    private static func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    @discardableResult
    static func saveData(_ data: Data, account: String, label: String) -> Bool {
        delete(account: account)
        var query = baseQuery(account: account)
        query[kSecValueData as String] = data
        query[kSecAttrLabel as String] = label
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        if status != errSecSuccess {
            #if DEBUG
            NSLog("OpenPassword Keychain save failed for %@: %d", account, status)
            #endif
            return false
        }
        return true
    }

    static func loadData(account: String, prompt: String? = nil) -> Data? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        if let prompt {
            query[kSecUseOperationPrompt as String] = prompt
        }
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return data
    }

    static func hasData(account: String) -> Bool {
        var query = baseQuery(account: account)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess
    }

    static func delete(account: String) {
        SecItemDelete(baseQuery(account: account) as CFDictionary)
    }

    // MARK: - Vault helpers

    static func secretKeyAccount(_ vaultID: String) -> String { "vault-secret-key-\(vaultID)" }
    static func biometricRootAccount(_ vaultID: String) -> String { "vault-biometric-root-\(vaultID)" }

    static var canUseBiometrics: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["OPENPASSWORD_TEST_NO_BIOMETRIC"] == "1" { return false }
        #endif
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }

    /// Touch ID or, on a Mac without Touch ID (or with the lid closed), the Mac login password.
    static var canUseSystemAuth: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["OPENPASSWORD_TEST_NO_BIOMETRIC"] == "1" { return false }
        #endif
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    /// Requests system authentication. With `allowDevicePasscode` the macOS sheet accepts
    /// Touch ID or the Mac login password (the user can choose "Use Password").
    static func authenticate(reason: String, allowDevicePasscode: Bool = false) async -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["OPENPASSWORD_TEST_BIOMETRIC"] == "1" { return true }
        #endif
        let policy: LAPolicy = allowDevicePasscode ? .deviceOwnerAuthentication : .deviceOwnerAuthenticationWithBiometrics
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(policy, error: &error) else {
            return false
        }
        return await withCheckedContinuation { continuation in
            context.evaluatePolicy(policy, localizedReason: reason) { success, _ in
                _ = context
                continuation.resume(returning: success)
            }
        }
    }
}
