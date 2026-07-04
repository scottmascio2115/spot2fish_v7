import XCTest
@testable import Spot2fish

final class PushTokenManagerTests: XCTestCase {
    var manager: PushTokenManager!

    override func setUp() {
        super.setUp()
        manager = PushTokenManager()
    }

    func testDidRegisterEncodesTokenAsLowercaseHexWithLeadingZeros() {
        manager.didRegister(deviceToken: Data([0x0a, 0xff, 0x00, 0x12]))

        XCTAssertEqual(manager.token, "0aff0012")
    }

    func testAllPendingCallbacksResolveWhenTheTokenArrives() {
        var authorized: ((Bool) -> Void)?
        manager.requestAuthorization = { completion in authorized = completion }
        manager.registerForRemoteNotifications = {}

        var results: [String?] = []
        let first = expectation(description: "first callback")
        let second = expectation(description: "second callback")
        manager.requestToken { results.append($0); first.fulfill() }
        manager.requestToken { results.append($0); second.fulfill() }

        authorized?(true)
        // The grant path hops through DispatchQueue.main.async before
        // registering; deliver the token after that hop completes.
        DispatchQueue.main.async {
            self.manager.didRegister(deviceToken: Data([0xab, 0xcd]))
        }

        wait(for: [first, second], timeout: 2)
        XCTAssertEqual(results, ["abcd", "abcd"])
    }

    func testDeniedAuthorizationResolvesWithNil() {
        var authorized: ((Bool) -> Void)?
        manager.requestAuthorization = { completion in authorized = completion }
        var registerCalled = false
        manager.registerForRemoteNotifications = { registerCalled = true }

        var result: String? = "sentinel"
        let done = expectation(description: "callback")
        manager.requestToken { result = $0; done.fulfill() }

        authorized?(false)

        wait(for: [done], timeout: 2)
        XCTAssertNil(result)
        XCTAssertFalse(registerCalled)
    }

    func testRegistrationFailureResolvesWithNil() {
        var authorized: ((Bool) -> Void)?
        manager.requestAuthorization = { completion in authorized = completion }
        manager.registerForRemoteNotifications = {}

        var result: String? = "sentinel"
        let done = expectation(description: "callback")
        manager.requestToken { result = $0; done.fulfill() }

        authorized?(true)
        DispatchQueue.main.async { self.manager.didFailToRegister() }

        wait(for: [done], timeout: 2)
        XCTAssertNil(result)
    }

    func testCachedTokenResolvesSynchronouslyWithoutReAsking() {
        manager.didRegister(deviceToken: Data([0x01]))
        var askedAgain = false
        manager.requestAuthorization = { _ in askedAgain = true }

        var result: String?
        manager.requestToken { result = $0 }

        XCTAssertEqual(result, "01")
        XCTAssertFalse(askedAgain)
    }
}
