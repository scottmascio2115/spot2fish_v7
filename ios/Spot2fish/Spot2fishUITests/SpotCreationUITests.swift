import XCTest

/// The marquee native flow: webview form in a native modal, the MapKit
/// picker bridge round-trip, a real DB write, and the
/// refresh_historical_location dismissal that reloads the list underneath.
///
/// Deliberately NOT automated: deleting the spot through the UI. The delete
/// link lives below the fold of the edit sheet, and scrolling that
/// second-level modal has proven hostile to XCUITest (webview-level gestures
/// land on background pages; the sheet's fields stop resolving). The destroy
/// flow is covered by request specs (spec/requests/hotwire_native_spec.rb
/// asserts destroy responds with refresh_historical_location for native);
/// bin/ios-test cleans up this test's uitestspot* records after the run.
final class SpotCreationUITests: Spot2fishUITestCase {
    // Single lowercase word: the spot card renders names through titleize,
    // which inserts spaces at case/digit boundaries ("UITest-1A" → "Ui Test 1 A")
    // and would break label matching. Letters only survive intact.
    private let spotName = "uitestspot" + String((0..<6).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! })

    func testCreateSpotWithNativeMapPicker() {
        loginAsUser()

        app.tabBars.buttons["Spots"].tap()
        XCTAssertTrue(app.tapWeb("New Spot", timeout: Self.coldLoad))

        // Full page visit on the app variant → modal per path configuration.
        let nameField = app.webViews.textFields.firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: Self.coldLoad), "spot form never loaded")

        // The form seeds latitude to a known default; confirm it's readable now
        // so the post-pick assertion below is meaningful (not a silent pass if
        // the field value never surfaces to XCUITest).
        let defaultLat = "26.709552148360842"
        let latField = app.webViews.textFields
            .matching(NSPredicate(format: "value == %@", defaultLat)).firstMatch
        XCTAssertTrue(latField.waitForExistence(timeout: Self.nativeUI), "default latitude seed not readable on the form")

        // Native MapKit picker round-trip. Pan the map so "Done" hands back a
        // coordinate that differs from the form's default seed — otherwise a
        // broken write-back (coords never propagate) would go unnoticed because
        // the default already matches.
        XCTAssertTrue(app.tapWeb("Pick location on map"))
        let pickerBar = app.navigationBars["Pick a Location"]
        XCTAssertTrue(pickerBar.waitForExistence(timeout: Self.nativeUI), "native map picker never presented")
        let map = app.maps.firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: Self.nativeUI), "map view never appeared in the picker")
        map.swipeUp()
        map.swipeLeft()
        pickerBar.buttons["Done"].tap()
        XCTAssertTrue(pickerBar.waitForNonExistence(timeout: Self.nativeUI), "map picker never went away")

        // After panning, the latitude field must no longer hold the default seed,
        // proving the bridge wrote the picked coordinate back into the form.
        XCTAssertTrue(
            latField.waitForNonExistence(timeout: Self.nativeUI),
            "map pick did not update the latitude field — coordinates are not propagating"
        )

        // Name the spot (first text field on the form).
        nameField.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: Self.nativeUI), "keyboard never appeared")
        nameField.typeText(spotName)

        // The keyboard covers the Save button; dismiss it (webview keyboards
        // have a "Done" accessory) and scroll the form bottom into view.
        let doneKey = app.toolbars.buttons["Done"]
        if doneKey.exists {
            doneKey.tap()
        } else if app.keyboards.buttons["return"].exists {
            app.keyboards.buttons["return"].tap()
        }
        app.visibleWebView?.swipeUp()

        // Exact match: CONTAINS "Save" can hit background-page text.
        let save = app.webExact("Save")
        XCTAssertTrue(save.waitForExistence(timeout: Self.warmLoad), "Save button not found")
        save.tap()

        // The refresh_historical_location redirect dismisses the modal and
        // reloads the spots list, so the new spot appears at the top.
        XCTAssertTrue(
            app.webText(spotName).waitForExistence(timeout: Self.coldLoad)
            || revisitSpotsAndFind(spotName),
            "created spot never appeared on the Spots screen"
        )
    }

    private func revisitSpotsAndFind(_ name: String) -> Bool {
        app.tabBars.buttons["Feed"].tap()
        app.tabBars.buttons["Spots"].tap()
        if app.webText(name).waitForExistence(timeout: Self.warmLoad) { return true }

        // The screen under the dismissed modal can be a stale snapshot;
        // pull-to-refresh forces a reload.
        guard let webView = app.visibleWebView else { return false }
        let top = webView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        let bottom = webView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        top.press(forDuration: 0.1, thenDragTo: bottom)
        return app.webText(name).waitForExistence(timeout: Self.coldLoad)
    }
}
