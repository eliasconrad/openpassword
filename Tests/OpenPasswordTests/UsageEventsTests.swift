import XCTest
@testable import OpenPassword

final class UsageEventsTests: XCTestCase {
    private var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("op-usage-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    func testOnlyEventNamesAreAcceptedNeverFreeText() {
        let events = UsageEvents(directory: dir)
        XCTAssertTrue(events.record("items:copy-password", page: "items"))
        XCTAssertFalse(events.record("hunter2 my password"))
        XCTAssertFalse(events.record("https://bank.example"))
        XCTAssertFalse(events.record(String(repeating: "a", count: 65)))
        XCTAssertFalse(events.record(""))
        let text = (try? String(contentsOf: events.fileURL, encoding: .utf8)) ?? ""
        XCTAssertEqual(text.split(separator: "\n").count, 1)
        XCTAssertFalse(text.contains("hunter2"))
        let mode = (try? FileManager.default.attributesOfItem(atPath: events.fileURL.path)[.posixPermissions] as? Int) ?? 0
        XCTAssertEqual(mode, 0o600)
    }

    func testSummaryCountsAndDisableStopsRecording() {
        let events = UsageEvents(directory: dir)
        for _ in 0..<3 { events.record("home:nav") }
        events.record("view:settings-privacy")
        events.record("old:event", at: Date().addingTimeInterval(-10 * 86_400))
        var summary = events.summary()
        XCTAssertEqual(summary.total, 5)
        XCTAssertEqual(summary.lastSevenDays, 4)
        XCTAssertEqual(summary.top.first?.name, "home:nav")
        XCTAssertEqual(summary.top.first?.count, 3)

        events.setEnabled(false)
        XCTAssertFalse(events.record("home:nav"))
        // The setting survives a restart.
        XCTAssertFalse(UsageEvents(directory: dir).enabled)
        summary = events.summary()
        XCTAssertEqual(summary.total, 6, "only the usage:disabled marker is added")

        events.clear()
        XCTAssertEqual(events.summary().total, 0)
    }

    func testLogIsTrimmedToTheNewestEvents() {
        let events = UsageEvents(directory: dir)
        for i in 0...UsageEvents.maxLines { events.record(i == UsageEvents.maxLines ? "last:event" : "bulk:event") }
        let summary = events.summary()
        XCTAssertEqual(summary.total, UsageEvents.keepLinesAfterTrim)
        XCTAssertTrue(summary.top.contains { $0.name == "last:event" })
    }
}
