import XCTest

/// The App Store screenshots (travel-ios #7, travel #8): the same eight demo screens in each of the 10 App Store
/// languages. Made-up data, no network. Run by the Store screens workflow on an iPhone Pro Max (the 6.9" size).
final class StoreScreensTests: XCTestCase {
    var app: XCUIApplication!
    var lang = ""

    /// "New York with a toddler", the first idea on the planner, as the app shows it in each language.
    static let idea = ["en": "New York with a toddler", "pt-BR": "Nova York com uma criança pequena", "pt-PT": "Nova Iorque com uma criança pequena",
                       "es-419": "Nueva York con un niño pequeño", "es-ES": "Nueva York con un niño pequeño", "fr": "New York avec un tout-petit",
                       "de": "New York mit Kleinkind", "it": "New York con un bimbo piccolo", "ja": "幼児連れでニューヨーク", "zh-Hans": "带小宝宝去纽约"]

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

    func tapWhenReady(_ e: XCUIElement, timeout: Double = 10) -> Bool {
        guard e.waitForExistence(timeout: timeout) else { return false }
        e.tap(); return true
    }

    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// Tab bar labels are translated, so tabs go by position: Today, Plan, Money, Lists, skipping AI; 4 is Trip.
    func tab(_ i: Int) {
        if i < 4 { app.leaveTripHome() }
        let b = i < 4 ? app.tripTabs.element(boundBy: [0, 1, 3, 4][i]) : app.tripButton
        if b.waitForExistence(timeout: 5) { b.tap() }
        pause()
    }

    func waitForReply(_ timeout: Double = 20) {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: any("plannerDrafting"))
        wait(for: [gone], timeout: timeout)
        pause(0.8)
    }

    func launch(_ language: String, _ locale: String) {
        app.launchArguments = ["-demo", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        // The demo trip's own texts in this language too (StoreDemoStrings), not only the app's.
        app.launchEnvironment["TRIPOLA_DEMO_STRINGS"] = StoreDemoStrings.json(language, typed: Self.idea[language])
        app.launch()
    }

    func store(_ language: String, _ locale: String) {
        lang = language
        launch(language, locale)

        // The wallet: every trip, the next one counting down.
        XCTAssertTrue(app.buttons["trip-1"].waitForExistence(timeout: 15), "Wallet")
        pause(2.5); shot("08-wallet")

        // Notifications: rain on a beach day, someone joined, the countdown.
        if tapWhenReady(app.buttons["openInbox"]) {
            XCTAssertTrue(app.buttons["inboxReadAll"].waitForExistence(timeout: 5), "Inbox")
            pause(1.2); shot("07-inbox")
            app.terminate(); launch(language, locale)
        }

        // The AI planner: where to, then who's going and what to plan around.
        XCTAssertTrue(tapWhenReady(app.buttons["newTrip"], timeout: 15), "New trip")
        XCTAssertTrue(tapWhenReady(app.buttons["chooseAI"]), "Plan with AI")
        XCTAssertTrue(app.staticTexts["plannerHeading"].waitForExistence(timeout: 5), "Planner opens")
        pause(2); shot("01-planner")
        let idea = app.buttons.matching(NSPredicate(format: "label == %@", Self.idea[language] ?? "")).firstMatch
        XCTAssertTrue(tapWhenReady(idea, timeout: 5), "Idea to start")
        waitForReply()
        let folded = any("plannerBriefFolded")
        if !app.buttons["brief-who"].exists, folded.waitForExistence(timeout: 3) { folded.tap(); pause(0.6) }
        if tapWhenReady(app.buttons["brief-who"]), any("whoWidget").waitForExistence(timeout: 15) {
            pause(1)
            _ = tapWhenReady(app.buttons["need-stroller"], timeout: 5); pause(0.4)
            _ = tapWhenReady(app.buttons["need-naps"], timeout: 3); pause(0.4)
            _ = tapWhenReady(app.buttons["need-early_dinners"], timeout: 3)
            pause(1.2); shot("02-who-needs")
        } else { XCTFail("Who widget") }
        app.terminate(); launch(language, locale)

        // The Miami trip: Today with the weather card, the day on the map, money and lists.
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15))
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15))
        pause(1.5)
        // The tabs first: scrolling Today shrinks the tab bar (onScrollDown), and then the other tabs can't be tapped.
        tab(1); pause(2.5); shot("03-plan-map")
        tab(2); pause(1.5); shot("05-money")
        tab(3); pause(1.2); shot("06-lists")
        tab(0); pause(1.5)
        let w = app.windows.firstMatch
        // Slow, and held before letting go: no momentum, so every language scrolls the same distance.
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.26)),
                                                                              withVelocity: .slow, thenHoldForDuration: 0.4)
        pause(1.5); shot("04-today-weather")
        app.terminate()
    }

    func testEnglish() { store("en", "en_US") }
    func testPortugueseBrazil() { store("pt-BR", "pt_BR") }
    func testPortuguesePortugal() { store("pt-PT", "pt_PT") }
    func testSpanishLatinAmerica() { store("es-419", "es_MX") }
    func testSpanishSpain() { store("es-ES", "es_ES") }
    func testFrench() { store("fr", "fr_FR") }
    func testGerman() { store("de", "de_DE") }
    func testItalian() { store("it", "it_IT") }
    func testJapanese() { store("ja", "ja_JP") }
    func testChinese() { store("zh-Hans", "zh_CN") }
}
