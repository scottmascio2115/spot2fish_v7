import CoreLocation
import XCTest

final class GeolocationUITests: Spot2fishUITestCase {
    /// "Find spots near me" goes through the geolocation bridge → native
    /// CoreLocation → reload with ?lat/lng. Seeded spot coordinates are
    /// random, so assert the view-mode change ("Public spots near you."
    /// renders regardless of result count), not specific results.
    func testFindSpotsNearMeUsesNativeLocation() {
        // Inject the simulated location before anything asks for it.
        XCUIDevice.shared.location = XCUILocation(
            location: CLLocation(latitude: 26.7056, longitude: -82.2632)
        )

        loginAsUser()
        app.tabBars.buttons["Discover"].tap()
        XCTAssertTrue(app.tapWeb("Find spots near me", timeout: Self.coldLoad))

        // First run triggers the native permission alert (springboard-owned;
        // interruption monitors don't fire while passively waiting, so query
        // springboard directly). Absent if a prior run already granted.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.alerts.buttons["Allow While Using App"]
        if allow.waitForExistence(timeout: 10) {
            allow.tap()
        }

        // Generous wait: location fix + page reload + geo query.
        XCTAssertTrue(
            app.webText("Public spots near you").waitForExistence(timeout: Self.coldLoad),
            "near-me view never loaded — location reply may not have reached the webview"
        )
        XCTAssertTrue(app.webText("Show everything").exists)
    }
}
