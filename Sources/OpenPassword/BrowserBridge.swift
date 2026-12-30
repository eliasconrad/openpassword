import AppKit
import CryptoKit
import Foundation

// Browser extension bridge (autofill, save, generator, passkeys).
//
// Path: extension -> native messaging host (`openpassword-browser-host`) -> HTTP on
// 127.0.0.1 `/browser/<route>` -> this file. The host authenticates with a pairing secret
// that the app writes 0600 into the data folder; the app keeps only its SHA-256.
// Secrets leave the app only for an item that matches the requesting frame's origin.

// MARK: - Domain matching

/// Registrable-domain logic for autofill and WebAuthn rpId checks.
///
/// Limit: this is not the full Public Suffix List. Single-label TLDs (`com`, `de`, `io`) and
/// the multi-part suffixes below are treated as public suffixes. A site under a private or
/// multi-part suffix that is not listed (for example `foo.kawasaki.jp`) gets a registrable
/// domain that is one label too short. Exact-host and subdomain matches are unaffected.
enum BrowserDomain {
    static let multiPartSuffixes: Set<String> = [
        // Country second-level domains
        "co.uk", "org.uk", "me.uk", "ltd.uk", "plc.uk", "net.uk", "ac.uk", "gov.uk", "nhs.uk", "sch.uk",
        "com.au", "net.au", "org.au", "edu.au", "gov.au", "asn.au", "id.au",
        "co.nz", "net.nz", "org.nz", "govt.nz", "ac.nz",
        "co.jp", "ne.jp", "or.jp", "ac.jp", "go.jp", "gr.jp",
        "co.kr", "or.kr", "ne.kr", "go.kr",
        "com.br", "net.br", "org.br", "gov.br",
        "com.cn", "net.cn", "org.cn", "gov.cn", "edu.cn",
        "com.hk", "org.hk", "com.tw", "org.tw", "com.sg", "edu.sg", "com.my", "com.ph", "com.vn",
        "co.in", "net.in", "org.in", "gov.in", "ac.in",
        "co.za", "org.za", "co.il", "org.il", "ac.il", "co.id", "or.id",
        "com.mx", "org.mx", "gob.mx", "com.ar", "gob.ar", "com.co", "com.pe", "com.tr", "gov.tr",
        "com.ua", "com.pl", "net.pl", "org.pl", "com.es", "org.es", "co.at", "or.at", "gv.at",
        "com.sa", "com.eg", "com.ng", "co.ke", "co.th", "in.th",
        // Private suffixes where every subdomain belongs to a different owner
        "github.io", "gitlab.io", "pages.dev", "workers.dev", "vercel.app", "netlify.app",
        "herokuapp.com", "appspot.com", "firebaseapp.com", "web.app", "cloudfront.net",
        "azurewebsites.net", "blogspot.com", "s3.amazonaws.com", "fly.dev", "onrender.com",
        "glitch.me", "repl.co", "ngrok.io", "ngrok-free.app", "myshopify.com", "wixsite.com",
        "duckdns.org", "dyndns.org", "no-ip.org", "translate.goog",
    ]

    static func normalizeHost(_ raw: String) -> String {
        var host = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        while host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("[") && host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        return host
    }

    static func isIPAddress(_ host: String) -> Bool {
        if host.contains(":") { return true } // IPv6
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { part in
            guard !part.isEmpty, part.count <= 3, part.allSatisfy(\.isNumber), let value = Int(part) else { return false }
            return value <= 255
        }
    }

    /// True for hosts that are a public suffix themselves ("com", "co.uk", "github.io").
    static func isPublicSuffix(_ rawHost: String) -> Bool {
        let host = normalizeHost(rawHost)
        if host.isEmpty { return true }
        if isIPAddress(host) || host == "localhost" { return false }
        if !host.contains(".") { return true }
        return multiPartSuffixes.contains(host)
    }

    /// The registrable domain (eTLD+1), or nil for IPs, single-label hosts and public suffixes.
    static func registrableDomain(_ rawHost: String) -> String? {
        let host = normalizeHost(rawHost)
        guard !host.isEmpty, !isIPAddress(host), host.contains(".") else { return nil }
        let labels = host.split(separator: ".").map(String.init)
        guard labels.allSatisfy({ !$0.isEmpty }) else { return nil }
        // Longest listed suffix wins (s3.amazonaws.com before amazonaws.com).
        for length in stride(from: min(3, labels.count), through: 2, by: -1) {
            let suffix = labels.suffix(length).joined(separator: ".")
            if multiPartSuffixes.contains(suffix) {
                guard labels.count > length else { return nil }
                return labels.suffix(length + 1).joined(separator: ".")
            }
        }
        return labels.suffix(2).joined(separator: ".")
    }

    enum MatchLevel: Int, Comparable {
        case none = 0
        /// Same registrable domain, different host (accounts.google.com for mail.google.com).
        case sameSite = 1
        /// The page is a subdomain of the saved host (www.github.com for github.com).
        case subdomain = 2
        case exact = 3

        static func < (lhs: MatchLevel, rhs: MatchLevel) -> Bool { lhs.rawValue < rhs.rawValue }

        var label: String {
            switch self {
            case .none: return "none"
            case .sameSite: return "site"
            case .subdomain: return "subdomain"
            case .exact: return "exact"
            }
        }
    }

    /// Parses a saved item URL. Values without a scheme ("github.com/login") are https.
    static func parseItemURL(_ raw: String) -> URLComponents? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let text = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let components = URLComponents(string: text), let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let host = components.host, !host.isEmpty else { return nil }
        return components
    }

    static func isLoopback(_ host: String) -> Bool {
        host == "localhost" || host == "127.0.0.1" || host == "::1" || host.hasSuffix(".localhost")
    }

    /// How a page URL matches one saved item URL.
    static func match(page: URL, itemURL: String) -> MatchLevel {
        guard let pageScheme = page.scheme?.lowercased(), pageScheme == "https" || pageScheme == "http",
              let pageHostRaw = page.host, let item = parseItemURL(itemURL), let itemHostRaw = item.host else { return .none }
        let pageHost = normalizeHost(pageHostRaw)
        let itemHost = normalizeHost(itemHostRaw)
        guard !pageHost.isEmpty, !itemHost.isEmpty else { return .none }
        // Never fill a credential saved for https into a plain-http page (downgrade).
        if item.scheme?.lowercased() == "https", pageScheme == "http", !isLoopback(pageHost) { return .none }
        // A port in the saved URL must match exactly (local development servers).
        if let itemPort = item.port {
            let pagePort = page.port ?? (pageScheme == "https" ? 443 : 80)
            if itemPort != pagePort { return .none }
        }
        if pageHost == itemHost { return .exact }
        if isIPAddress(pageHost) || isIPAddress(itemHost) { return .none }
        if pageHost.hasSuffix("." + itemHost), !isPublicSuffix(itemHost) { return .subdomain }
        if let pageSite = registrableDomain(pageHost), let itemSite = registrableDomain(itemHost), pageSite == itemSite {
            return .sameSite
        }
        return .none
    }

    static func bestMatch(page: URL, item: Item) -> MatchLevel {
        item.urls.map { match(page: page, itemURL: $0) }.max() ?? .none
    }

    /// WebAuthn rpId check: https origin (or http://localhost), rpId equal to the origin host or a
    /// registrable suffix of it, never a public suffix.
    static func isValidRPID(_ rawRPID: String, origin: URL) -> Bool {
        guard let scheme = origin.scheme?.lowercased(), let rawHost = origin.host else { return false }
        let host = normalizeHost(rawHost)
        let rpID = normalizeHost(rawRPID)
        guard !rpID.isEmpty, !host.isEmpty else { return false }
        if scheme != "https" {
            guard scheme == "http", isLoopback(host) else { return false }
        }
        if rpID == host { return !isPublicSuffix(rpID) || isLoopback(rpID) }
        guard !isIPAddress(host), !isIPAddress(rpID) else { return false }
        guard host.hasSuffix("." + rpID) else { return false }
        return !isPublicSuffix(rpID)
    }
}

