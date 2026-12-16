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

    /// Tab bar labels are translated, so tabs go by position: Today, Days, Bookings, Docs, All.
    func tab(_ i: Int) {
        let b = app.tabBars.buttons.element(boundBy: i)
        if b.waitForExistence(timeout: 5) { b.tap() }
        pause()
    }

    func tour(_ language: String, _ locale: String) {
        lang = language
        app.launchArguments = ["-demo", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        pause(2.5); shot("01-wallet")
        guard tapPass("trip-1") else { XCTFail("No trip pass"); return }
        pause(2); shot("02-pass")
        guard tapWhenReady(app.buttons["openTrip"]) else { XCTFail("No Open trip"); return }
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15))
        pause(2.5); shot("03-today")
        app.swipeUp(); pause(); shot("04-today-tiles")
        tab(1); pause(2.5); shot("05-days")
        tab(2); shot("06-bookings")
        tab(3); shot("07-docs")
        tab(4); shot("08-all")
        if tapWhenReady(app.buttons["more-Budget"], timeout: 4) { pause(2); shot("09-budget") }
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
