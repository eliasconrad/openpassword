import AppKit
import Foundation
import OpenPasswordBridgeClient

/// Talks to the OpenPassword app over the signed and sealed local channel, with the AutoFill
/// pairing secret from this team's Keychain access group (only this team's signed code reads it).
struct AppClient {
    static let accessGroup = "W767M6TSQ7.eu.eliasconrad.openpassword"
    static let appBundleID = "eu.eliasconrad.openpassword"

    let channel = SignedChannel(baseURL: SignedChannel.loopbackBase(nil),
                                headers: ["X-OP-Client": "autofill", "User-Agent": "openpassword-autofill"])

    enum Failure: Error { case notRunning, notPaired, untrusted, http(Int) }

    /// Data protection Keychain, this team's access group (see AutoFillPairing in the app).
    func secret() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "eu.eliasconrad.openpassword.autofill",
            kSecAttrAccount as String: "pairing",
            kSecAttrAccessGroup as String: Self.accessGroup,
            kSecUseDataProtectionKeychain as String: true,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
              let text = String(data: data, encoding: .utf8) else { return nil }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.hasPrefix("opa_") ? value : nil
    }

    /// Blocking: call from a background queue.
    func call(_ route: String, _ body: [String: Any] = [:], timeout: TimeInterval = 15) -> Result<[String: Any], Failure> {
        guard let secret = secret() else { return .failure(.notPaired) }
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return .failure(.http(400)) }
        let result = channel.post(route: route, body: data, secret: secret, timeout: timeout)
        if result.refused || result.status == 0 { return .failure(.notRunning) }
        if result.status == 401 { return .failure(.notPaired) }
        if result.status == 502 { return .failure(.untrusted) }
        guard result.status == 200, let object = try? JSONSerialization.jsonObject(with: result.body) as? [String: Any] else {
            return .failure(.http(result.status))
        }
        return .success(object)
    }

    /// Starts OpenPassword in the menu bar, without a window.
    func launchApp() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.appBundleID) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.arguments = ["--background"]
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in }
    }
}
