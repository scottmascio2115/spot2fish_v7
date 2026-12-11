import XCTest

final class PhotoPickerUITests: Spot2fishUITestCase {
    /// The photo-picker bridge intercepts the composer's "Photo" control and
    /// shows a native source sheet. Full PHPicker selection is deliberately
    /// not automated (out-of-process picker, classic flake) — cancel proves
    /// the bridge round-trip without it.
    func testComposerPhotoButtonOpensNativeSheetAndCancels() {
        loginAsUser()

        // Expand the collapsed composer, then hit its Photo control. Target
        // the label's visible text explicitly — a generic label match finds
        // the visually-hidden file input (a 2×2pt element) first, and taps
        // on it don't reach the label's click handler.
        XCTAssertTrue(app.tapWeb("Share something with your crew"))
        let photoLabel = app.webViews.staticTexts["Photo"].firstMatch
        XCTAssertTrue(photoLabel.waitForExistence(timeout: Self.warmLoad), "composer Photo control missing")
        photoLabel.tap()

        let sheet = app.sheets["Add a Photo"]
        XCTAssertTrue(sheet.waitForExistence(timeout: Self.nativeUI), "native photo source sheet never appeared")
        // Camera presence varies by simulator (newer ones simulate one); the
        // library option is the stable thing to pin.
        XCTAssertTrue(sheet.buttons["Choose from Library"].exists)

        sheet.buttons["Cancel"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: Self.nativeUI), "photo source sheet never went away")

        // Webview is still alive after the native round-trip: the expanded
        // composer form (with its Photo control) is still on screen.
        XCTAssertTrue(app.webViews.staticTexts["Photo"].firstMatch.waitForExistence(timeout: Self.nativeUI))
    }
}
