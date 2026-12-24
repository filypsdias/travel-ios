import XCTest

/// 19 Dec 2026 fixes: tapping any pass in the wallet opens that trip's pass (not the first one), and the trip's tab bar
/// stays on screen while a long page scrolls.
final class WalletTapTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-manyTrips", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func pause(_ s: Double = 1.2) { Thread.sleep(forTimeInterval: s) }

    var passes: XCUIElementQuery { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'trip-'")) }

    /// Taps the pass at a position in the wallet, front first, and checks its own pass comes out.
    func openPass(at n: Int) {
        XCTAssertTrue(app.buttons["trip-1"].waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        // Front first: the front pass is lowest on screen.
        let all = passes.allElementsBoundByIndex.filter(\.isHittable).sorted { $0.frame.minY > $1.frame.minY }
        guard all.count > n else { XCTFail("Only \(all.count) passes"); return }
        let pass = all[n]
        let label = pass.label
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        let title = app.staticTexts["passTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Pass title")
        pause(1.5)
        XCTAssertTrue(label.hasPrefix(title.label), "Tapped \"\(label)\", the pass shows \"\(title.label)\"")
        shot(String(format: "w%02d-pass-%d", n + 1, n + 1))
        XCTAssertTrue(app.buttons["walletBack"].waitForExistence(timeout: 3))
        app.buttons["walletBack"].tap()
        pause(1.2)
    }

    func testTappedPassOpens() {
        for n in [2, 3, 1] { openPass(at: n) }
    }

    func testTabBarStaysWhileScrolling() {
        XCTAssertTrue(app.buttons["trip-1"].waitForExistence(timeout: 15), "Trips wallet")
        app.buttons["trip-1"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(app.buttons["openTrip"].waitForExistence(timeout: 5), "Open trip")
        app.buttons["openTrip"].tap()
        XCTAssertTrue(app.tripTabs.firstMatch.waitForExistence(timeout: 15), "Trip tab bar")
        pause(1.5)
        XCTAssertEqual(app.tripTabs.count, 5, "Five tabs")
        for _ in 0..<4 { app.swipeUp(velocity: .fast); pause(0.6) }
        shot("w10-today-scrolled-down")
        for i in 0..<5 { XCTAssertTrue(app.tripTabs.element(boundBy: i).isHittable, "Tab \(i + 1) stays while scrolling") }
        XCTAssertTrue(app.buttons["closeTrip"].exists || app.tripTabs.firstMatch.exists, "Still inside the trip")
        // Every tab, then a page pushed in Trip and back: the bar is on screen each time.
        for i in 0..<5 {
            app.tripTabs.element(boundBy: i).tap(); pause(1)
            XCTAssertTrue(app.tripTabs.element(boundBy: i).isHittable, "Tab bar on tab \(i + 1)")
        }
        app.tripButton.tap()
        if app.buttons["trip-docs"].waitForExistence(timeout: 4) {
            app.buttons["trip-docs"].tap(); pause(1.2)
            app.navigationBars.buttons.firstMatch.tap(); pause(1.2)
            app.buttons["closeTripHome"].tap(); pause(1.2)
            XCTAssertTrue(app.tripTabs.element(boundBy: 4).isHittable, "Tab bar back after Documents")
        }
        shot("w12-trip-tab")
    }
}
