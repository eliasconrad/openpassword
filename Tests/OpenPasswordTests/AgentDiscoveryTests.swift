import XCTest
@testable import OpenPassword

/// The Agents page scan: one entry per known agent, with no config contents leaking out.
final class AgentDiscoveryTests: XCTestCase {
    func testScanListsEveryKnownAgentOnce() {
        let ids = AgentDiscovery.known.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "agent ids must be unique")
        let scan = AgentDiscovery.scan()
        XCTAssertEqual(scan.compactMap { $0["id"] as? String }, ids)
        for entry in scan {
            XCTAssertNotNil(entry["installed"] as? Bool)
            XCTAssertNotNil(entry["connected"] as? Bool)
            let allowed: Set<String> = ["id", "name", "installed", "kind", "connected", "setup", "configHint", "location", "icon"]
            XCTAssertTrue(Set(entry.keys).isSubset(of: allowed), "scan must not return config contents: \(entry.keys)")
        }
    }

    func testBridgePathIsSet() {
        XCTAssertFalse(AgentDiscovery.bridgePath.isEmpty)
    }
}
