import CryptoKit
import Foundation

/// Client side of the signed and sealed `/browser/` channel to the OpenPassword app, shared by
/// the browser host and the macOS AutoFill extension.
///
/// - Request: signed (HMAC over time, one-time nonce, route, body hash); body AES-GCM sealed.
/// - Response: must carry a valid signature and open with the response key, or it is not
///   from OpenPassword and its body is never passed on.
/// - The pairing secret itself never travels.
public struct SignedChannel: Sendable {
    public struct Result: Sendable {
        public let status: Int
        public let body: Data
        public let refused: Bool
        public let error: String?
        public var headers: [String: String]
        public init(status: Int, body: Data, refused: Bool, error: String?, headers: [String: String] = [:]) {
            self.status = status; self.body = body; self.refused = refused; self.error = error; self.headers = headers
        }
    }

    public let baseURL: URL
    /// Extra request headers (for example the client kind).
    public let headers: [String: String]

    public init(baseURL: URL, headers: [String: String]) {
        self.baseURL = baseURL
        self.headers = headers
    }

    /// Loopback only; any path is removed.
    public static func loopbackBase(_ raw: String?) -> URL {
        let base = raw.flatMap(URL.init(string:)) ?? URL(string: "http://127.0.0.1:47820")!
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false) ?? URLComponents()
        if !["127.0.0.1", "localhost", "::1"].contains(components.host ?? "") { components.host = "127.0.0.1" }
        components.scheme = "http"
        components.path = ""
        return components.url ?? URL(string: "http://127.0.0.1:47820")!
    }

    public static func sign(secret: String, _ parts: String...) -> String { sign(secret: secret, parts) }

    static func sign(secret: String, _ parts: [String]) -> String {
        let message = (["op-browser-v2"] + parts).joined(separator: "|")
        let mac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: Data(secret.utf8)))
        return Data(mac).base64EncodedString()
    }

    static func hex(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// With a secret, signs and seals; without one (only `pair`), sends the body as is.
    public func post(route: String, body: Data, secret: String?, timeout: TimeInterval, session: URLSession = .init(configuration: .ephemeral)) -> Result {
        var request = URLRequest(url: baseURL.appendingPathComponent("browser").appendingPathComponent(route))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        var nonce = ""
        if let secret {
            var bytes = [UInt8](repeating: 0, count: 24)
            _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
            nonce = Data(bytes).base64EncodedString()
            let time = String(Date().timeIntervalSince1970)
            var sealedBody = Data()
            if !(body.isEmpty || body == Data("{}".utf8)) {
                let key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(secret.utf8)), info: Data("op-browser-v2-body".utf8), outputByteCount: 32)
                sealedBody = (try? AES.GCM.seal(body, using: key, authenticating: Data((route + "|" + nonce).utf8)).combined) ?? Data()
            }
            request.httpBody = sealedBody
            request.setValue(time, forHTTPHeaderField: "X-OP-Time")
            request.setValue(nonce, forHTTPHeaderField: "X-OP-Nonce")
            request.setValue(Self.sign(secret: secret, ["req", route, time, nonce, Self.hex(sealedBody)]), forHTTPHeaderField: "X-OP-Sig")
        } else {
            request.httpBody = body
        }
        let semaphore = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable { var value = Result(status: 0, body: Data(), refused: false, error: nil) }
        let box = Box()
        session.dataTask(with: request) { data, response, error in
            var headers: [String: String] = [:]
            for (key, value) in (response as? HTTPURLResponse)?.allHeaderFields ?? [:] {
                if let k = key as? String, let v = value as? String { headers[k.lowercased()] = v }
            }
            box.value = Result(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data ?? Data(),
                               refused: (error as? URLError)?.code == .cannotConnectToHost, error: error?.localizedDescription, headers: headers)
            semaphore.signal()
        }.resume()
        semaphore.wait()
        let result = box.value
        guard let secret, !result.refused, result.status != 0 else { return result }
        let expected = Self.sign(secret: secret, ["resp", nonce, String(result.status), Self.hex(result.body)])
        let respKey = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(secret.utf8)), info: Data("op-browser-v2-resp".utf8), outputByteCount: 32)
        guard let got = result.headers["x-op-rsig"], got == expected,
              let sealed = try? AES.GCM.SealedBox(combined: result.body),
              let plain = try? AES.GCM.open(sealed, using: respKey, authenticating: Data("resp|\(route)|\(nonce)|\(result.status)".utf8)) else {
            if result.status == 401 { return Result(status: 401, body: Data(#"{"ok":false,"code":"unpaired","error":"Not paired with OpenPassword."}"#.utf8), refused: false, error: nil) }
            return Result(status: 502, body: Data(#"{"ok":false,"code":"untrusted","error":"The program on the OpenPassword port is not OpenPassword."}"#.utf8), refused: false, error: nil)
        }
        return Result(status: result.status, body: plain, refused: false, error: nil, headers: result.headers)
    }
}
