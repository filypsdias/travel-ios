import XCTest

/// The trip's five tabs (Today, Plan, Money, Lists, Trip), the Trip tab and Trip settings, in English and German.
/// Screenshots in nav-screenshots, to check the layout and that the German tab names fit.
final class NavigationTests: XCTestCase {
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

    func pause(_ s: Double = 1.2) { Thread.sleep(forTimeInterval: s) }

    func tapWhenReady(_ e: XCUIElement, timeout: Double = 8) -> Bool {
        guard e.waitForExistence(timeout: timeout) else { return false }
        e.tap(); return true
    }

    func tab(_ name: String) -> XCUIElement { app.tabBars.buttons[name] }

    func tour(_ language: String, _ locale: String, tabs: [String]) {
        lang = language
        app.launchArguments = ["-demo", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")

        // Five tabs, in this order, and nothing called All or Everything.
        XCTAssertEqual(app.tabBars.buttons.count, 5, "Five tabs")
        for (i, name) in tabs.enumerated() {
            XCTAssertEqual(app.tabBars.buttons.element(boundBy: i).label.hasPrefix(name), true, "Tab \(i + 1) is \(name)")
        }
        XCTAssertFalse(app.tabBars.buttons["All"].exists)
        pause(1.5); shot("01-today")

        // Today's countdown still leads to the days, now inside Plan.
        if tapWhenReady(app.buttons["countdown"], timeout: 4) {
            pause(1.5)
            XCTAssertTrue(tab(tabs[1]).isSelected, "The countdown opens Plan")
        } else {
            tab(tabs[1]).tap()
        }
        XCTAssertTrue(app.segmentedControls["planPart"].waitForExistence(timeout: 5), "Days and Bookings switch")
        pause(2); shot("02-plan-days")
        app.segmentedControls["planPart"].buttons.element(boundBy: 1).tap()
        pause(1.5); shot("03-plan-bookings")

        tab(tabs[2]).tap()
        XCTAssertTrue(app.buttons["addExpense"].waitForExistence(timeout: 5) || app.navigationBars.firstMatch.exists, "Money opens the budget")
        pause(2); shot("04-money")

        tab(tabs[3]).tap()
        let lists = app.segmentedControls["listPart"]
        XCTAssertTrue(lists.waitForExistence(timeout: 5), "Checklist, Packing and Shopping switch")
        pause(1.2); shot("05-lists-checklist")
        lists.buttons.element(boundBy: 1).tap(); pause(1.2); shot("06-lists-packing")
        lists.buttons.element(boundBy: 2).tap(); pause(1.2); shot("07-lists-shopping")

        tab(tabs[4]).tap()
        for id in ["trip-People", "trip-docs", "trip-photos", "trip-notes", "trip-concierge", "trip-Trip settings"] {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 5), "\(id) on the Trip tab")
        }
        pause(1.5); shot("08-trip")

        XCTAssertTrue(tapWhenReady(app.buttons["trip-Trip settings"]), "Trip settings")
        XCTAssertTrue(app.buttons["settings-AI settings"].waitForExistence(timeout: 5), "AI settings in Trip settings")
        XCTAssertTrue(app.buttons["deleteTrip"].waitForExistence(timeout: 5), "Delete trip in Trip settings")
        pause(1.2); shot("09-trip-settings")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        pause()

