import XCTest

/// The demo trip in other languages: wallet, pass, each trip tab, budget and the trip review.
/// Screenshots only (language-screenshots in CI), to catch missing translations and clipped text.
final class LanguageScreensTests: XCTestCase {
    var app: XCUIApplication!
    var lang = ""

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = "\(lang)-\(name)"
        a.lifetime = .keepAlways
        add(a)
    }

    func pause(_ s: Double = 1.4) { Thread.sleep(forTimeInterval: s) }

    func tapWhenReady(_ e: XCUIElement, timeout: Double = 8) -> Bool {
        guard e.waitForExistence(timeout: timeout) else { return false }
        e.tap(); return true
    }

    func tapPass(_ id: String) -> Bool {
        let e = app.buttons[id]
        guard e.waitForExistence(timeout: 15) else { return false }
        for _ in 0..<6 where !e.isHittable { app.swipeUp(); pause(0.6) }
        e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap(); return true
    }

    /// Tab bar labels are translated, so tabs go by position: Today, Plan, Money, Lists, skipping AI; 4 is Trip.
    func tab(_ i: Int) {
        if i < 4 { app.leaveTripHome() }
        let b = i < 4 ? app.tripTabs.element(boundBy: [0, 1, 3, 4][i]) : app.tripButton
        if b.waitForExistence(timeout: 5) { b.tap() }
        pause()
    }

    /// The sign-in screen: Create account with the password meter, then Sign in.
    func signIn(_ language: String, _ locale: String) {
        app.launchArguments = ["-intro", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        guard app.buttons["introNext"].waitForExistence(timeout: 15) else { XCTFail("No intro"); return }
        for _ in 0..<3 { app.buttons["introNext"].tap(); pause(1.2) }
        guard tapWhenReady(app.buttons["introCreate"]), app.textFields["regName"].waitForExistence(timeout: 5) else { XCTFail("No Create account"); return }
        app.textFields["regName"].tap(); app.typeText("Alex\n"); app.typeText("alex@example.com\n"); app.typeText("lisbon-20")
        pause(); shot("00a-register")
        app.swipeDown(); pause(0.6)
        if tapWhenReady(app.buttons["segSignIn"], timeout: 3) { pause(); shot("00b-sign-in") }
        app.terminate()
    }

    func tour(_ language: String, _ locale: String) {
        lang = language
        signIn(language, locale)
        app.launchArguments = ["-demo", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        pause(2.5); shot("01-wallet")
        guard tapPass("trip-1") else { XCTFail("No trip pass"); return }
        pause(2); shot("02-pass")
        guard tapWhenReady(app.buttons["openTrip"]) else { XCTFail("No Open trip"); return }
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15))
        pause(2.5); shot("03-today")
        app.swipeUp(); pause(); shot("04-today-tiles")
        tab(1); pause(2.5); shot("05-plan-days")
        if tapWhenReady(app.segmentedControls["planPart"].buttons.element(boundBy: 1), timeout: 4) { pause(1.5); shot("06-plan-bookings") }
        tab(2); pause(2); shot("07-money")
        tab(3); shot("08-lists")
        tab(4); shot("09-trip")
        if tapWhenReady(app.buttons["trip-docs"], timeout: 4) { pause(1.5); shot("09a-docs"); app.navigationBars.buttons.firstMatch.tap(); pause() }
        if tapWhenReady(app.buttons["trip-Trip settings"], timeout: 4) { pause(1.5); shot("09b-trip-settings") }
        app.terminate()

        app.launch()
        guard tapPass("trip-7"), tapWhenReady(app.buttons["passReview"]) else { return }
        XCTAssertTrue(app.staticTexts["reviewSummary"].waitForExistence(timeout: 10))
        pause(2.5); shot("10-review")
        app.swipeUp(velocity: .slow); pause(); shot("11-review-stats")
        app.swipeUp(velocity: .slow); pause(); shot("12-review-more")
        app.terminate()
    }

    func testPortugueseBrazil() { tour("pt-BR", "pt_BR") }
    func testGerman() { tour("de", "de_DE") }
    func testJapanese() { tour("ja", "ja_JP") }
}