// MARK: - WebAuthn authenticator (ES256, attestation "none")

enum WebAuthnError: Error, Equatable {
    case invalidKey
}

enum WebAuthn {
    /// OpenPassword's fixed AAGUID (random, generated once for this project).
    static let aaguid = Data([0x6f, 0x70, 0x77, 0x64, 0x2e, 0x9b, 0x4c, 0x1e, 0xa3, 0x5d, 0x0b, 0x7e, 0x52, 0xc8, 0x11, 0x47])
    static let coseAlgES256 = -7

    enum Flag {
        static let userPresent: UInt8 = 0x01
        static let userVerified: UInt8 = 0x04
        static let attestedCredentialData: UInt8 = 0x40
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func base64URLDecode(_ text: String) -> Data? {
        var value = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        value = value.replacingOccurrences(of: "=", with: "")
        guard value.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "+" || $0 == "/" }) else { return nil }
        while value.count % 4 != 0 { value += "=" }
        return Data(base64Encoded: value)
    }

    static func rpIDHash(_ rpID: String) -> Data {
        Data(SHA256.hash(data: Data(rpID.utf8)))
    }

    // Minimal CBOR (RFC 8949) for the shapes WebAuthn needs.
    static func cborHead(major: UInt8, _ value: Int) -> Data {
        let m = major << 5
        switch value {
        case 0..<24: return Data([m | UInt8(value)])
        case 24..<256: return Data([m | 24, UInt8(value)])
        case 256..<65_536: return Data([m | 25, UInt8(value >> 8), UInt8(value & 0xff)])
        default:
            return Data([m | 26, UInt8((value >> 24) & 0xff), UInt8((value >> 16) & 0xff), UInt8((value >> 8) & 0xff), UInt8(value & 0xff)])
        }
    }

    static func cborInt(_ value: Int) -> Data {
        value >= 0 ? cborHead(major: 0, value) : cborHead(major: 1, -1 - value)
    }

    static func cborBytes(_ data: Data) -> Data { cborHead(major: 2, data.count) + data }
    static func cborText(_ text: String) -> Data { cborHead(major: 3, Data(text.utf8).count) + Data(text.utf8) }

    /// COSE_Key for an EC2 P-256 ES256 key, CTAP2 canonical key order (1, 3, -1, -2, -3).
    static func coseKey(_ publicKey: P256.Signing.PublicKey) -> Data {
        let point = publicKey.x963Representation // 0x04 || X || Y
        let x = point.subdata(in: 1..<33)
        let y = point.subdata(in: 33..<65)
        var out = cborHead(major: 5, 5)
        out += cborInt(1) + cborInt(2)            // kty: EC2
        out += cborInt(3) + cborInt(coseAlgES256)   // alg: ES256
        out += cborInt(-1) + cborInt(1)           // crv: P-256
        out += cborInt(-2) + cborBytes(x)
        out += cborInt(-3) + cborBytes(y)
        return out
    }

    static func bigEndian32(_ value: Int) -> Data {
        let v = UInt32(truncatingIfNeeded: value)
        return Data([UInt8((v >> 24) & 0xff), UInt8((v >> 16) & 0xff), UInt8((v >> 8) & 0xff), UInt8(v & 0xff)])
    }

    /// authenticatorData = rpIdHash(32) || flags(1) || signCount(4, big-endian) || [attestedCredentialData]
    static func authenticatorData(rpID: String, flags: UInt8, signCount: Int, credentialID: Data? = nil, publicKey: P256.Signing.PublicKey? = nil) -> Data {
        var data = rpIDHash(rpID)
        var allFlags = flags
        if credentialID != nil, publicKey != nil { allFlags |= Flag.attestedCredentialData }
        data.append(allFlags)
        data += bigEndian32(signCount)
        if let credentialID, let publicKey {
            data += aaguid
            data += Data([UInt8((credentialID.count >> 8) & 0xff), UInt8(credentialID.count & 0xff)])
            data += credentialID
            data += coseKey(publicKey)
        }
        return data
    }

    /// attestationObject with fmt "none" in CTAP2 canonical key order (fmt, attStmt, authData).
    static func attestationObjectNone(authData: Data) -> Data {
        var out = cborHead(major: 5, 3)
        out += cborText("fmt") + cborText("none")
        out += cborText("attStmt") + cborHead(major: 5, 0)
        out += cborText("authData") + cborBytes(authData)
        return out
    }

    struct Registration {
        let passkey: StoredPasskey
        let credentialID: Data
        let authenticatorData: Data
        let attestationObject: Data
        /// SubjectPublicKeyInfo DER, as `AuthenticatorAttestationResponse.getPublicKey()` returns.
        let publicKeySPKI: Data
    }

    /// Creates a new ES256 credential. `userVerified` sets UV (only after the user approved).
    static func register(rpID: String, rpName: String, userHandle: String, userName: String, userDisplayName: String, userVerified: Bool) -> Registration {
        let privateKey = P256.Signing.PrivateKey()
        var idBytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, idBytes.count, &idBytes)
        let credentialID = Data(idBytes)
        let flags = Flag.userPresent | (userVerified ? Flag.userVerified : 0)
        let authData = authenticatorData(rpID: rpID, flags: flags, signCount: 0, credentialID: credentialID, publicKey: privateKey.publicKey)
        let passkey = StoredPasskey(
            rpID: rpID, rpName: rpName, userName: userName, userDisplayName: userDisplayName,
            userHandle: userHandle, credentialID: base64URL(credentialID),
            privateKey: privateKey.rawRepresentation.base64EncodedString(), signCount: 0
        )
        return Registration(
            passkey: passkey, credentialID: credentialID, authenticatorData: authData,
            attestationObject: attestationObjectNone(authData: authData), publicKeySPKI: privateKey.publicKey.derRepresentation
        )
    }

    struct Assertion {
        let authenticatorData: Data
        /// DER ECDSA signature over authenticatorData || clientDataHash.
        let signature: Data
        let signCount: Int
    }

    /// Signs an assertion and increments the stored sign count.
    static func assert(passkey: inout StoredPasskey, clientDataHash: Data, userVerified: Bool) throws -> Assertion {
        guard let raw = Data(base64Encoded: passkey.privateKey), let key = try? P256.Signing.PrivateKey(rawRepresentation: raw) else {
            throw WebAuthnError.invalidKey
        }
        let nextCount = passkey.signCount + 1
        let flags = Flag.userPresent | (userVerified ? Flag.userVerified : 0)
        let authData = authenticatorData(rpID: passkey.rpID, flags: flags, signCount: nextCount)
        let signature = try key.signature(for: authData + clientDataHash)
        passkey.signCount = nextCount
        passkey.lastUsedAt = Date()
        return Assertion(authenticatorData: authData, signature: signature.derRepresentation, signCount: nextCount)
    }
}

// MARK: - Pairing and status files

enum BrowserPairing {
    static let secretFileName = "browser-pairing.secret"
    static let hashFileName = "browser-pairing.sha256"
    static let statusFileName = "browser-status.json"
    /// The extension ID that follows from the fixed `key` in Extension/chromium/manifest.json.
    static let extensionID = "iemgdemcbododambidbpkaccobmfbdmf"
    static let hostName = "eu.eliasconrad.openpassword"

