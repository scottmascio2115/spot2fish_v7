import XCTest

/// Base class for the integration suite. Launches the real app against a live
/// Rails dev server (bin/ios-test boots one if needed), with web state wiped
/// so every test starts signed out. The server URL travels:
/// bin/ios-test TEST_RUNNER_SPOT2FISH_BASE_URL=… → runner ProcessInfo →
/// app.launchEnvironment → AppConfig (Debug override).
class Spot2fishUITestCase: XCTestCase {
    /// First webview render of a run can pay dev-server render + asset cost.
    static let coldLoad: TimeInterval = 30
    static let warmLoad: TimeInterval = 15

    var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["--uitest-reset"]
        app.launchEnvironment["SPOT2FISH_BASE_URL"] =
            ProcessInfo.processInfo.environment["SPOT2FISH_BASE_URL"] ?? "http://localhost:3000"
        app.launch()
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
