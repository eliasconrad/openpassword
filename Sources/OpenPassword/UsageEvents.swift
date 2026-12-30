import Foundation

/// Local product-usage event log, modelled on the OpenCode Console funnel events
/// (`data-funnel="area:action"`). Every UI action and page view, plus a few app events,
/// is appended as one JSON line to `events.jsonl` in the data folder.
///
/// The log holds event names only: never item titles, field values, URLs or search text.
/// Names must match `nameAllowed`, so free text cannot be smuggled in. Nothing leaves the Mac.
final class UsageEvents {
    struct Summary {
        var total: Int
        var lastSevenDays: Int
        var top: [(name: String, count: Int)]
        var firstAt: Date?
    }

    static let maxLines = 20_000
    static let keepLinesAfterTrim = 10_000

    let fileURL: URL
    private let settingsURL: URL
    private(set) var enabled: Bool
    private var lineCount: Int?

    init(directory: URL) {
        fileURL = directory.appendingPathComponent("events.jsonl")
        settingsURL = directory.appendingPathComponent("usage-settings.json")
        if let data = try? Data(contentsOf: settingsURL),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let value = object["enabled"] as? Bool {
            enabled = value
        } else {
            enabled = true
        }
    }

    /// Lowercase `area:action` style names, 1 to 64 characters.
    static func nameAllowed(_ name: String) -> Bool {
        guard (1...64).contains(name.count) else { return false }
        return name.unicodeScalars.allSatisfy { scalar in
            switch scalar {
            case "a"..."z", "0"..."9", ":", "-", "_", ".": return true
            default: return false
            }
        }
    }

    func setEnabled(_ value: Bool) {
        if value == enabled { return }
        if !value { record("usage:disabled", source: "app", force: true) }
        enabled = value
        writeSettings()
        if value { record("usage:enabled", source: "app") }
    }

    @discardableResult
    func record(_ name: String, page: String? = nil, source: String = "ui", at date: Date = Date(), force: Bool = false) -> Bool {
        guard enabled || force else { return false }
        let name = name.lowercased()
        guard Self.nameAllowed(name) else { return false }
        var line: [String: Any] = ["ts": Self.formatter.string(from: date), "name": name, "source": source == "app" ? "app" : "ui"]
        if let page = page?.lowercased(), Self.nameAllowed(page) { line["page"] = page }
        guard var data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) else { return false }
        data.append(0x0A)
        append(data)
        return true
    }

    func summary(now: Date = Date()) -> Summary {
        let weekAgo = now.addingTimeInterval(-7 * 86_400)
        var total = 0, recent = 0
        var counts: [String: Int] = [:]
        var first: Date?
        for event in readEvents() {
            total += 1
            if first == nil { first = event.date }
            if event.date >= weekAgo {
                recent += 1
                counts[event.name, default: 0] += 1
            }
        }
        let top = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(10).map { (name: $0.key, count: $0.value) }
        return Summary(total: total, lastSevenDays: recent, top: Array(top), firstAt: first)
    }

    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
        lineCount = 0
    }

    // MARK: private

    private static let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private func readEvents() -> [(name: String, date: Date)] {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        var events: [(name: String, date: Date)] = []
        for line in text.split(separator: "\n") {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let name = object["name"] as? String,
                  let ts = object["ts"] as? String,
                  let date = Self.formatter.date(from: ts) else { continue }
            events.append((name, date))
        }
        return events
    }

    private func append(_ data: Data) {
        let manager = FileManager.default
        try? manager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if !manager.fileExists(atPath: fileURL.path) {
            manager.createFile(atPath: fileURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
            lineCount = 0
        }
        guard let handle = try? FileHandle(forWritingTo: fileURL) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
        if lineCount == nil { lineCount = countLines() } else { lineCount! += 1 }
        if let count = lineCount, count > Self.maxLines { trim() }
    }

    private func countLines() -> Int {
        guard let data = try? Data(contentsOf: fileURL) else { return 0 }
        return data.reduce(0) { $1 == 0x0A ? $0 + 1 : $0 }
    }

    private func trim() {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        let kept = text.split(separator: "\n").suffix(Self.keepLinesAfterTrim)
        let output = kept.joined(separator: "\n") + "\n"
        try? Data(output.utf8).write(to: fileURL, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        lineCount = kept.count
    }

    private func writeSettings() {
        guard let data = try? JSONSerialization.data(withJSONObject: ["enabled": enabled]) else { return }
        try? FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? data.write(to: settingsURL, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: settingsURL.path)
    }
}
