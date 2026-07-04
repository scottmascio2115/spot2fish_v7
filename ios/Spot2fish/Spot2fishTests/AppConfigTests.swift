import XCTest
@testable import Spot2fish

final class AppConfigTests: XCTestCase {
    func testDefaultsToLocalhostInDebug() {
        XCTAssertEqual(AppConfig.baseURL(from: [:]), URL(string: "http://localhost:3000"))
    }

    func testHonorsEnvironmentOverride() {
        let url = AppConfig.baseURL(from: ["SPOT2FISH_BASE_URL": "http://192.168.1.5:3000"])
        XCTAssertEqual(url, URL(string: "http://192.168.1.5:3000"))
    }

    func testFallsBackWhenOverrideIsGarbage() {
        let url = AppConfig.baseURL(from: ["SPOT2FISH_BASE_URL": "not a url"])
        XCTAssertEqual(url, URL(string: "http://localhost:3000"))
    }

    func testPathConfigurationURLDerivesFromBaseURL() {
        XCTAssertTrue(AppConfig.pathConfigurationURL.absoluteString.hasSuffix("configurations/ios_v1.json"))
        XCTAssertTrue(AppConfig.pathConfigurationURL.absoluteString.hasPrefix(AppConfig.baseURL.absoluteString))
    }
}
