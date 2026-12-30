import Foundation

// openpassword-browser-host: Chrome native messaging host for the OpenPassword extension.
// Chrome starts it with the caller origin as argv[1] (chrome-extension://<id>/). Messages are
// handled concurrently so a passkey approval does not block autofill lookups.

let arguments = CommandLine.arguments
if arguments.contains("--help") || arguments.contains("-h") {
    print("""
    openpassword-browser-host - native messaging host for the OpenPassword browser extension

    Chrome, Arc, Brave, Edge and Chromium start this binary through
    NativeMessagingHosts/eu.eliasconrad.openpassword.json. Messages are
    4-byte little-endian length + UTF-8 JSON: {"id": "...", "type": "matches", "payload": {...}}.

    Environment: OPENPASSWORD_URL (default http://127.0.0.1:47820), OPENPASSWORD_DATA_DIR.
    """)
    exit(0)
}

if !BrowserParent.checkDisabledForTests {
    let team = BrowserParent.parentTeam()
    guard BrowserParent.isTrusted(team: team) else {
        FileHandle.standardError.write(Data("openpassword-browser-host: refused. Only a signed browser (Chrome, Brave, Edge, Arc, Vivaldi, Opera) may start this host.\n".utf8))
        exit(1)
    }
}

let origin = arguments.dropFirst().first { $0.hasPrefix("chrome-extension://") } ?? ""
// A browser always passes the caller origin; without one the host does not run.
guard !origin.isEmpty else {
    FileHandle.standardError.write(Data("openpassword-browser-host: no extension origin.\n".utf8))
    exit(1)
}
do {
    let extra = Set((ProcessInfo.processInfo.environment["OPENPASSWORD_EXTENSION_IDS"] ?? "").split(separator: ",").map { String($0) })
    guard BrowserHost.isAllowedOrigin(origin, extraIDs: extra) else {
        FileHandle.standardError.write(Data("openpassword-browser-host: extension \(origin) is not allowed.\n".utf8))
        exit(1)
    }
}

let host = BrowserHost(extensionOrigin: origin)
let outputLock = NSLock()
let workQueue = DispatchQueue(label: "eu.eliasconrad.openpassword.browser-host", attributes: .concurrent)
let inFlight = DispatchGroup()

func write(_ framed: Data) {
    outputLock.lock()
    FileHandle.standardOutput.write(framed)
    outputLock.unlock()
}

var buffer = Data()
let input = FileHandle.standardInput
readLoop: while true {
    let chunk = input.availableData
    if chunk.isEmpty { break } // Chrome closed the port.
    buffer.append(chunk)
    while true {
        switch NativeMessageFraming.next(from: &buffer) {
        case .needMore:
            continue readLoop
        case .tooLarge(let size):
            FileHandle.standardError.write(Data("openpassword-browser-host: message of \(size) bytes exceeds 1 MB.\n".utf8))
            write(host.encodeReply(host.errorReply(NSNull(), code: "too_large", message: "Message too large.")))
            break readLoop
        case .message(let message):
            inFlight.enter()
            workQueue.async {
                write(host.encodeReply(host.handle(message)))
                inFlight.leave()
            }
        }
    }
}
_ = inFlight.wait(timeout: .now() + 5)
exit(0)