    static func secretURL(_ dir: URL) -> URL { dir.appendingPathComponent(secretFileName) }
    static func hashURL(_ dir: URL) -> URL { dir.appendingPathComponent(hashFileName) }
    static func statusURL(_ dir: URL) -> URL { dir.appendingPathComponent(statusFileName) }

    /// The approved pairing lives in the Keychain item of the app, not in a file: another
    /// program cannot write it without a Keychain prompt, so it cannot fake an approval.
    static func forget(_ dir: URL) {
        try? FileManager.default.removeItem(at: secretURL(dir))
        try? FileManager.default.removeItem(at: hashURL(dir))
    }

    /// HMAC-SHA256 over the parts, keyed by the pairing secret (base64).
    static func sign(secret: String, _ parts: String...) -> String {
        let message = (["op-browser-v2"] + parts).joined(separator: "|")
        let mac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: Data(secret.utf8)))
        return Data(mac).base64EncodedString()
    }

    static func bodyKey(secret: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(secret.utf8)), info: Data("op-browser-v2-body".utf8), outputByteCount: 32)
    }

    /// Empty data stays empty; anything else must be an AES-GCM box bound to route and nonce.
    static func openBody(_ data: Data, secret: String, route: String, nonce: String) -> Data? {
        if data.isEmpty { return Data() }
        guard let box = try? AES.GCM.SealedBox(combined: data) else { return nil }
        return try? AES.GCM.open(box, using: bodyKey(secret: secret), authenticating: Data((route + "|" + nonce).utf8))
    }

    static func responseKey(secret: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(secret.utf8)), info: Data("op-browser-v2-resp".utf8), outputByteCount: 32)
    }

    static func sealResponse(_ data: Data, secret: String, route: String, nonce: String, status: Int) -> Data {
        let aad = Data("resp|\(route)|\(nonce)|\(status)".utf8)
        return (try? AES.GCM.seal(data, using: responseKey(secret: secret), authenticating: aad).combined) ?? Data()
    }

    static func openResponse(_ data: Data, secret: String, route: String, nonce: String, status: Int) -> Data? {
        guard let box = try? AES.GCM.SealedBox(combined: data) else { return nil }
        return try? AES.GCM.open(box, using: responseKey(secret: secret), authenticating: Data("resp|\(route)|\(nonce)|\(status)".utf8))
    }

    static func sealBody(_ data: Data, secret: String, route: String, nonce: String) -> Data {
        guard !data.isEmpty, let box = try? AES.GCM.seal(data, using: bodyKey(secret: secret), authenticating: Data((route + "|" + nonce).utf8)) else { return Data() }
        return box.combined ?? Data()
    }

    static func readSecret(_ dir: URL) -> String? {
        guard let data = try? Data(contentsOf: secretURL(dir)), let text = String(data: data, encoding: .utf8) else { return nil }
        let secret = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return secret.hasPrefix("opb_") ? secret : nil
    }

    /// Hash of the secret file, or nil when there is none.
    static func secretFileHash(_ dir: URL) -> String? {
        guard let data = try? Data(contentsOf: secretURL(dir)), let text = String(data: data, encoding: .utf8) else { return nil }
        let secret = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return secret.hasPrefix("opb_") ? VaultCrypto.sha256Hex(secret) : nil
    }

    static func writePrivate(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Create with 0600 before the secret is written, then replace atomically.
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")
        guard fm.createFile(atPath: temp.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let handle = try FileHandle(forWritingTo: temp)
        try handle.write(contentsOf: data)
        try handle.close()
        if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
        try fm.moveItem(at: temp, to: url)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// Writes a new pairing secret for the host and returns its hash. The approval record
    /// (the hash) is kept in the encrypted vault, never in a file another program could write.
    static func createSecret(_ dir: URL) throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw CocoaError(.fileWriteUnknown) }
        let secret = "opb_" + WebAuthn.base64URL(Data(bytes))
        try? FileManager.default.removeItem(at: hashURL(dir))
        try writePrivate(Data(secret.utf8), to: secretURL(dir))
        return VaultCrypto.sha256Hex(secret)
    }

    static func readStatus(_ dir: URL) -> [String: Any] {
        guard let data = try? Data(contentsOf: statusURL(dir)),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object
    }

    static func recordSeen(_ dir: URL, extensionOrigin: String) {
        var status = readStatus(dir)
        let now = Date().timeIntervalSince1970
        if let last = status["lastSeenAt"] as? Double, now - last < 30, (status["extensionOrigin"] as? String) == extensionOrigin { return }
        status["lastSeenAt"] = now
        status["extensionOrigin"] = extensionOrigin
        if let data = try? JSONSerialization.data(withJSONObject: status, options: [.sortedKeys]) {
            try? writePrivate(data, to: statusURL(dir))
        }
    }
}

// MARK: - Native messaging host manifests

enum BrowserHostInstaller {
    struct Browser {
        let id: String
        let name: String
        /// Folder under ~/Library/Application Support that proves the browser is installed.
        let profileDir: String
        /// NativeMessagingHosts folder under ~/Library/Application Support.
        let hostsDir: String
    }

    static let browsers: [Browser] = [
        Browser(id: "chrome", name: "Google Chrome", profileDir: "Google/Chrome", hostsDir: "Google/Chrome/NativeMessagingHosts"),
        Browser(id: "arc", name: "Arc", profileDir: "Arc", hostsDir: "Arc/User Data/NativeMessagingHosts"),
        Browser(id: "brave", name: "Brave", profileDir: "BraveSoftware/Brave-Browser", hostsDir: "BraveSoftware/Brave-Browser/NativeMessagingHosts"),
        Browser(id: "edge", name: "Microsoft Edge", profileDir: "Microsoft Edge", hostsDir: "Microsoft Edge/NativeMessagingHosts"),
        Browser(id: "chromium", name: "Chromium", profileDir: "Chromium", hostsDir: "Chromium/NativeMessagingHosts"),
    ]

    /// ~/Library/Application Support, or a test root (debug builds only).
    static var supportRoot: URL {
        #if DEBUG
        if let root = ProcessInfo.processInfo.environment["OPENPASSWORD_NATIVE_HOSTS_ROOT"], !root.isEmpty {
            return URL(fileURLWithPath: root, isDirectory: true)
        }
        #endif
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
    }

    /// The host binary: Contents/Helpers in the .app, or next to the debug executable.
    static var hostBinaryURL: URL? {
        let fm = FileManager.default
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/openpassword-browser-host")
        if fm.isExecutableFile(atPath: bundled.path) { return bundled }
        if let exe = Bundle.main.executableURL {
            let sibling = exe.deletingLastPathComponent().appendingPathComponent("OpenPasswordBrowserHost")
            if fm.isExecutableFile(atPath: sibling.path) { return sibling }
        }
        return nil
    }

    static func manifest(hostPath: String) -> [String: Any] {
        [
            "name": BrowserPairing.hostName,
            "description": "OpenPassword browser extension host",
            "path": hostPath,
            "type": "stdio",
            "allowed_origins": ["chrome-extension://\(BrowserPairing.extensionID)/"],
        ]
    }

    static func manifestURL(_ browser: Browser) -> URL {
        supportRoot.appendingPathComponent(browser.hostsDir, isDirectory: true).appendingPathComponent("\(BrowserPairing.hostName).json")
    }

