import Foundation
import Security

/// The host runs only when a browser signed by its maker started it. This stops another
/// program on the Mac from starting the bundled host and asking it for logins.
/// Same-user code can still read the pairing secret file directly; SECURITY.md says so.
enum BrowserParent {
    /// Apple Developer team IDs of supported Chromium browsers.
    static let trustedTeams: [String: String] = [
        "EQHXZ8M8AV": "Google Chrome",
        "KL8N8XSYF4": "Brave",
        "UBF8T346G9": "Microsoft Edge",
        "S6N382Y83G": "Arc",
        "4XF3XNRN6Y": "Vivaldi",
        "A2P9LX4JPN": "Opera",
    ]

    /// Team ID of the parent process when it satisfies an Apple-anchored Developer ID (or Mac
    /// App Store) requirement for one of the trusted teams; nil otherwise. The team string the
    /// signature reports is never trusted on its own.
    static func parentTeam(pid: pid_t = getppid()) -> String? {
        var code: SecCode?
        let attributes = [kSecGuestAttributePid: NSNumber(value: pid)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code else { return nil }
        for team in trustedTeams.keys.sorted() {
            let text = "anchor apple generic and (certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists or certificate leaf[field.1.2.840.113635.100.6.1.9] exists) and certificate leaf[subject.OU] = \"\(team)\""
            var requirement: SecRequirement?
            guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement else { continue }
            if SecCodeCheckValidity(code, [], requirement) == errSecSuccess { return team }
        }
        return nil
    }

    static func isTrusted(team: String?) -> Bool {
        guard let team else { return false }
        return trustedTeams[team] != nil
    }

    /// Debug builds may skip the check for the headless Chrome for Testing run (unsigned).
    static var checkDisabledForTests: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["OPENPASSWORD_TEST_ANY_BROWSER"] == "1"
        #else
        return false
        #endif
    }
}
