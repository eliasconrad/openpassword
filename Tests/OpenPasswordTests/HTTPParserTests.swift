import XCTest
@testable import OpenPassword

final class HTTPParserTests: XCTestCase {
    private func raw(_ length: String, body: String = "{}") -> Data {
        Data("POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: \(length)\r\n\r\n\(body)".utf8)
    }

    func testValidRequestParses() {
        let request = AgentConnectionReader.parse(raw("2"))
        XCTAssertEqual(request?.method, "POST")
        XCTAssertEqual(request?.path, "/mcp")
        XCTAssertEqual(request?.body, Data("{}".utf8))
        XCTAssertFalse(AgentConnectionReader.hasInvalidLength(raw("2")))
    }

    func testNegativeOrMalformedLengthIsRejectedWithoutCrash() {
        for bad in ["-5", "abc", "+2", "999999999999999999999", "300000", ""] {
            XCTAssertTrue(AgentConnectionReader.hasInvalidLength(raw(bad)), bad)
            XCTAssertNil(AgentConnectionReader.parse(raw(bad)), bad)
        }
    }

    func testIncompleteBodyWaits() {
        XCTAssertNil(AgentConnectionReader.parse(raw("10", body: "{}")))
        XCTAssertFalse(AgentConnectionReader.hasInvalidLength(raw("10", body: "{}")))
    }
}
