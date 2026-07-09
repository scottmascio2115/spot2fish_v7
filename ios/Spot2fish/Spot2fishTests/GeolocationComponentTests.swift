import XCTest
@testable import Spot2fish

/// The web `mark` action branches on `status`, so pin the LocationOutcome →
/// LocationMessage mapping: a fix carries coordinates + "ok", a denial and an
/// unavailable both null the coordinates (so `locate`/`fill` still silently
/// re-enable) and differ only by `status`.
final class GeolocationComponentTests: XCTestCase {
    func testOkOutcomeCarriesCoordinatesAndStatus() {
        let message = LocationMessage(outcome: .ok(latitude: 26.7056, longitude: -82.2632))

        XCTAssertEqual(message.status, "ok")
        XCTAssertEqual(message.latitude, 26.7056)
        XCTAssertEqual(message.longitude, -82.2632)
    }

    func testDeniedOutcomeNullsCoordinates() {
        let message = LocationMessage(outcome: .denied)

        XCTAssertEqual(message.status, "denied")
        XCTAssertNil(message.latitude)
        XCTAssertNil(message.longitude)
    }

    func testUnavailableOutcomeNullsCoordinates() {
        let message = LocationMessage(outcome: .unavailable)

        XCTAssertEqual(message.status, "unavailable")
        XCTAssertNil(message.latitude)
        XCTAssertNil(message.longitude)
    }

    /// Backward-compat guard: the JSON the shell sends still has the
    /// coordinate keys the `locate`/`fill` callers read, plus the new status.
    func testEncodesCoordinateAndStatusKeysForTheWebSide() throws {
        let data = try JSONEncoder().encode(LocationMessage(outcome: .ok(latitude: 1.5, longitude: -2.5)))
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(json["status"] as? String, "ok")
        XCTAssertEqual(json["latitude"] as? Double, 1.5)
        XCTAssertEqual(json["longitude"] as? Double, -2.5)
    }
}