    static func status() -> [[String: Any]] {
        let fm = FileManager.default
        let hostPath = hostBinaryURL?.path
        return browsers.map { browser in
            let detected = fm.fileExists(atPath: supportRoot.appendingPathComponent(browser.profileDir).path)
            var installed = false
            var current = false
            if let data = try? Data(contentsOf: manifestURL(browser)),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                installed = true
                let path = object["path"] as? String ?? ""
                current = fm.isExecutableFile(atPath: path) && (hostPath == nil || path == hostPath)
            }
            return ["id": browser.id, "name": browser.name, "detected": detected, "installed": installed, "current": current]
        }
    }

    /// Writes the manifest for every detected browser. Returns the browser IDs written.
    static func install() throws -> [String] {
        guard let hostURL = hostBinaryURL else {
            throw NSError(domain: "OpenPassword", code: 2, userInfo: [NSLocalizedDescriptionKey: "The browser host binary is missing from this build."])
        }
        let fm = FileManager.default
        let data = try JSONSerialization.data(withJSONObject: manifest(hostPath: hostURL.path), options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        var written: [String] = []
        for browser in browsers where fm.fileExists(atPath: supportRoot.appendingPathComponent(browser.profileDir).path) {
            let url = manifestURL(browser)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            written.append(browser.id)
        }
        return written
    }
}

// MARK: - HTTP routes

extension VaultStore {
    static let browserActor = "Browser extension"

    /// The approved pairing hash: from the unlocked vault, or kept in memory since the last lock.
    var approvedBrowserPairingHash: String? { state?.browserPairingHash ?? lockedBrowserPairingHash }

    var browserPaired: Bool {
        guard let approved = approvedBrowserPairingHash, let file = BrowserPairing.secretFileHash(dataDir) else { return false }
        return VaultCrypto.constantTimeEquals(approved, file)
    }

    /// Approved pairing: a new secret for the host, its hash in the encrypted vault.
    func approveBrowserPairing() throws {
        guard isUnlocked else { throw CocoaError(.userCancelled) }
        let hash = try BrowserPairing.createSecret(dataDir)
        state?.browserPairingHash = hash
        lockedBrowserPairingHash = hash
        persist()
    }

    private func browserJSON(_ object: [String: Any], status: Int = 200) -> AgentHTTPResponse {
        AgentHTTPResponse.json(status: status, object: object)
    }

    private func browserFail(_ code: String, _ message: String, status: Int = 200) -> AgentHTTPResponse {
        browserJSON(["ok": false, "code": code, "error": message], status: status)
    }

    func handleBrowserRequest(_ request: AgentHTTPRequest, path: String) async -> AgentHTTPResponse {
        guard request.method == "POST" else { return browserFail("method", "Use POST.", status: 405) }
        let route = String(path.dropFirst("/browser/".count))
        if route == "pair" {
            // Writes the secret file for the host to read. The secret is never sent over HTTP.
            // A first pairing needs the user's approval in the app (Touch ID or password), so
            // a local program cannot turn on browser access by itself.
            if browserPaired { return browserJSON(["ok": true]) }
            guard isUnlocked else { return browserFail("locked", "Unlock OpenPassword, then connect the browser again.", status: 423) }
            do {
                let outcome = await requestAgentApproval(ApprovalSpec(
                    kind: "browser-pair", token: browserApprovalToken, tool: "browser_pair",
                    itemTitle: "Browser extension", vaultName: "",
                    reason: "A browser wants to connect to OpenPassword for autofill.",
                    riskText: "Approve only if you just installed the OpenPassword extension.",
                    requiresBiometric: true, detail: "The browser can then fill logins on the websites they are saved for."))
                guard outcome.approved else {
                    addAudit(.settingsChanged, title: "Refused browser pairing", actor: Self.browserActor, actorKind: "browser", outcome: "denied", tool: "browser_pair")
                    persist()
                    return browserFail("cancelled", "The user did not approve the browser connection.", status: 403)
                }
                try approveBrowserPairing()
                addAudit(.settingsChanged, title: "Paired browser extension", actor: Self.browserActor, actorKind: "browser", outcome: "allowed", tool: "browser_pair")
                persist()
                startAgentServerIfNeeded()
                return browserJSON(["ok": true])
            } catch {
                return browserFail("pair", "Could not create the browser pairing secret.", status: 500)
            }
        }
        // Every request is signed with the pairing secret; the secret itself never travels.
        // A program that only took the port learns nothing and cannot answer convincingly,
        // because every response is signed too.
        // Two clients use this channel: the browser host (secret in the data folder) and the
        // macOS AutoFill extension (its own secret in the app group folder). Each has its own
        // approval and its own routes.
        let isAutoFill = request.headers["x-op-client"] == "autofill"
        if isAutoFill, !AutoFillPairing.isBundled { return browserFail("unpaired", "AutoFill is not part of this build.", status: 401) }
        guard let secret = isAutoFill ? AutoFillPairing.readSecret(dataDir: dataDir) : BrowserPairing.readSecret(dataDir),
              let time = request.headers["x-op-time"].flatMap(Double.init),
              let nonce = request.headers["x-op-nonce"], nonce.count >= 16, nonce.count <= 128,
              let signature = request.headers["x-op-sig"],
              abs(Date().timeIntervalSince1970 - time) < 30,
              VaultCrypto.constantTimeEquals(signature, BrowserPairing.sign(secret: secret, "req", route, request.headers["x-op-time"] ?? "", nonce, VaultCrypto.sha256Hex(data: request.body))) else {
            return browserFail("unpaired", "The browser host is not paired with OpenPassword.", status: 401)
        }
        let now = Date()
        browserSeenNonces = browserSeenNonces.filter { now.timeIntervalSince($0.value) < 60 }
        guard browserSeenNonces[nonce] == nil else { return browserFail("replay", "This request was already used.", status: 401) }
        browserSeenNonces[nonce] = now
        // Responses are sealed (they carry passwords and codes) and signed, bound to this
        // request's nonce, route and status.
        func signed(_ response: AgentHTTPResponse) -> AgentHTTPResponse {
            let sealed = BrowserPairing.sealResponse(response.body, secret: secret, route: route, nonce: nonce, status: response.status)
            var headers = response.headers
            headers["Content-Type"] = "application/octet-stream"
            headers["X-OP-RSig"] = BrowserPairing.sign(secret: secret, "resp", nonce, String(response.status), VaultCrypto.sha256Hex(data: sealed))
            return AgentHTTPResponse(status: response.status, headers: headers, body: sealed)
        }
        let fileHash = VaultCrypto.sha256Hex(secret)
        guard let approved = isAutoFill ? approvedAutoFillPairingHash : approvedBrowserPairingHash else {
            // Cold start: not unlocked since the app started, so the approval record is still
            // encrypted. Only routes that release nothing answer. After the first unlock, no
            // record means not paired.
            if !hasUnlockedSinceLaunch, ["status", "unlock", "open"].contains(route) {
                if route != "status", now.timeIntervalSince(lastBrowserWindowOpen) > 10 {
                    lastBrowserWindowOpen = now
                    AppLifecycle.shared.showMainWindow()
                }
                return signed(browserJSON(["ok": true, "unlocked": false]))
            }
            return browserFail("unpaired", "The browser host is not paired with OpenPassword.", status: 401)
        }
        guard VaultCrypto.constantTimeEquals(fileHash, approved) else {
            return browserFail("unpaired", "The browser host is not paired with OpenPassword.", status: 401)
        }
        if !isAutoFill {
            let extensionOrigin = request.headers["x-openpassword-extension"] ?? ""
            BrowserPairing.recordSeen(dataDir, extensionOrigin: extensionOrigin)
        }
        // Bodies are sealed (AES-GCM, key from the pairing secret), so a program that took
        // the port cannot read a saved password or the visited address.
        guard let plain = BrowserPairing.openBody(request.body, secret: secret, route: route, nonce: nonce),
              let body = (plain.isEmpty ? [:] : try? JSONSerialization.jsonObject(with: plain)) as? [String: Any] else {
            return browserFail("parse", "Invalid request body.", status: 400)
        }
        if isAutoFill { return signed(browserJSON(autoFillRoute(route, body: body))) }
        // AutoFill routes answer only the AutoFill extension.
        if route.hasPrefix("autofill/") { return signed(browserFail("unknown", "Unknown route.")) }
        return signed(browserJSON(await browserRoute(route, body: body)))
    }

