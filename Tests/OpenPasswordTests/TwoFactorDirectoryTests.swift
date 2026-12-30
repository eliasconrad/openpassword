import XCTest
@testable import OpenPassword

/// Watchtower flags missing 2FA only on sites that offer one-time codes (2fa.directory).
final class TwoFactorDirectoryTests: XCTestCase {
    private func login(_ url: String, totp: String = "") -> Item {
        var item = Item(vaultID: UUID(), type: .login, title: url)
        item.urls = [url]
        item.password = "kT9#vQ2!mX7$pL4@wZ8"
        item.totpSecret = totp
        return item
    }

    func testBundledListLoads() {
        XCTAssertGreaterThan(TwoFactorDirectory.count, 1000)
    }

    func testSubdomainFindsParentAndMethods() throws {
        let site = try XCTUnwrap(TwoFactorDirectory.site(forHost: "www.github.com"))
        XCTAssertEqual(site.domain, "github.com")
        XCTAssertTrue(site.offersOneTimeCodes)
        XCTAssertTrue(site.documentation.hasPrefix("https://"))
    }

    func testPublicSuffixIsNeverMatched() {
        XCTAssertNil(TwoFactorDirectory.site(forHost: "co.uk"))
        XCTAssertNil(TwoFactorDirectory.site(forHost: "unknown-site-for-op-tests.example"))
    }

    func testOnlySitesWithOneTimeCodesAreFlagged() {
        let github = login("https://github.com/login")
        let unknown = login("https://unknown-site-for-op-tests.example")
        let covered = login("https://github.com", totp: "JBSWY3DPEHPK3PXP")
        let report = PasswordHealth.analyze(items: [github, unknown, covered])
        XCTAssertEqual(report.missing2FA, [github.id])
        XCTAssertNotNil(report.twoFactorGuides[github.id])
        XCTAssertLessThan(report.score, 100, "missing 2FA on a site that offers it lowers the score")
    }

    func testMissing2FAPenalty() {
        let facts = SecurityScore.SecretFacts(strength: .strong, reused: false, breached: false, unsecured: false, old: false, missing2FA: true)
        XCTAssertEqual(SecurityScore.points(facts), 90)
    }
}
