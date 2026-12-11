import WebKit
import XCTest
@testable import Spot2fish

final class UITestNetworkIsolationTests: XCTestCase {
    private func rules(for url: String) throws -> [[String: [String: String]]] {
        let json = UITestNetworkIsolation.rulesJSON(allowing: URL(string: url)!)
        return try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: [String: String]]]
        )
    }

    private func matches(_ pattern: String, _ candidate: String) -> Bool {
        candidate.range(of: pattern, options: .regularExpression) != nil
    }

    func testBlocksEverythingThenExemptsTheServerOrigin() throws {
        let rules = try rules(for: "http://localhost:3000")

        XCTAssertEqual(rules.count, 2)
        XCTAssertEqual(rules[0]["trigger"]?["url-filter"], ".*")
        XCTAssertEqual(rules[0]["action"]?["type"], "block")
        XCTAssertEqual(rules[1]["action"]?["type"], "ignore-previous-rules")
    }

    func testExemptionMatchesOnlyTheExactOrigin() throws {
        let pattern = try XCTUnwrap(try rules(for: "http://localhost:3000")[1]["trigger"]?["url-filter"])

        XCTAssertTrue(matches(pattern, "http://localhost:3000/"))
        XCTAssertTrue(matches(pattern, "http://localhost:3000/users/sign_in"))
        XCTAssertTrue(matches(pattern, "http://localhost:3000/assets/application.js?v=1"))

        XCTAssertFalse(matches(pattern, "http://localhost:30001/"), "another port is another origin")
        XCTAssertFalse(matches(pattern, "https://localhost:3000/"), "another scheme is another origin")
        XCTAssertFalse(matches(pattern, "http://localhost:3000.example.com/"))
        XCTAssertFalse(matches(pattern, "https://fonts.googleapis.com/css2?family=Roboto"))
        XCTAssertFalse(matches(pattern, "https://example.com/?next=http://localhost:3000/"))
    }

    func testHostDotsAreLiteral() throws {
        let pattern = try XCTUnwrap(try rules(for: "http://192.168.1.20:3000")[1]["trigger"]?["url-filter"])

        XCTAssertTrue(matches(pattern, "http://192.168.1.20:3000/feed"))
        XCTAssertFalse(matches(pattern, "http://192x168y1z20:3000/feed"))
    }

    /// The JSON has to be something WebKit accepts, not just well-formed.
    func testWebKitCompilesTheRules() {
        let compiled = expectation(description: "rule list compiled")
        UITestNetworkIsolation.prepare(allowing: URL(string: "http://localhost:3000")!) {
            XCTAssertNotNil(UITestNetworkIsolation.ruleList)
            compiled.fulfill()
        }
        wait(for: [compiled], timeout: 30)
    }
}