    /// Route handler, also called directly by tests.
    func browserRoute(_ route: String, body: [String: Any]) async -> [String: Any] {
        switch route {
        case "status":
            return ["ok": true, "unlocked": isUnlocked, "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"]
        case "unlock", "open":
            AppLifecycle.shared.showMainWindow()
            return ["ok": true, "unlocked": isUnlocked]
        case "lock":
            if isUnlocked { lock(reason: "Locked from the browser extension") }
            return ["ok": true, "unlocked": false]
        default:
            break
        }
        if route.hasPrefix("passkey/") { return await browserPasskeyRoute(route, body: body) }
        guard isUnlocked, state != nil else { return lockedResult() }
        touch()
        switch route {
        case "matches": return browserMatches(body)
        case "search": return browserSearch(body)
        case "fill": return browserFill(body)
        case "copy": return browserCopy(body)
        case "save/check": return browserSaveCheck(body)
        case "save": return browserSave(body)
        case "generate": return browserGenerate(body)
        case "wallet": return browserWallet(body)
        case "fill/wallet": return await browserFillWallet(body)
        default: return ["ok": false, "code": "unknown", "error": "Unknown route."]
        }
    }

    private func lockedResult() -> [String: Any] {
        ["ok": false, "code": "locked", "error": "OpenPassword is locked."]
    }

    private func pageURL(_ body: [String: Any], key: String = "url") -> URL? {
        guard let raw = body[key] as? String, let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", url.host != nil else { return nil }
        return url
    }

    private var browserLogins: [Item] { activeItems.filter { $0.type == .login } }

    private func browserMeta(_ item: Item, match: BrowserDomain.MatchLevel?) -> [String: Any] {
        var meta: [String: Any] = [
            "id": item.id.uuidString,
            "title": item.title,
            "username": item.username,
            "url": item.primaryURL,
            "hasPassword": !item.password.isEmpty,
            "hasTOTP": !item.totpSecret.isEmpty,
            "passkeys": item.passkeys?.count ?? 0,
            "vault": vaultName(item.vaultID),
        ]
        if let match { meta["match"] = match.label }
        return meta
    }

