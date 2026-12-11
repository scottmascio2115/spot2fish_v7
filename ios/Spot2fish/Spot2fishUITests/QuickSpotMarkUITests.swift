import CoreLocation
import XCTest

/// The app-only "Mark Spot" one-tap flow: the button on the Spots screen goes
/// through the geolocation bridge → native CoreLocation → POST /spots/quick →
/// redirect to the new spot's show page. Modeled on GeolocationUITests (same
/// simulated-location + springboard-permission handling).
///
/// The server names quick spots "Quick Spot <timestamp>" (not uitestspot*), so
/// bin/ios-test's cleanup sweep is extended to also destroy "Quick Spot %"
/// records — this test leaves no orphans.
final class QuickSpotMarkUITests: Spot2fishUITestCase {
    func testMarkSpotCreatesSpotFromDeviceLocation() {
        // Inject the simulated location before anything asks for it.
        XCUIDevice.shared.location = XCUILocation(
            location: CLLocation(latitude: 26.7056, longitude: -82.2632)
        )

        loginAsUser()
        app.tabBars.buttons["Spots"].tap()

        // The quick-mark button is app-variant only (turbo_native_app? guard).
        XCTAssertTrue(
            app.tapWeb("Mark Spot", timeout: Self.coldLoad),
            "quick-mark button never appeared on the Spots screen"
        )

        // First run triggers the native permission alert (springboard-owned;
        // absent if an earlier test already granted it this run).
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.alerts.buttons["Allow While Using App"]
        if allow.waitForExistence(timeout: 20) {
            allow.tap()
        }

        // Location fix → POST /spots/quick → redirect to the new spot's show
        // page, whose placeholder name starts "Quick Spot". Generous wait: fix
        // + POST + navigation.
        XCTAssertTrue(
            app.webText("Quick Spot").waitForExistence(timeout: Self.coldLoad),
            "quick spot never created — the show page never loaded after Mark Spot"
        )
    }
}
