import XCTest

/// Base class for the integration suite. Launches the real app against a live
/// Rails dev server (bin/ios-test boots one if needed), with web state wiped
/// so every test starts signed out. The server URL travels:
/// bin/ios-test TEST_RUNNER_SPOT2FISH_BASE_URL=… → runner ProcessInfo →
/// app.launchEnvironment → AppConfig (Debug override).
class Spot2fishUITestCase: XCTestCase {
    /// Upper bounds, not delays: every wait returns as soon as its element
    /// shows up, so a healthy run never spends them. They are sized for a
    /// hosted CI runner, where a launch (ten WebKit content processes, five
    /// tabs each running the development JS bundle) has been measured at
    /// 12–20 s on a good day and past 37 s on a busy one; the old 30 s / 15 s
    /// bounds failed tests that were merely slow.
    static let coldLoad: TimeInterval = 120
    static let warmLoad: TimeInterval = 60
    /// Native UI (sheets, pickers, keyboard) after the tap that summons it.
    static let nativeUI: TimeInterval = 30
    /// App launch to first rendered page. The first launches after a simulator
    /// boots are the slowest thing in a run (CI has taken 90 s just to issue
    /// the tab requests), so setUp absorbs that here, once, for every test.
    static let launchLoad: TimeInterval = 300

    var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["--uitest-reset"]
        app.launchEnvironment["SPOT2FISH_BASE_URL"] =
            ProcessInfo.processInfo.environment["SPOT2FISH_BASE_URL"] ?? "http://localhost:3000"
        app.launch()

        // Every test starts signed out, so the selected tab lands on sign-in.
        // Waiting for it here keeps launch cost out of the tests' own waits.
        XCTAssertTrue(
            app.webText("Log in as admin").waitForExistence(timeout: Self.launchLoad),
            "the app never rendered the sign-in page with the dev quick-login buttons — "
                + "is the server running in development mode?"
        )
    }

    /// Signs in via the development quick-login button and waits for the feed
    /// (the composer trigger is the feed's stable marker).
    func loginAsUser() {
        XCTAssertTrue(
            app.tapWeb("Log in as user", timeout: Self.coldLoad),
            "sign-in page never showed the dev quick-login button — is the server running in development mode?"
        )
        XCTAssertTrue(app.tabBars.buttons["Feed"].waitForExistence(timeout: Self.warmLoad))
        XCTAssertTrue(
            app.webText("Share something with your crew").waitForExistence(timeout: Self.coldLoad),
            "feed never rendered after quick login"
        )
    }
}

extension XCUIApplication {
    /// Type-agnostic webview lookup: HTML controls surface inconsistently
    /// (<a> → link, button_to → button, <label> → staticText), so match any
    /// descendant by accessibility label. NOTE: the accessibility tree spans
    /// every live webview (presenter under a modal sheet included), so for
    /// short generic labels prefer webExact — CONTAINS can match background
    /// content. ("hittable" is not queryable in element predicates.)
    func webText(_ label: String) -> XCUIElement {
        webViews.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", label))
            .firstMatch
    }

    /// Exact-label variant for short/ambiguous control labels ("Save").
    func webExact(_ label: String) -> XCUIElement {
        webViews.descendants(matching: .any)
            .matching(NSPredicate(format: "label ==[c] %@", label))
            .firstMatch
    }

    /// The webview that's actually on screen. `webViews.firstMatch` can
    /// resolve to a background page (other tab, presenter under a sheet), so
    /// gestures aimed at it scroll nothing.
    var visibleWebView: XCUIElement? {
        webViews.allElementsBoundByIndex.first(where: \.isHittable)
    }

    /// Taps the first HITTABLE match: hit-testing filters out elements from
    /// background webviews (previous pages, other tabs), which stay in the
    /// accessibility tree with plausible on-screen frames and cause mistaps
    /// when matched blindly. `type: .link` etc. narrows short generic labels.
    @discardableResult
    func tapWeb(
        _ label: String,
        type: XCUIElement.ElementType = .any,
        timeout: TimeInterval = Spot2fishUITestCase.warmLoad
    ) -> Bool {
        let query = webViews.descendants(matching: type)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", label))
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            for element in query.allElementsBoundByIndex where element.isHittable {
                element.tap()
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        } while Date() < deadline
        return false
    }
}
