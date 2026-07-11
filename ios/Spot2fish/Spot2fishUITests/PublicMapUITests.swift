import XCTest

/// The public spots map (/fishing-spots/map) reached from the Spots tab's
/// "Public Spots" segment. The page itself is plain web (Leaflet in the
/// webview, no bridge components); this covers the app-side wiring — the
/// entry-point link and that the map page renders inside the shell. Marker
/// interaction is covered by the Rails system specs (SVG markers expose no
/// accessibility labels for XCUITest).
final class PublicMapUITests: Spot2fishUITestCase {
    func testSpotsTabLinksToThePublicSpotsMap() {
        loginAsUser()

        app.tabBars.buttons["Spots"].tap()
        XCTAssertTrue(app.webText("New Spot").waitForExistence(timeout: Self.coldLoad))

        XCTAssertTrue(
            app.tapWeb("Public Spots", timeout: Self.warmLoad),
            "spots index never showed the Public Spots segment"
        )
        XCTAssertTrue(
            app.tapWeb("Map view", timeout: Self.warmLoad),
            "Public Spots tab never showed the Map view link"
        )

        XCTAssertTrue(
            app.webText("Fishing Spots Map").waitForExistence(timeout: Self.coldLoad),
            "public spots map page never rendered in the webview"
        )
    }
}