    /// Logins for the page, best match first. Metadata only.
    func browserMatchingItems(for page: URL) -> [(Item, BrowserDomain.MatchLevel)] {
        browserLogins
            .map { ($0, BrowserDomain.bestMatch(page: page, item: $0)) }
            .filter { $0.1 >= .subdomain }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.title.localizedCaseInsensitiveCompare(rhs.0.title) == .orderedAscending
            }
    }

    private func browserMatches(_ body: [String: Any]) -> [String: Any] {
        guard let page = pageURL(body) else { return ["ok": false, "code": "url", "error": "Invalid page URL."] }
        let items = browserMatchingItems(for: page).prefix(50).map { browserMeta($0.0, match: $0.1) }
        return ["ok": true, "items": Array(items)]
    }

    private func browserSearch(_ body: [String: Any]) -> [String: Any] {
        let query = (body["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let page = pageURL(body)
        let results = browserLogins.filter { item in
            guard !query.isEmpty else { return true }
            return item.title.lowercased().contains(query) || item.username.lowercased().contains(query)
                || item.urls.contains { $0.lowercased().contains(query) }
        }
        .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        .prefix(50)
        .map { item in browserMeta(item, match: page.map { BrowserDomain.bestMatch(page: $0, item: item) }) }
        return ["ok": true, "items": Array(results)]
    }

    /// Returns secrets only for an item whose URL matches the requesting frame's URL.
    private func browserFill(_ body: [String: Any]) -> [String: Any] {
        guard let page = pageURL(body) else { return ["ok": false, "code": "url", "error": "Invalid page URL."] }
        guard let raw = body["itemId"] as? String, let id = UUID(uuidString: raw), let item = item(id: id), !item.isDeleted, item.type == .login else {
            return ["ok": false, "code": "item", "error": "Item not found."]
        }
        let level = BrowserDomain.bestMatch(page: page, item: item)
        guard level >= .subdomain else {
            addAudit(.browserFill, title: "Refused browser fill on another site", detail: "\(item.title) · \(page.host ?? "")",
                     actor: Self.browserActor, actorKind: "browser", outcome: "denied", tool: "browser_fill", vaultID: item.vaultID, itemID: item.id)
            persist()
            return ["ok": false, "code": "domain", "error": "This login is not saved for this website."]
        }
        if let paused = browserSecretRateGate(item: item, tool: "browser_fill") { return paused }
        let requested = (body["fields"] as? [String]).map(Set.init) ?? ["username", "password"]
        var result: [String: Any] = ["ok": true, "match": level.label]
        var fields: [String] = []
        if requested.contains("username"), !item.username.isEmpty { result["username"] = item.username; fields.append("username") }
        if requested.contains("password"), !item.password.isEmpty { result["password"] = item.password; fields.append("password") }
        if requested.contains("totp"), !item.totpSecret.isEmpty,
           let code = TOTP.code(secret: item.totpSecret, digits: item.totpDigits, period: item.totpPeriod, algorithm: item.totpAlgorithm) {
            result["totp"] = code
            fields.append("totp")
        }
        let tool = fields == ["totp"] ? "browser_fill_totp" : "browser_fill"
        addAudit(.browserFill, title: fields.contains("password") ? "Filled password in browser" : "Filled \(fields.joined(separator: ", ")) in browser",
                 detail: "\(item.title) · \(page.host ?? "")", actor: Self.browserActor, actorKind: "browser", outcome: "allowed",
                 tool: tool, clientName: "Chromium extension", fields: fields, vaultID: item.vaultID, itemID: item.id)
        recordRecent(item.id)
        persist()
        notifyChange()
        return result
    }

    /// Cards and identities, metadata only (card shows its last four digits). They are not
    /// bound to a website, so they are listed only for secure pages.
    private func browserWallet(_ body: [String: Any]) -> [String: Any] {
        guard let page = pageURL(body) else { return ["ok": false, "code": "url", "error": "Invalid page URL."] }
        let kind = body["kind"] as? String ?? "card"
        if let refusal = walletRefusal(page: page, top: pageURL(body, key: "topUrl"), identity: kind == "identity") { return refusal }
        let wanted: ItemType = kind == "identity" ? .identity : .creditCard
        let items = activeItems.filter { $0.type == wanted }
            .sorted { $0.updatedAt > $1.updatedAt }.prefix(20)
        let list: [[String: Any]] = items.map { item in
            if wanted == .creditCard {
                let digits = item.cardNumber.filter(\.isNumber)
                return ["id": item.id.uuidString, "title": item.title, "subtitle": digits.count >= 4 ? "•••• " + String(digits.suffix(4)) : "", "kind": "card"]
            }
            return ["id": item.id.uuidString, "title": item.title, "subtitle": item.fullName.isEmpty ? item.email : item.fullName, "kind": "identity"]
        }
        return ["ok": true, "items": list]
    }

    /// Cards and addresses: the frame and the tab's page must both be secure. An address is
    /// filled only into a frame of the same site as the page (no third-party frames).
    private func walletRefusal(page: URL, top: URL?, identity: Bool) -> [String: Any]? {
        let insecure: [String: Any] = ["ok": false, "code": "insecure", "error": "OpenPassword fills cards and addresses only on secure (https) pages."]
        guard Self.isSecurePage(page) else { return insecure }
        guard let top else { return ["ok": false, "code": "url", "error": "Invalid page URL."] }
        guard Self.isSecurePage(top) else { return insecure }
        if identity {
            // Fail closed: the same host, or one a subdomain of the other where the parent is
            // not a public suffix. No guess from the last two labels.
            let frameHost = (page.host ?? "").lowercased(), topHost = (top.host ?? "").lowercased()
            let related = !frameHost.isEmpty && (frameHost == topHost
                || (frameHost.hasSuffix("." + topHost) && topHost.contains(".") && !BrowserDomain.isPublicSuffix(topHost))
                || (topHost.hasSuffix("." + frameHost) && frameHost.contains(".") && !BrowserDomain.isPublicSuffix(frameHost)))
            guard related else {
                return ["ok": false, "code": "frame", "error": "OpenPassword does not fill addresses into frames from another website."]
            }
        }
        return nil
    }

    static func isSecurePage(_ page: URL) -> Bool {
        let scheme = page.scheme?.lowercased()
        return scheme == "https" || (scheme == "http" && BrowserDomain.isLoopback(page.host ?? ""))
    }

    /// Card fill asks for Touch ID or the master password first; identity fill does not.
    private func browserFillWallet(_ body: [String: Any]) async -> [String: Any] {
        guard let page = pageURL(body) else { return ["ok": false, "code": "url", "error": "Invalid page URL."] }
        let top = pageURL(body, key: "topUrl")
        guard let raw = body["itemId"] as? String, let id = UUID(uuidString: raw), let item = item(id: id), !item.isDeleted,
              item.type == .creditCard || item.type == .identity, activeItems.contains(where: { $0.id == item.id }) else {
            return ["ok": false, "code": "item", "error": "Item not found."]
        }
        if let refusal = walletRefusal(page: page, top: top, identity: item.type == .identity) { return refusal }
        if let paused = browserSecretRateGate(item: item, tool: "browser_fill_wallet") { return paused }
        let host = page.host ?? ""
        let topHost = top?.host ?? host
        if item.type == .creditCard {
            let outcome = await requestAgentApproval(ApprovalSpec(
                kind: "card-fill", token: browserApprovalToken, tool: "browser_fill_card",
                itemTitle: item.title, vaultName: "",
                reason: topHost == host ? "\(host) wants your card details." : "\(host), shown inside \(topHost), wants your card details.",
                riskText: topHost == host ? "Approve only if you are paying on this website now."
                    : "The card goes to \(host), not to \(topHost). Approve only if \(host) is the payment provider you expect.",
                requiresBiometric: true, options: [], ruleName: "",
                detail: topHost == host ? "Website: \(page.absoluteString)" : "Receives the card: \(page.absoluteString)\nPage you are on: \(top?.absoluteString ?? "")"))
            guard outcome.approved, let fresh = self.item(id: id), !fresh.isDeleted else {
                if isUnlocked {
                    addAudit(.browserFill, title: "Card fill cancelled", detail: topHost == host ? "\(item.title) · \(host)" : "\(item.title) · \(host) in \(topHost)", actor: Self.browserActor, actorKind: "browser", outcome: "denied", tool: "browser_fill_card", vaultID: item.vaultID, itemID: item.id)
                    persist()
                }
                return ["ok": false, "code": "cancelled", "error": "The card was not filled."]
            }
            let (month, year) = Self.expiryParts(fresh.cardExpiry)
            addAudit(.browserFill, title: "Filled card in browser", detail: topHost == host ? "\(fresh.title) · \(host)" : "\(fresh.title) · \(host) in \(topHost)", actor: Self.browserActor, actorKind: "browser", outcome: "allowed",
                     tool: "browser_fill_card", clientName: "Chromium extension", fields: ["cardholder", "cardNumber", "cardExpiry", "cardCVV"], vaultID: fresh.vaultID, itemID: fresh.id)
            recordRecent(fresh.id)
            persist()
            notifyChange()
            return ["ok": true, "card": ["name": fresh.cardholder, "number": fresh.cardNumber.filter(\.isNumber), "expMonth": month, "expYear": year,
                                         "expiry": fresh.cardExpiry, "cvc": fresh.cardCVV]]
        }
        let parts = item.fullName.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        addAudit(.browserFill, title: "Filled address in browser", detail: "\(item.title) · \(host)", actor: Self.browserActor, actorKind: "browser", outcome: "allowed",
                 tool: "browser_fill_identity", clientName: "Chromium extension", fields: ["fullName", "email", "phone", "address"], vaultID: item.vaultID, itemID: item.id)
        recordRecent(item.id)
        persist()
        notifyChange()
        return ["ok": true, "identity": ["name": item.fullName, "given": parts.first ?? "", "family": parts.dropFirst().joined(separator: " "),
                                         "email": item.email, "phone": item.phone, "address": item.address]]
    }

    /// "MM/YY", "MM/YYYY", "MM-YY" or "MMYY" -> ("MM", "YYYY").
    static func expiryParts(_ raw: String) -> (String, String) {
        let digits = raw.split(whereSeparator: { !$0.isNumber }).map(String.init)
        var month = "", year = ""
        if digits.count >= 2 { month = digits[0]; year = digits[1] }
        else if let only = digits.first, only.count == 4 || only.count == 6 { month = String(only.prefix(2)); year = String(only.dropFirst(2)) }
        if month.count == 1 { month = "0" + month }
        if year.count == 2 { year = "20" + year }
        return (month, year)
    }

    func recordRecent(_ id: UUID) {
        var recent = state?.recentItemIDs ?? []
        recent.removeAll { $0 == id }
        recent.insert(id, at: 0)
        state?.recentItemIDs = Array(recent.prefix(20))
    }

    /// Copies a field to the Mac clipboard from the popup. The value never enters the extension.
    private func browserCopy(_ body: [String: Any]) -> [String: Any] {
        guard let raw = body["itemId"] as? String, let id = UUID(uuidString: raw), let item = item(id: id), !item.isDeleted else {
            return ["ok": false, "code": "item", "error": "Item not found."]
        }
        let field = body["field"] as? String ?? "password"
        let value: String
        switch field {
        case "username": value = item.username
        case "password": value = item.password
        case "totp": value = TOTP.code(secret: item.totpSecret, digits: item.totpDigits, period: item.totpPeriod, algorithm: item.totpAlgorithm) ?? ""
        default: return ["ok": false, "code": "field", "error": "Unknown field."]
        }
        guard !value.isEmpty else { return ["ok": false, "code": "empty", "error": "This field is empty."] }
        if field != "username", let paused = browserSecretRateGate(item: item, tool: "browser_copy") { return paused }
        copySecret(value, label: field == "totp" ? "one-time code (browser)" : "\(field) (browser)", item: item)
        return ["ok": true]
    }

    private func sameUsername(_ lhs: String, _ rhs: String) -> Bool {
        lhs.trimmingCharacters(in: .whitespaces).lowercased() == rhs.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// Tells the extension whether a submitted login is new, changed, or already saved.
    func browserSaveCheck(_ body: [String: Any]) -> [String: Any] {
        guard let page = pageURL(body) else { return ["ok": false, "code": "url", "error": "Invalid page URL."] }
        let username = body["username"] as? String ?? ""
        let password = body["password"] as? String ?? ""
        guard !password.isEmpty else { return ["ok": true, "action": "none"] }
        let matches = browserMatchingItems(for: page)
        if let existing = matches.first(where: { sameUsername($0.0.username, username) })?.0
            ?? (username.isEmpty && matches.count == 1 ? matches.first?.0 : nil) {
            if existing.password == password { return ["ok": true, "action": "none", "itemId": existing.id.uuidString] }
            return ["ok": true, "action": "update", "itemId": existing.id.uuidString, "title": existing.title]
        }
        return ["ok": true, "action": "save", "title": BrowserDomain.registrableDomain(page.host ?? "") ?? (page.host ?? "Login")]
    }

    func browserSave(_ body: [String: Any]) -> [String: Any] {
        guard let page = pageURL(body), let host = page.host else { return ["ok": false, "code": "url", "error": "Invalid page URL."] }
        let username = (body["username"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let password = body["password"] as? String ?? ""
        guard !password.isEmpty, password.count <= 4096, username.count <= 512 else { return ["ok": false, "code": "value", "error": "Nothing to save."] }
        guard var current = state else { return lockedResult() }
        let now = Date()
        if let raw = body["itemId"] as? String, let id = UUID(uuidString: raw) {
            guard let index = current.items.firstIndex(where: { $0.id == id }), !current.items[index].isDeleted,
                  BrowserDomain.bestMatch(page: page, item: current.items[index]) >= .subdomain else {
                return ["ok": false, "code": "domain", "error": "This login is not saved for this website."]
            }
            var item = current.items[index]
            if item.password != password {
                if !item.password.isEmpty { item.passwordHistory.append(PasswordHistoryEntry(password: item.password, changedAt: now)) }
                item.password = password
            }
            if item.username.isEmpty, !username.isEmpty { item.username = username }
            item.updatedAt = now
            item.updatedBy = "browser"
            item.version += 1
            current.items[index] = item
            state = current
            addAudit(.browserSave, title: "Updated password from browser", detail: "\(item.title) · \(host)", actor: Self.browserActor,
                     actorKind: "browser", tool: "browser_save", clientName: "Chromium extension", fields: ["password"], vaultID: item.vaultID, itemID: item.id)
            persist()
            notifyChange()
            return ["ok": true, "itemId": item.id.uuidString, "updated": true]
        }
        guard let vaultID = current.vaults.first?.id else { return ["ok": false, "code": "vault", "error": "No vault to save into."] }
        let scheme = page.scheme?.lowercased() ?? "https"
        var origin = "\(scheme)://\(host)"
        if let port = page.port { origin += ":\(port)" }
        let site = BrowserDomain.registrableDomain(host) ?? host
        let title = (body["title"] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : String($0.prefix(200)) } ?? site
        var item = Item(vaultID: vaultID, type: .login, title: title)
        item.username = username
        item.password = password
        item.urls = [origin]
        item.createdBy = "browser"
        item.updatedBy = "browser"
        item.createdAt = now
        item.updatedAt = now
        current.items.append(item)
        state = current
        addAudit(.browserSave, title: "Saved login from browser", detail: "\(title) · \(host)", actor: Self.browserActor,
                 actorKind: "browser", tool: "browser_save", clientName: "Chromium extension", fields: ["username", "password"], vaultID: vaultID, itemID: item.id)
        persist()
        notifyChange()
        return ["ok": true, "itemId": item.id.uuidString, "created": true]
    }

    private func browserGenerate(_ body: [String: Any]) -> [String: Any] {
        let length = min(64, max(12, (body["length"] as? Int) ?? 20))
        let generated = OnePasswordGenerator.generate(options: ["mode": "random", "length": length, "digits": true, "symbols": true])
        guard let value = generated["value"] as? String, !value.isEmpty else { return ["ok": false, "code": "generate", "error": "Could not generate a password."] }
        recordGenerated(value, kind: "browser")
        return ["ok": true, "password": value]
    }

    // MARK: Passkeys

    static let browserFillLimit = 30

    /// Every route that releases a secret counts against one limit. Many releases in a short
    /// time look like a program reading the vault, so they pause.
    func browserSecretRateGate(item: Item, tool: String) -> [String: Any]? {
        let now = Date()
        browserFillTimes = browserFillTimes.filter { now.timeIntervalSince($0) < 600 }
        if browserFillTimes.count >= Self.browserFillLimit {
            addAudit(.browserFill, title: "Paused browser fills", detail: "More than \(Self.browserFillLimit) secrets in 10 minutes",
                     actor: Self.browserActor, actorKind: "browser", outcome: "denied", tool: tool, vaultID: item.vaultID, itemID: item.id)
            persist()
            showToast("Browser fills paused for a few minutes", symbol: "hand.raised.fill")
            return ["ok": false, "code": "rate", "error": "Too many fills in a short time. Try again in a few minutes."]
        }
        browserFillTimes.append(now)
        return nil
    }

    private var browserApprovalToken: AgentToken {
        AgentToken(id: UUID(uuidString: "00000000-0000-4000-8000-0000000b0a5e")!, name: Self.browserActor, prefix: "browser", secretHash: "")
    }

    /// Passkey requests wait up to 60 seconds for the user to unlock (the window is shown).
    private func waitForUnlock() async -> Bool {
        if isUnlocked { return true }
        AppLifecycle.shared.showMainWindow()
        let deadline = Date().addingTimeInterval(60)
        while !isUnlocked, Date() < deadline {
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        return isUnlocked
    }

    private func browserPasskeyRoute(_ route: String, body: [String: Any]) async -> [String: Any] {
        guard let originRaw = body["origin"] as? String, let origin = URL(string: originRaw), origin.host != nil else {
            return ["ok": false, "code": "origin", "error": "Invalid origin."]
        }
        let rpID = BrowserDomain.normalizeHost(body["rpId"] as? String ?? origin.host ?? "")
        guard BrowserDomain.isValidRPID(rpID, origin: origin) else {
            return ["ok": false, "code": "SecurityError", "error": "The relying party ID is not valid for this origin."]
        }
        switch route {
        case "passkey/create": return await browserPasskeyCreate(body, origin: origin, rpID: rpID)
        case "passkey/get": return await browserPasskeyGet(body, origin: origin, rpID: rpID)
        default: return ["ok": false, "code": "unknown", "error": "Unknown route."]
        }
    }

    private func allPasskeys(rpID: String) -> [(itemIndex: Int, keyIndex: Int, passkey: StoredPasskey)] {
        guard let items = state?.items else { return [] }
        var found: [(Int, Int, StoredPasskey)] = []
        for (i, item) in items.enumerated() where !item.isDeleted {
            for (k, key) in (item.passkeys ?? []).enumerated() where key.rpID == rpID { found.append((i, k, key)) }
        }
        return found
    }

    func browserPasskeyCreate(_ body: [String: Any], origin: URL, rpID: String) async -> [String: Any] {
        let algs = body["algorithms"] as? [Int] ?? [WebAuthn.coseAlgES256]
        guard algs.contains(WebAuthn.coseAlgES256) else { return ["ok": false, "code": "unsupported", "error": "Only ES256 is supported."] }
        guard let userHandle = body["userId"] as? String, let handleBytes = WebAuthn.base64URLDecode(userHandle), !handleBytes.isEmpty, handleBytes.count <= 64 else {
            return ["ok": false, "code": "TypeError", "error": "Invalid user ID."]
        }
        guard await waitForUnlock(), state != nil else { return lockedResult() }
        let userName = String((body["userName"] as? String ?? "").prefix(256))
        let displayName = String((body["userDisplayName"] as? String ?? "").prefix(256))
        let rpName = String((body["rpName"] as? String ?? rpID).prefix(256))
        let exclude = Set(body["excludeCredentials"] as? [String] ?? [])
        if !exclude.isEmpty, allPasskeys(rpID: rpID).contains(where: { exclude.contains($0.passkey.credentialID) }) {
            return ["ok": false, "code": "InvalidStateError", "error": "A passkey for this account is already saved in OpenPassword."]
        }
        let outcome = await requestAgentApproval(ApprovalSpec(
            kind: "passkey-create", token: browserApprovalToken, tool: "browser_passkey_create",
            itemTitle: userName.isEmpty ? rpID : "\(userName) · \(rpID)", vaultName: vaults.first?.name ?? "",
            reason: "\(origin.host ?? rpID) wants to create a passkey.", riskText: "The private key stays in your vault. Only the website's origin can use it.",
            requiresBiometric: true, options: [], ruleName: "", detail: "Website: \(origin.absoluteString)\nRelying party: \(rpID)"
        ))
        guard outcome.approved, var current = state else {
            if isUnlocked {
                addAudit(.passkeyCreated, title: "Passkey creation cancelled", detail: rpID, actor: Self.browserActor, actorKind: "browser", outcome: "denied", tool: "browser_passkey_create")
                persist()
            }
            return ["ok": false, "code": "cancelled", "error": "The user cancelled in OpenPassword."]
        }
        let registration = WebAuthn.register(rpID: rpID, rpName: rpName, userHandle: WebAuthn.base64URL(handleBytes), userName: userName, userDisplayName: displayName, userVerified: true)
        let now = Date()
        let page = URL(string: "https://\(rpID)")!
        let index: Int
        if let existing = current.items.firstIndex(where: { !$0.isDeleted && $0.type == .login && sameUsername($0.username, userName) && BrowserDomain.bestMatch(page: page, item: $0) >= .subdomain && !userName.isEmpty }) {
            index = existing
        } else {
            guard let vaultID = current.vaults.first?.id else { return ["ok": false, "code": "vault", "error": "No vault to save into."] }
            var item = Item(vaultID: vaultID, type: .login, title: rpName.isEmpty ? rpID : rpName)
            item.username = userName
            item.urls = ["https://\(rpID)"]
            item.createdBy = "browser"
            item.createdAt = now
            current.items.append(item)
            index = current.items.count - 1
        }
        var item = current.items[index]
        var keys = item.passkeys ?? []
        keys.append(registration.passkey)
        item.passkeys = keys
        item.updatedAt = now
        item.updatedBy = "browser"
        item.version += 1
        current.items[index] = item
        state = current
        addAudit(.passkeyCreated, title: "Saved passkey from browser", detail: "\(item.title) · \(rpID)", actor: Self.browserActor, actorKind: "browser",
                 tool: "browser_passkey_create", clientName: "Chromium extension", fields: ["passkey"], vaultID: item.vaultID, itemID: item.id)
        persist()
        notifyChange()
        return [
            "ok": true,
            "credentialId": WebAuthn.base64URL(registration.credentialID),
            "attestationObject": WebAuthn.base64URL(registration.attestationObject),
            "authenticatorData": WebAuthn.base64URL(registration.authenticatorData),
            "publicKey": WebAuthn.base64URL(registration.publicKeySPKI),
            "publicKeyAlgorithm": WebAuthn.coseAlgES256,
            "transports": ["internal", "hybrid"],
        ]
    }

    func browserPasskeyGet(_ body: [String: Any], origin: URL, rpID: String) async -> [String: Any] {
        guard let hashText = body["clientDataHash"] as? String, let clientDataHash = WebAuthn.base64URLDecode(hashText), clientDataHash.count == 32 else {
            return ["ok": false, "code": "TypeError", "error": "Invalid client data hash."]
        }
        // Without an unlocked vault there is nothing to look up; let the browser handle it.
        guard isUnlocked || body["waitForUnlock"] as? Bool == true else { return ["ok": true, "found": false, "locked": true] }
        guard await waitForUnlock() else { return ["ok": true, "found": false, "locked": true] }
        let allow = Set(body["allowCredentials"] as? [String] ?? [])
        var candidates = allPasskeys(rpID: rpID)
        if !allow.isEmpty { candidates = candidates.filter { allow.contains($0.passkey.credentialID) } }
        guard !candidates.isEmpty else { return ["ok": true, "found": false] }
        // Several passkeys for one site: use the most recently used one (no chooser yet).
        let chosen = candidates.max { ($0.passkey.lastUsedAt ?? $0.passkey.createdAt) < ($1.passkey.lastUsedAt ?? $1.passkey.createdAt) }!
        let itemTitle = state?.items[chosen.itemIndex].title ?? rpID
        let outcome = await requestAgentApproval(ApprovalSpec(
            kind: "passkey-use", token: browserApprovalToken, tool: "browser_passkey_get",
            itemTitle: chosen.passkey.userName.isEmpty ? itemTitle : "\(chosen.passkey.userName) · \(rpID)", vaultName: "",
            reason: "\(origin.host ?? rpID) asks you to sign in with a passkey.", riskText: "",
            requiresBiometric: true, options: [], ruleName: "", detail: "Website: \(origin.absoluteString)\nRelying party: \(rpID)"
        ))
        guard outcome.approved, var current = state, chosen.itemIndex < current.items.count,
              var keys = current.items[chosen.itemIndex].passkeys, chosen.keyIndex < keys.count,
              keys[chosen.keyIndex].credentialID == chosen.passkey.credentialID else {
            if isUnlocked {
                addAudit(.passkeyUsed, title: "Passkey sign-in cancelled", detail: rpID, actor: Self.browserActor, actorKind: "browser", outcome: "denied", tool: "browser_passkey_get")
                persist()
            }
            return ["ok": false, "code": "cancelled", "error": "The user cancelled in OpenPassword."]
        }
        var key = keys[chosen.keyIndex]
        let assertion: WebAuthn.Assertion
        do {
            assertion = try WebAuthn.assert(passkey: &key, clientDataHash: clientDataHash, userVerified: true)
        } catch {
            return ["ok": false, "code": "key", "error": "The stored passkey is damaged."]
        }
        keys[chosen.keyIndex] = key
        var item = current.items[chosen.itemIndex]
        item.passkeys = keys
        current.items[chosen.itemIndex] = item
        state = current
        addAudit(.passkeyUsed, title: "Signed in with passkey", detail: "\(item.title) · \(rpID)", actor: Self.browserActor, actorKind: "browser",
                 tool: "browser_passkey_get", clientName: "Chromium extension", fields: ["passkey"], vaultID: item.vaultID, itemID: item.id)
        recordRecent(item.id)
        persist()
        notifyChange()
        return [
            "ok": true,
            "found": true,
            "credentialId": key.credentialID,
            "authenticatorData": WebAuthn.base64URL(assertion.authenticatorData),
            "signature": WebAuthn.base64URL(assertion.signature),
            "userHandle": key.userHandle,
        ]
    }

    // MARK: Settings page

    func browserSettingsStatus() -> [String: Any] {
        let status = BrowserPairing.readStatus(dataDir)
        var result: [String: Any] = [
            "paired": browserPaired,
            "extensionID": BrowserPairing.extensionID,
            "hostAvailable": BrowserHostInstaller.hostBinaryURL != nil,
            "hostPath": BrowserHostInstaller.hostBinaryURL?.path ?? "",
            "browsers": BrowserHostInstaller.status(),
            "serverRunning": serverRunning,
        ]
        if let seen = status["lastSeenAt"] as? Double {
            result["lastSeenAt"] = seen * 1000
        }
        return result
    }

    func installBrowserSupport() -> [String: Any] {
        do {
            if !browserPaired { try approveBrowserPairing() }
            let written = try BrowserHostInstaller.install()
            startAgentServerIfNeeded()
            addAudit(.settingsChanged, title: "Installed browser support", detail: written.isEmpty ? "No supported browser found" : written.joined(separator: ", "))
            persist()
            return ["ok": true, "installed": written, "browser": browserSettingsStatus()]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }
}
