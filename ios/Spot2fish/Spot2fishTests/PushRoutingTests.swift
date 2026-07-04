import XCTest
@testable import Spot2fish

final class PushRoutingTests: XCTestCase {
    private let baseURL = URL(string: "https://www.spot2fish.com")!

    func testRelativePathResolvesAgainstBaseURL() {
        let url = PushRouter.destinationURL(from: ["url": "/posts/42"], baseURL: baseURL)
        XCTAssertEqual(url?.absoluteString, "https://www.spot2fish.com/posts/42")
    }

    func testRelativePathPreservesQueryString() {
        let url = PushRouter.destinationURL(from: ["url": "/discover?lat=1.5&lng=-2.5"], baseURL: baseURL)
        XCTAssertEqual(url?.absoluteString, "https://www.spot2fish.com/discover?lat=1.5&lng=-2.5")
    }

    func testAbsoluteURLPassesThrough() {
        let url = PushRouter.destinationURL(from: ["url": "https://www.spot2fish.com/spots/7"], baseURL: baseURL)
        XCTAssertEqual(url?.absoluteString, "https://www.spot2fish.com/spots/7")
    }

    func testMissingURLKeyReturnsNil() {
        XCTAssertNil(PushRouter.destinationURL(from: ["title": "New follower"], baseURL: baseURL))
    }

    func testBlankURLReturnsNil() {
        XCTAssertNil(PushRouter.destinationURL(from: ["url": "   "], baseURL: baseURL))
    }

    func testNonStringURLReturnsNil() {
        XCTAssertNil(PushRouter.destinationURL(from: ["url": 42], baseURL: baseURL))
    }
}
