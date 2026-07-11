import XCTest
@testable import Spot2fish

/// Pins the bundled path-configuration fallback that AppDelegate force-unwraps
/// at launch: it must exist, parse, and agree with the server rules on the
/// presentation decisions the shell depends on.
final class PathConfigurationTests: XCTestCase {
    private func loadRules() throws -> [[String: Any]] {
        let url = try XCTUnwrap(
            Bundle.main.url(forResource: "path-configuration", withExtension: "json"),
            "bundled path-configuration.json is missing — AppDelegate will crash at launch"
        )
        let json = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        )
        return try XCTUnwrap(json["rules"] as? [[String: Any]])
    }

    private func rule(containingPattern pattern: String, in rules: [[String: Any]]) -> [String: Any]? {
        rules.first { ($0["patterns"] as? [String])?.contains(pattern) == true }
    }

    func testSpotFormPresentsAsModal() throws {
        let rules = try loadRules()

        let modalRule = try XCTUnwrap(rule(containingPattern: "/spots/new$", in: rules))
        let properties = try XCTUnwrap(modalRule["properties"] as? [String: Any])
        XCTAssertEqual(properties["context"] as? String, "modal")
    }

    func testSignInReplacesTheRootSoSignOutClearsTheStack() throws {
        let rules = try loadRules()

        let signInRule = try XCTUnwrap(rule(containingPattern: "^/users/sign_in$", in: rules))
        let properties = try XCTUnwrap(signInRule["properties"] as? [String: Any])
        XCTAssertEqual(properties["presentation"] as? String, "replace_root")
    }

    func testEveryRuleHasPatternsAndProperties() throws {
        let rules = try loadRules()

        XCTAssertFalse(rules.isEmpty)
        for rule in rules {
            XCTAssertNotNil(rule["patterns"] as? [String])
            XCTAssertNotNil(rule["properties"] as? [String: Any])
        }
    }

    func testPublicSpotsMapDisablesPullToRefreshSoMapDragWins() throws {
        let rules = try loadRules()

        let mapRule = try XCTUnwrap(rule(containingPattern: "^/fishing-spots/map$", in: rules))
        let properties = try XCTUnwrap(mapRule["properties"] as? [String: Any])
        XCTAssertEqual(properties["pull_to_refresh_enabled"] as? Bool, false)
    }
}