        XCTAssertTrue(tapWhenReady(app.buttons["trip-docs"]), "Docs from the Trip tab")
        pause(1.5); shot("10-docs")
        app.terminate()
    }

    /// Lists › Packing › Plan outfits: outfits for each day, onto the packing list and off it again.
    func testWardrobe() {
        lang = "en"
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        tab("Lists").tap()
        let lists = app.segmentedControls["listPart"]
        XCTAssertTrue(lists.waitForExistence(timeout: 5), "Checklist, Packing and Shopping switch")
        lists.buttons.element(boundBy: 1).tap()

        XCTAssertTrue(tapWhenReady(app.buttons["wardrobeEntry"]), "Plan outfits on the packing list")
        XCTAssertTrue(app.buttons["planOutfits"].waitForExistence(timeout: 8), "The wardrobe opens")
        pause(1); shot("20-wardrobe")
        app.buttons["planOutfits"].tap()
        XCTAssertTrue(app.buttons["suggestOutfits"].waitForExistence(timeout: 5), "What to plan for")
        pause(1); shot("21-wardrobe-plan")
        app.buttons["suggestOutfits"].tap()
        XCTAssertTrue(app.staticTexts["outfitDay"].waitForExistence(timeout: 15), "An outfit for the first day")
        pause(1); shot("22-wardrobe-outfits")
        XCTAssertTrue(tapWhenReady(app.buttons["packOutfits"]), "Add to packing")
        XCTAssertTrue(app.staticTexts["packedCount"].waitForExistence(timeout: 8), "What was added")
        pause(1); shot("23-wardrobe-packed")
        XCTAssertTrue(tapWhenReady(app.buttons["undoPack"]), "Undo")
        XCTAssertTrue(app.buttons["undoPack"].waitForNonExistence(timeout: 8), "Undone once")
        XCTAssertTrue(tapWhenReady(app.buttons["openPacking"]), "Back to the packing list")
        XCTAssertTrue(app.buttons["wardrobeEntry"].waitForExistence(timeout: 5), "On the packing list again")
        app.terminate()
    }

    /// Account › Price Watch with made-up routes (-priceWatch): the history, stopping a route and starting it again, and the form's checks.
    func priceWatch(_ language: String, _ locale: String) {
        lang = language
        app.launchArguments = ["-demo", "-priceWatch", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        XCTAssertTrue(tapWhenReady(app.buttons["accountMenu"], timeout: 15), "Account menu")
        XCTAssertTrue(tapWhenReady(app.buttons["openAccount"]), "Account")
        XCTAssertTrue(tapWhenReady(app.buttons["openPriceWatch"]), "Price Watch in Account")
        XCTAssertTrue(tapWhenReady(app.buttons["watch-951"]), "The routes")
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["priceChart"].firstMatch.waitForExistence(timeout: 8), "The price history")
        pause(1); shot("30-price-watch")
        let stop = app.buttons["stopWatch"]
        for _ in 0..<5 where !(stop.exists && stop.isHittable) { app.swipeUp(); pause(0.5) }
        shot("31-price-watch-more")
        XCTAssertTrue(tapWhenReady(stop), "Stop this watch")
        XCTAssertTrue(app.buttons["confirmStop"].waitForExistence(timeout: 5), "What stopping means")
        pause(1); shot("32-price-watch-stop")
        app.buttons["confirmStop"].tap()
        XCTAssertTrue(stop.waitForNonExistence(timeout: 8), "Stopped")
        let start = app.buttons["startWatch"]
        for _ in 0..<5 where !(start.exists && start.isHittable) { app.swipeDown(); pause(0.5) }
        shot("33-price-watch-stopped")
        XCTAssertTrue(tapWhenReady(start), "Start it again")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["newWatch"]), "New watch")
        XCTAssertTrue(app.textFields["watchFrom"].waitForExistence(timeout: 5), "The form")
        app.buttons["saveWatch"].tap()
        XCTAssertTrue(any["watchProblem"].firstMatch.waitForExistence(timeout: 5), "Says what's missing")
        pause(1); shot("34-price-watch-form")
        app.terminate()
    }

    func testPriceWatch() { priceWatch("en", "en_US") }
    func testPriceWatchGerman() { priceWatch("de", "de_DE") }

    func testEnglish() { tour("en", "en_US", tabs: ["Today", "Plan", "Money", "Lists", "Trip"]) }
    func testGerman() { tour("de", "de_DE", tabs: ["Heute", "Plan", "Kosten", "Listen", "Reise"]) }
}
