import Foundation
import CryptoKit
import OpenPasswordBridgeClient

/// Chrome native messaging framing: 4-byte little-endian length, then UTF-8 JSON.
/// Chrome allows at most 1 MB from host to browser; this host uses the same cap both ways.
enum NativeMessageFraming {
    static let maxMessageBytes = 1_048_576

    enum FramingError: Error, Equatable {
        case tooLarge(Int)
    }

    enum Next: Equatable {
        case message(Data)
        case needMore
        case tooLarge(Int)
    }

    static func frame(_ payload: Data) throws -> Data {
        guard payload.count <= maxMessageBytes else { throw FramingError.tooLarge(payload.count) }
        let length = UInt32(payload.count)
        var out = Data([UInt8(length & 0xff), UInt8((length >> 8) & 0xff), UInt8((length >> 16) & 0xff), UInt8((length >> 24) & 0xff)])
        out.append(payload)
        return out
    }

    /// Removes and returns the first complete message from `buffer`.
    static func next(from buffer: inout Data) -> Next {
        guard buffer.count >= 4 else { return .needMore }
        let bytes = [UInt8](buffer.prefix(4))
        let length = Int(bytes[0]) | Int(bytes[1]) << 8 | Int(bytes[2]) << 16 | Int(bytes[3]) << 24
        guard length <= maxMessageBytes else { return .tooLarge(length) }
        guard buffer.count >= 4 + length else { return .needMore }
        let start = buffer.startIndex + 4
        let message = Data(buffer[start..<(start + length)])
        buffer = Data(buffer[(start + length)...])
        return .message(message)
    }
}

/// Relays extension messages to the OpenPassword app at 127.0.0.1 `/browser/<route>`.
final class BrowserHost: @unchecked Sendable {
    static let allowedExtensionIDs: Set<String> = ["iemgdemcbododambidbpkaccobmfbdmf"]

    /// Message type -> (route, timeout in seconds). Passkey calls wait for the approval panel.
    static let routes: [String: (route: String, timeout: TimeInterval)] = [
        "status": ("status", 10), "unlock": ("unlock", 10), "open": ("open", 10), "lock": ("lock", 10),
        "matches": ("matches", 15), "search": ("search", 15), "fill": ("fill", 15), "copy": ("copy", 15),
        "save.check": ("save/check", 15), "save": ("save", 15), "generate": ("generate", 15),
        "wallet": ("wallet", 15), "fill.wallet": ("fill/wallet", 200),
        "passkey.create": ("passkey/create", 200), "passkey.get": ("passkey/get", 200),
    ]

    let baseURL: URL
    let dataDir: URL
    let extensionOrigin: String
    let bundleID: String
    private let session = URLSession(configuration: .ephemeral)
    private let launchLock = NSLock()
    private var lastLaunchAttempt: Date?

    init(environment: [String: String] = ProcessInfo.processInfo.environment, extensionOrigin: String) {
        // Only loopback endpoints; strip any path the variable carries (e.g. /mcp).
        baseURL = SignedChannel.loopbackBase(environment["OPENPASSWORD_URL"])
        if let custom = environment["OPENPASSWORD_DATA_DIR"], !custom.isEmpty {
            dataDir = URL(fileURLWithPath: custom, isDirectory: true)
        } else {
            dataDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                .appendingPathComponent("OpenPassword", isDirectory: true)
        }
        self.extensionOrigin = extensionOrigin
        bundleID = environment["OPENPASSWORD_BUNDLE_ID"] ?? "eu.eliasconrad.openpassword"
    }

    /// Chrome passes the caller origin as the first argument. Unknown extensions are refused.
    static func isAllowedOrigin(_ origin: String, extraIDs: Set<String> = []) -> Bool {
        guard origin.hasPrefix("chrome-extension://") else { return false }
        let id = origin.dropFirst("chrome-extension://".count).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return allowedExtensionIDs.union(extraIDs).contains(id)
    }

    var secretURL: URL { dataDir.appendingPathComponent("browser-pairing.secret") }

    func readSecret() -> String? {
        guard let data = try? Data(contentsOf: secretURL), let text = String(data: data, encoding: .utf8) else { return nil }
        let secret = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return secret.isEmpty ? nil : secret
    }

    struct HTTPResult {
        let status: Int
        let body: Data
        let refused: Bool
        let error: String?
        var headers: [String: String] = [:]
    }


