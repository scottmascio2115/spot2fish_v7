import XCTest

final class AuthAndTabsUITests: Spot2fishUITestCase {
    func testSignedOutLaunchShowsSignInAndAllTabs() {
        // --uitest-reset wiped web state, so the Devise redirect lands on
        // sign-in, presented as replace_root per the path configuration.
        XCTAssertTrue(app.webText("Log in as admin").waitForExistence(timeout: Self.coldLoad))
        XCTAssertTrue(app.webText("Welcome back").exists)

        for tab in ["Feed", "Discover", "Spots", "Skipper", "More"] {
            XCTAssertTrue(app.tabBars.buttons[tab].exists, "missing native tab: \(tab)")
        }
    }

    func testQuickLoginThenSweepEveryTab() {
        loginAsUser()

        app.tabBars.buttons["Discover"].tap()
        XCTAssertTrue(app.webText("Find spots near me").waitForExistence(timeout: Self.coldLoad))

        app.tabBars.buttons["Spots"].tap()
        XCTAssertTrue(app.webText("New Spot").waitForExistence(timeout: Self.coldLoad))

        // Skipper: assert static chrome only — never AI output (nondeterministic,
        // and dev machines usually lack Azure keys).
        app.tabBars.buttons["Skipper"].tap()
        XCTAssertTrue(app.webText("Skipper").waitForExistence(timeout: Self.coldLoad))

        app.tabBars.buttons["More"].tap()
        XCTAssertTrue(app.webText("Trophy Case").waitForExistence(timeout: Self.coldLoad))
        XCTAssertTrue(app.webText("Sign Out").exists)

        app.tabBars.buttons["Feed"].tap()
        XCTAssertTrue(app.webText("Share something with your crew").waitForExistence(timeout: Self.warmLoad))
    }
}