    /// Signed and sealed request (see SignedChannel). Without a secret only for `pair`.
    func post(route: String, body: Data, secret: String?, timeout: TimeInterval) -> HTTPResult {
        let channel = SignedChannel(baseURL: baseURL, headers: ["User-Agent": "openpassword-browser-host", "X-OpenPassword-Extension": extensionOrigin])
        let r = channel.post(route: route, body: body, secret: secret, timeout: timeout, session: session)
        if secret != nil, r.status == 401, r.body == Data(#"{"ok":false,"code":"unpaired","error":"Not paired with OpenPassword."}"#.utf8) {
            return HTTPResult(status: 401, body: Data(#"{"ok":false,"code":"unpaired","error":"Turn on browser support in OpenPassword Settings > Browser."}"#.utf8), refused: false, error: nil)
        }
        return HTTPResult(status: r.status, body: r.body, refused: r.refused, error: r.error, headers: r.headers)
    }

    /// Starts OpenPassword in the menu bar (like openpassword-mcp) and waits for /health.
    func launchAppInBackground() -> Bool {
        launchLock.lock()
        defer { launchLock.unlock() }
        if let last = lastLaunchAttempt, Date().timeIntervalSince(last) < 15 { return healthy() }
        lastLaunchAttempt = Date()
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        var arguments = ["-g", "-b", bundleID]
        if let dir = ProcessInfo.processInfo.environment["OPENPASSWORD_DATA_DIR"], !dir.isEmpty {
            arguments += ["--env", "OPENPASSWORD_DATA_DIR=\(dir)"]
        }
        open.arguments = arguments + ["--args", "--background"]
        open.standardOutput = FileHandle.nullDevice
        open.standardError = FileHandle.nullDevice
        do { try open.run() } catch { return false }
        open.waitUntilExit()
        guard open.terminationStatus == 0 else { return false }
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            if healthy() { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    func healthy() -> Bool {
        var request = URLRequest(url: baseURL.appendingPathComponent("health"))
        request.timeoutInterval = 1
        let semaphore = DispatchSemaphore(value: 0)
        var ok = false
        session.dataTask(with: request) { _, response, _ in
            ok = (response as? HTTPURLResponse)?.statusCode == 200
            semaphore.signal()
        }.resume()
        semaphore.wait()
        return ok
    }

    func errorReply(_ id: Any, code: String, message: String) -> [String: Any] {
        ["id": id, "ok": false, "code": code, "error": message]
    }

    /// Handles one extension message and returns the reply object (always carries `id`).
    func handle(_ message: Data) -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: message) as? [String: Any] else {
            return errorReply(NSNull(), code: "parse", message: "Invalid JSON message.")
        }
        let id = object["id"] ?? NSNull()
        guard let type = object["type"] as? String, let target = Self.routes[type] else {
            return errorReply(id, code: "unknown", message: "Unknown message type.")
        }
        let payload = object["payload"] as? [String: Any] ?? [:]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return errorReply(id, code: "parse", message: "Invalid payload.")
        }
        var result = send(route: target.route, body: body, timeout: target.timeout)
        if result.refused, launchAppInBackground() {
            result = send(route: target.route, body: body, timeout: target.timeout)
        }
        if result.refused || result.status == 0 {
            return errorReply(id, code: "not_running", message: "OpenPassword is not running. Open the app and turn on browser support.")
        }
        guard var reply = try? JSONSerialization.jsonObject(with: result.body) as? [String: Any] else {
            return errorReply(id, code: "http", message: "Unexpected reply from OpenPassword (HTTP \(result.status)).")
        }
        reply["id"] = id
        if reply["ok"] == nil || result.status != 200 { reply["ok"] = result.status == 200 && (reply["ok"] as? Bool ?? true) }
        return reply
    }

    private func send(route: String, body: Data, timeout: TimeInterval) -> HTTPResult {
        var secret = readSecret()
        if secret == nil {
            // First connection: ask the app to create the pairing secret file (the user
            // approves it in the app), then read it. The secret is never sent over HTTP.
            let pair = post(route: "pair", body: Data("{}".utf8), secret: nil, timeout: 130)
            if pair.refused { return pair }
            secret = readSecret()
        }
        guard let secret else {
            return HTTPResult(status: 401, body: Data(#"{"ok":false,"code":"unpaired","error":"Turn on browser support in OpenPassword Settings > Browser."}"#.utf8), refused: false, error: nil)
        }
        return post(route: route, body: body, secret: secret, timeout: timeout)
    }

    /// Serializes a reply for stdout. Oversized replies become a small error.
    func encodeReply(_ reply: [String: Any]) -> Data {
        let data = (try? JSONSerialization.data(withJSONObject: reply, options: [.withoutEscapingSlashes])) ?? Data()
        if let framed = try? NativeMessageFraming.frame(data) { return framed }
        let fallback = errorReply(reply["id"] ?? NSNull(), code: "too_large", message: "Reply too large.")
        let small = (try? JSONSerialization.data(withJSONObject: fallback)) ?? Data("{}".utf8)
        return (try? NativeMessageFraming.frame(small)) ?? Data()
    }
}
