import XCTest

/// The trip's five tabs (Today, Plan, AI, Money, Lists), Trip and Trip settings, in English and German.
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

    /// Ask, with the question of whether AI may be used answered the first time (over the sheet, once per install).
    func openAsk() {
        XCTAssertTrue(tapWhenReady(app.tripTabs.element(boundBy: 2), timeout: 15), "The AI tab")
        XCTAssertTrue(tapWhenReady(app.buttons["aiAsk"]), "Ask about this trip")
        let agree = app.buttons["aiConsentAgree"]
        if agree.waitForExistence(timeout: 4) { agree.tap() }
    }

    /// Packing tools, folded away under the packing list.
    func openTool(_ id: String, _ what: String) {
        XCTAssertTrue(app.unfold("packingTools"), "Packing tools")
        let entry = app.buttons[id].firstMatch
        XCTAssertTrue(app.scrollDown(to: entry), what)
        entry.tap()
    }

    func tab(_ name: String) -> XCUIElement {
        if name == "Trip" { return app.tripButton }
        return app.tripTabs[name]
    }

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
        XCTAssertEqual(app.tripTabs.count, 5, "Five tabs")
        for (i, name) in tabs.enumerated() {
            XCTAssertEqual(app.tripTabs.element(boundBy: i).label.hasPrefix(name), true, "Tab \(i + 1) is \(name)")
        }
        XCTAssertFalse(app.tripTabs["All"].exists)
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
        XCTAssertTrue(app.buttons["aiAsk"].waitForExistence(timeout: 5), "The AI tools")
        pause(1.2); shot("03b-ai")

        tab(tabs[3]).tap()
        XCTAssertTrue(app.buttons["addExpense"].waitForExistence(timeout: 5) || app.navigationBars.firstMatch.exists, "Money opens the budget")
        pause(2); shot("04-money")

        tab(tabs[4]).tap()
        let lists = app.segmentedControls["listPart"]
        XCTAssertTrue(lists.waitForExistence(timeout: 5), "Checklist, Packing and Shopping switch")
        pause(1.2); shot("05-lists-checklist")
        lists.buttons.element(boundBy: 1).tap(); pause(1.2); shot("06-lists-packing")
        lists.buttons.element(boundBy: 2).tap(); pause(1.2); shot("07-lists-shopping")

        app.tripButton.tap()
        for id in ["trip-People", "trip-docs", "trip-photos", "trip-notes", "trip-concierge", "trip-Trip settings"] {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 5), "\(id) in Trip")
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

    /// AI Concierge search (travel#235): details checked, then the travel site offered, with no prices.
    func testConciergeSearch() {
        lang = "en"
        app.launchArguments = ["-demo", "-concierge", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(tapWhenReady(app.tripTabs.element(boundBy: 2), timeout: 15), "The AI tab")
        let hotels = app.buttons["concierge-hotels"]
        XCTAssertTrue(hotels.waitForExistence(timeout: 10), "Find and book")
        pause(1); shot("concierge-1-ai")
        hotels.tap()
        let search = app.buttons["conciergeSearch"]
        XCTAssertTrue(app.buttons["conciergePlace"].waitForExistence(timeout: 5), "The details to check")
        pause(1); shot("concierge-2-details")
        // Dates the trip doesn't give are asked for, never guessed.
        for _ in 0..<2 where app.buttons["Choose a date"].firstMatch.exists { app.buttons["Choose a date"].firstMatch.tap(); pause(0.5) }
        XCTAssertTrue(app.scrollDown(to: search), "Search")
        XCTAssertTrue(search.isEnabled, "Search is ready once the dates are chosen")
        search.tap()
        XCTAssertTrue(app.scrollDown(to: app.buttons["conciergeOpen"]), "Open the travel site")
        XCTAssertTrue(app.staticTexts["www.booking.com"].exists, "The real address shows")
        pause(1); shot("concierge-3-result")
        app.terminate()
    }

    /// Flight prices in the Concierge (travel#241): rows marked as example data, then a provider that didn't answer.
    func testConciergeFlightPrices() {
        lang = "en"
        for (flag, name) in [("-flightPrices", "concierge-4-prices"), ("-pricesDown", "concierge-5-prices-down")] {
            app.launchArguments = ["-demo", "-concierge", flag, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            app.launch()
            let pass = app.buttons["trip-1"]
            XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
            pause(1)
            pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
            XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
            XCTAssertTrue(tapWhenReady(app.tripTabs.element(boundBy: 2), timeout: 15), "The AI tab")
            let flights = app.buttons["concierge-flights"]
            XCTAssertTrue(flights.waitForExistence(timeout: 10), "Find and book")
            flights.tap()
            XCTAssertTrue(app.pickPlace("conciergeFrom", "brasilia", "airport-BSB"), "An airport by its city's name")
            for _ in 0..<2 where app.buttons["Choose a date"].firstMatch.exists { app.buttons["Choose a date"].firstMatch.tap(); pause(0.5) }
            let search = app.buttons["conciergeSearch"]
            XCTAssertTrue(app.scrollDown(to: search), "Search")
            XCTAssertTrue(search.isEnabled, "Search is ready")
            search.tap()
            XCTAssertTrue(app.scrollDown(to: app.buttons["conciergeOpen"]), "The plain search link")
            XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "conciergeOffer").firstMatch.exists, flag == "-flightPrices")
            pause(1); shot(name)
            app.terminate()
        }
    }

    /// Hotels and tickets with prices, each opening its own page, for a family with one more child: the search waits for
    /// the new child's age.
    func conciergePrices(_ language: String, _ locale: String, years: String) {
        lang = language
        for kind in ["hotels", "attractions"] {
            app.launchArguments = ["-demo", "-concierge", "-flightPrices", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
            app.launch()
            let pass = app.buttons["trip-1"]
            XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
            pause(1)
            pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
            XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
            XCTAssertTrue(tapWhenReady(app.tripTabs.element(boundBy: 2), timeout: 15), "The AI tab")
            XCTAssertTrue(tapWhenReady(app.buttons["concierge-\(kind)"], timeout: 10), "Find and book")
            XCTAssertTrue(app.buttons["conciergePlace"].waitForExistence(timeout: 5), "The details to check")
            chooseDates()
            let search = app.buttons["conciergeSearch"], needed = app.staticTexts["conciergeAgesNeeded"]
            let children = app.steppers["conciergeChildren"]
            XCTAssertTrue(app.scrollDown(to: children), "How many children")
            children.buttons.element(boundBy: 1).tap()
            XCTAssertTrue(needed.waitForExistence(timeout: 5) || app.scrollDown(to: needed), "The new child's age is asked for")
            XCTAssertTrue(app.scrollDown(to: needed), "Under the ages")
            pause(1); shot("concierge-6-\(kind)-age-needed")
            let ages = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'conciergeAge-'"))
            let last = ages.allElementsBoundByIndex.map(\.identifier).max() ?? ""
            app.descendants(matching: .any).matching(identifier: last).firstMatch.tap()
            XCTAssertTrue(tapWhenReady(app.buttons[years].firstMatch, timeout: 5), "An age from the menu")
            XCTAssertTrue(needed.waitForNonExistence(timeout: 5), "Nothing left to choose")
            XCTAssertTrue(app.scrollDown(to: search), "Search")
            XCTAssertTrue(search.isEnabled, "Search is ready")
            search.tap()
            let offer = app.descendants(matching: .any).matching(identifier: "conciergeOffer").firstMatch
            XCTAssertTrue(offer.waitForExistence(timeout: 8) || app.scrollDown(to: offer), "Prices")
            pause(1); shot("concierge-7-\(kind)-prices")
            XCTAssertTrue(app.scrollDown(to: app.buttons["conciergeOpen"]), "The whole search on the site")
            pause(1); shot("concierge-8-\(kind)-end")
            app.terminate()
        }
    }

    /// Dates the trip doesn't give. In English and German, the languages of these tests.
    func chooseDates() {
        for words in ["Choose a date", "Datum wählen"] {
            for _ in 0..<2 where app.buttons[words].firstMatch.exists { app.buttons[words].firstMatch.tap(); pause(0.5) }
        }
    }

    func testConciergePrices() { conciergePrices("en", "en_US", years: "5 years") }
    func testConciergePricesGerman() { conciergePrices("de", "de_DE", years: "5 Jahre") }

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

        openTool("wardrobeEntry", "Plan outfits on the packing list")
        XCTAssertTrue(app.buttons["planOutfits"].waitForExistence(timeout: 8), "The wardrobe opens")
        pause(1); shot("20-wardrobe")
        app.buttons["planOutfits"].tap()
        XCTAssertTrue(app.buttons["suggestOutfits"].waitForExistence(timeout: 5), "What to plan for")
        pause(1); shot("21-wardrobe-plan")
        app.buttons["suggestOutfits"].tap()
        XCTAssertTrue(app.staticTexts["outfitDay"].waitForExistence(timeout: 15), "An outfit for the first day")
        pause(1); shot("22-wardrobe-outfits")
        // The button is as wide as its words, and no row is behind it: not on the way down, not at the end.
        let pack = app.buttons["packOutfits"], rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pack-'"))
        XCTAssertTrue(pack.waitForExistence(timeout: 5), "Add to packing")
        XCTAssertLessThan(pack.frame.width, app.frame.width * 0.8, "Not the whole width")
        let last = rows.element(boundBy: rows.count - 1)
        for step in 1...6 where last.frame.maxY > pack.frame.minY {
            app.swipeUp(velocity: .slow); pause(0.6)
            if step == 1 { shot("22b-wardrobe-pack-scrolling") }
        }
        XCTAssertLessThanOrEqual(last.frame.maxY, pack.frame.minY, "The last piece is above the button")
        XCTAssertTrue(last.isHittable, "The last piece can be tapped")
        shot("22c-wardrobe-pack-end")
        XCTAssertTrue(tapWhenReady(app.buttons["packOutfits"]), "Add to packing")
        XCTAssertTrue(app.staticTexts["packedCount"].waitForExistence(timeout: 8), "What was added")
        pause(1); shot("23-wardrobe-packed")
        XCTAssertTrue(tapWhenReady(app.buttons["undoPack"]), "Undo")
        XCTAssertTrue(app.buttons["undoPack"].waitForNonExistence(timeout: 8), "Undone once")
        XCTAssertTrue(tapWhenReady(app.buttons["openPacking"]), "Back to the packing list")
        XCTAssertTrue(app.textFields["newTask"].waitForExistence(timeout: 5), "On the packing list again")
        app.terminate()
    }

    /// The longest bottom button, in French, with larger text: it wraps instead of being cut.
    func testBottomButtonInFrench() {
        lang = "fr"
        app.launchArguments = ["-demo", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        app.tripTabs.element(boundBy: 4).tap()
        let lists = app.segmentedControls["listPart"]
        XCTAssertTrue(lists.waitForExistence(timeout: 5), "Checklist, Packing and Shopping switch")
        lists.buttons.element(boundBy: 1).tap()
        openTool("wardrobeEntry", "Plan outfits on the packing list")
        XCTAssertTrue(tapWhenReady(app.buttons["planOutfits"]), "The wardrobe opens")
        XCTAssertTrue(app.buttons["suggestOutfits"].waitForExistence(timeout: 5), "What to plan for")
        pause(1); shot("24-wardrobe-plan-large")
        app.buttons["suggestOutfits"].tap()
        let pack = app.buttons["packOutfits"]
        XCTAssertTrue(pack.waitForExistence(timeout: 15), "Add to packing")
        XCTAssertGreaterThanOrEqual(pack.frame.minX, 12); XCTAssertLessThanOrEqual(pack.frame.maxX, app.frame.width - 12)
        pause(1); shot("25-wardrobe-outfits-large")
        app.terminate()
    }

    /// Relatives who follow without joining (travel #131): the owner looks at exactly what they'll see and sends it,
    /// then changes and removes it; and the other side, a trip I follow and one whose access has ended.
    func testGuests() {
        lang = "en"
        app.launchArguments = ["-demo", "-guestTrips", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["trip-1"].waitForExistence(timeout: 15), "Trips wallet")
        let followed = app.buttons["shared-601"], ended = app.buttons["shared-602"]
        for _ in 0..<5 where !(ended.exists && ended.isHittable) { app.swipeUp() }
        pause(1); shot("60-guest-trips")
        XCTAssertTrue(tapWhenReady(followed), "A trip I follow")
        XCTAssertTrue(app.descendants(matching: .any)["guestTrip"].firstMatch.waitForExistence(timeout: 5), "Its days")
        pause(1); shot("61-guest-view")
        app.buttons["closeShared"].tap()
        XCTAssertTrue(tapWhenReady(ended), "One that ended")
        XCTAssertTrue(app.staticTexts["sharedEnded"].waitForExistence(timeout: 5), "Nothing of it shows")
        pause(1); shot("62-guest-ended")
        app.buttons["closeShared"].tap()
        pause(1)

        let pass = app.buttons["trip-1"]
        // Under the status bar it already counts as hittable, and a tap there scrolls the page instead.
        for _ in 0..<6 where !(pass.exists && pass.isHittable && pass.frame.minY > 70) { app.swipeDown() }
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        tab("Trip").tap()
        XCTAssertTrue(tapWhenReady(app.buttons["trip-People"]), "People")
        let add = app.buttons["addGuest"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "Share with a relative")
        reveal(add)
        pause(1); shot("63-guests-people")
        add.tap()
        let email = app.textFields["guestEmail"]
        XCTAssertTrue(email.waitForExistence(timeout: 5), "Who and what they see")
        app.buttons["previewGuest"].tap()
        let error = app.staticTexts["guestError"]
        for _ in 0..<4 where !error.exists { app.swipeUp() }
        XCTAssertTrue(error.exists, "An address is missing")
        for _ in 0..<4 where !email.isHittable { app.swipeDown() }
        email.tap(); email.typeText("rosa@example.com")
        app.textFields["guestName"].tap(); app.textFields["guestName"].typeText("Grandma Rosa\n")
        pause(1); shot("64-guest-form")
        app.buttons["previewGuest"].tap()
        XCTAssertTrue(app.buttons["sendGuest"].waitForExistence(timeout: 5), "Exactly what they'll see")
        pause(1); shot("65-guest-preview")
        app.buttons["sendGuest"].tap()
        XCTAssertTrue(app.staticTexts["guestSent"].waitForExistence(timeout: 5), "Sent")
        pause(1); shot("66-guest-sent")
        app.buttons["guestDone"].tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'guest-'")).firstMatch
        XCTAssertTrue(tapWhenReady(row), "On the list")
        let remove = app.buttons["removeGuest"]
        for _ in 0..<5 where !(remove.exists && remove.isHittable) { app.swipeUp() }
        pause(1); shot("67-guest-edit")
        remove.tap()
        pause(1); shot("68-guest-remove")
        app.buttons.matching(NSPredicate(format: "label == 'Remove access' AND identifier != 'removeGuest'")).firstMatch.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "Gone from the list")
    }

    /// Lists › Packing › Packing for a child: the quantities for the youngest, added and undone. Then Plan › a day: something
    /// to do that day is added, renamed, ticked and deleted.
    func testChildPackingAndDayChecklist() {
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

        openTool("packingEntry", "Packing for a child on the packing list")
        XCTAssertTrue(app.buttons["packingPreview"].waitForExistence(timeout: 5), "Who, how old and what kind of trip")
        pause(1); shot("50-child-packing")
        app.buttons["packingPreview"].tap()
        XCTAssertTrue(app.buttons["packingAdd"].waitForExistence(timeout: 8), "The quantities")
        let shirts = app.steppers.firstMatch
        XCTAssertTrue(shirts.waitForExistence(timeout: 5), "A number to change")
        shirts.buttons.element(boundBy: 1).tap()
        pause(1); shot("51-child-packing-quantities")
        app.buttons["packingAdd"].tap()
        XCTAssertTrue(app.staticTexts["packingAdded"].waitForExistence(timeout: 8), "What was added")
        pause(1); shot("52-child-packing-added")
        XCTAssertTrue(tapWhenReady(app.buttons["packingUndo"]), "Undo")
        XCTAssertTrue(app.staticTexts["packingUndone"].waitForExistence(timeout: 8), "Undone")
        XCTAssertTrue(tapWhenReady(app.buttons["openPackingList"]), "Back to the packing list")
        XCTAssertTrue(app.textFields["newTask"].waitForExistence(timeout: 5), "On the packing list again")

        tab("Plan").tap()
        XCTAssertTrue(tapWhenReady(app.buttons["day-2"], timeout: 8), "A day")
        pause(1)
        let add = app.buttons["addDayTask"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "To do this day, under the day's plans")
        for _ in 0..<4 where !add.isHittable { app.swipeUp() }
        add.tap()
        let title = app.descendants(matching: .any)["taskTitle"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), "What to do")
        title.tap(); title.typeText("Book the boat")
        app.buttons["saveTask"].tap()
        let task = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'editDayTask-'")).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 8), "On the day")
        pause(1); shot("53-day-checklist")
        for _ in 0..<4 where !task.isHittable { app.swipeUp() }
        task.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Its words and date")
        pause(1); shot("54-edit-task")
        title.tap(); title.typeText(" tour")
        app.buttons["saveTask"].tap()
        XCTAssertTrue(app.buttons["saveTask"].waitForNonExistence(timeout: 8), "Renamed")
        XCTAssertTrue(tapWhenReady(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'dayTask-'")).firstMatch), "Tick it")
        pause(1); shot("55-day-checklist-done")
        XCTAssertTrue(tapWhenReady(task), "Open it again")
        XCTAssertTrue(tapWhenReady(app.buttons["deleteTask"]), "Delete")
        XCTAssertTrue(tapWhenReady(app.buttons["confirmDeleteTask"].firstMatch), "Sure")
        XCTAssertTrue(task.waitForNonExistence(timeout: 8), "Gone from the day")
        app.terminate()
    }

    /// Ask: how much is left, then one more cost tried out and kept, with nothing recorded.
    func testAskAboutMoney() {
        lang = "en"
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        openAsk()
        XCTAssertTrue(tapWhenReady(app.buttons["askBalance"]), "How much is left")
        XCTAssertTrue(app.descendants(matching: .any)["moneyLeft"].firstMatch.waitForExistence(timeout: 8), "The amount")
        pause(1); shot("66-money-left")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["askAfford"]), "Can we afford it")
        let more = app.buttons["affordMore"]
        XCTAssertTrue(more.waitForExistence(timeout: 8), "A cost to try")
        for _ in 0..<3 where !more.isHittable { app.swipeUp() }
        more.tap(); more.tap()
        pause(1); shot("67-afford")
        let keep = app.buttons["keepTest"]
        for _ in 0..<4 where !keep.isHittable { app.swipeUp() }
        keep.tap()
        XCTAssertTrue(app.descendants(matching: .any)["costTest"].firstMatch.waitForExistence(timeout: 5), "Kept on the Ask screen")
        pause(1); shot("68-kept")
        app.terminate()
    }

    /// Suggestions (#32): the cards on Today, a swap on a day that changes meanwhile, the original plan back, and the choices.
    func testSuggestions() {
        lang = "en"
        app.launchArguments = ["-demo", "-suggestions", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        let rain = app.buttons["reviewCard-c_demo_rain"]
        XCTAssertTrue(rain.waitForExistence(timeout: 8), "The rainy day")
        for _ in 0..<4 where !rain.isHittable { app.swipeUp() }
        pause(1); shot("120-suggestions")
        rain.tap()

        let apply = app.buttons["suggestionApply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 8), "The swap")
        pause(1); shot("121-suggestion-review")
        app.swipeUp()
        pause(1); shot("122-suggestion-review-end")
        // Somebody adds a plan to that day meanwhile: nothing moves, and it's looked at again.
        apply.tap()
        XCTAssertTrue(app.descendants(matching: .any)["suggestionChanged"].firstMatch.waitForExistence(timeout: 8), "The day changed")
        pause(1); shot("123-suggestion-changed")
        XCTAssertTrue(tapWhenReady(apply), "Apply")
        XCTAssertTrue(app.descendants(matching: .any)["suggestionDone"].firstMatch.waitForExistence(timeout: 8), "Day updated")
        pause(1); shot("124-suggestion-done")
        let undo = app.buttons["suggestionUndo"]
        for _ in 0..<4 where !undo.isHittable { app.swipeUp() }
        undo.tap()
        XCTAssertTrue(apply.waitForExistence(timeout: 8), "The original plan is back")
        app.buttons["closeSuggestion"].tap()

        // The hotel night that's missing opens the bookings; the full day opens the plan.
        let bookings = app.buttons["cardBookings-c_demo_gap"], full = app.buttons["cardDay-c_demo_rest"]
        XCTAssertTrue(bookings.waitForExistence(timeout: 5), "Open bookings")
        for _ in 0..<4 where !full.isHittable { app.swipeUp() }
        pause(1); shot("125-suggestions-more")

        let choose = app.buttons["Choose"].firstMatch
        for _ in 0..<4 where !choose.isHittable { app.swipeDown() }
        choose.tap()
        let on = app.switches["tripSuggestions"].firstMatch
        XCTAssertTrue(on.waitForExistence(timeout: 8), "Choices")
        pause(1); shot("126-suggestion-choices")
        app.swipeUp()
        pause(1); shot("127-quiet-hours")
        app.swipeDown()
        // On the knob itself, as in Money alerts, and checked here: a tap that doesn't flip it fails at the switch.
        on.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        pause(1)
        XCTAssertEqual(on.value as? String, "0", "Switched off")
        app.buttons["closeChoices"].tap()
        XCTAssertTrue(app.buttons["suggestionsEmpty"].waitForExistence(timeout: 8), "Off, with a way back on")
        pause(1); shot("128-suggestions-off")
        app.terminate()
    }

    /// Holidays and closures (#106): the way in on Today, one plan, a time that's taken, the move and its undo.
    func testClosures() {
        lang = "en"
        app.launchArguments = ["-demo", "-closures", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        let now = app.buttons["closuresNow"]
        XCTAssertTrue(now.waitForExistence(timeout: 8), "Plans to check, on Today")
        for _ in 0..<4 where !now.isHittable { app.swipeUp() }
        pause(1); shot("110-closures-today")
        now.tap()

        let museum = app.buttons["closure-4"].firstMatch
        XCTAssertTrue(museum.waitForExistence(timeout: 8), "The closed museum")
        pause(1); shot("111-closures")
        // A booking never moves: no other day is offered.
        app.buttons["closure-7"].firstMatch.tap()
        XCTAssertTrue(app.buttons["closureDone"].waitForExistence(timeout: 5), "A booked plan")
        XCTAssertFalse(app.buttons["closurePreview"].exists, "It stays where it is")
        pause(1); shot("112-closure-booked")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(tapWhenReady(museum), "Back on the list")
        XCTAssertTrue(app.descendants(matching: .any)["closureReason"].firstMatch.waitForExistence(timeout: 5), "Why")
        pause(1); shot("113-closure-warning")
        XCTAssertTrue(tapWhenReady(app.buttons["closurePreview"]), "Preview another day")
        XCTAssertTrue(app.buttons["closureMove"].waitForExistence(timeout: 5), "The day as it will look")
        pause(1); shot("114-closure-preview")
        app.buttons["closureMove"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["closureMoved"].firstMatch.waitForExistence(timeout: 8), "Plan moved")
        pause(1); shot("115-closure-moved")
        let undo = app.buttons["closureUndo"]
        for _ in 0..<4 where !undo.isHittable { app.swipeUp() }
        undo.tap()

        // Again, on a day where that time is taken.
        XCTAssertTrue(tapWhenReady(museum), "Undone: the warning is back")
        XCTAssertTrue(tapWhenReady(app.buttons["closurePreview"]), "Preview")
        XCTAssertTrue(tapWhenReady(app.descendants(matching: .any)["closureDate"].firstMatch), "Another day")
        XCTAssertTrue(tapWhenReady(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Apr 26'")).firstMatch), "Monday 26 April")
        XCTAssertTrue(tapWhenReady(app.buttons["closureMove"]), "Move")
        XCTAssertTrue(app.descendants(matching: .any)["closureClash"].firstMatch.waitForExistence(timeout: 8), "That time is taken")
        pause(1); shot("116-closure-taken")
        app.buttons["closureTry"].firstMatch.tap()
        XCTAssertTrue(tapWhenReady(app.buttons["closureMove"]), "The time offered instead")
        XCTAssertTrue(tapWhenReady(app.buttons["closureDay"], timeout: 8), "View this day")
        XCTAssertTrue(app.navigationBars.matching(NSPredicate(format: "identifier CONTAINS 'April 26'")).firstMatch.waitForExistence(timeout: 8), "The plan opens on that day")
        pause(1); shot("117-closure-day")
        app.terminate()
    }

    /// Money alerts (#109): what needs a look on Today, the three parts, the settings, and the way in on Money.
    func testMoneyAlerts() {
        lang = "en"
        app.launchArguments = ["-demo", "-moneyAlerts", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        let now = app.buttons["moneyNow-pace"]
        XCTAssertTrue(now.waitForExistence(timeout: 8), "Over today's target, on Today")
        for _ in 0..<4 where !now.isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["moneyNow-rate"].exists, "The dollar moved")
        pause(1); shot("100-money-today")
        // Scrolled down, the tab bar is small; back up, it has all its tabs.
        for _ in 0..<4 where !(tab("Money").exists && tab("Money").isHittable) { app.swipeDown() }
        tab("Money").tap()
        let entry = app.buttons["moneyAlerts"]
        XCTAssertTrue(entry.waitForExistence(timeout: 8), "Money alerts on the Money tab")
        reveal(entry)
        pause(1); shot("101-money-entry")
        entry.tap()

        let head = app.descendants(matching: .any)["moneyHead"].firstMatch
        XCTAssertTrue(head.waitForExistence(timeout: 8), "Over today's target")
        XCTAssertTrue(head.label.contains("320"), "By how much")
        pause(1); shot("102-money-spending")
        let kinds = app.segmentedControls["moneyKinds"]
        kinds.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["Dollar up 2.7%"].waitForExistence(timeout: 5) || head.label.contains("Dollar up"), "The dollar moved")
        pause(1); shot("103-money-dollar")
        kinds.buttons.element(boundBy: 2).tap()
        XCTAssertTrue(app.buttons["moneyToBudget"].waitForExistence(timeout: 5), "Balances")
        pause(1); shot("104-money-balances")

        XCTAssertTrue(tapWhenReady(app.buttons["moneySettings"]), "Alert settings")
        let dollar = app.switches["on-rate"].firstMatch
        XCTAssertTrue(dollar.waitForExistence(timeout: 5), "One switch for each kind")
        pause(1); shot("105-money-settings")
        dollar.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["moneySave"]), "Save")
        XCTAssertTrue(app.descendants(matching: .any)["moneySaved"].firstMatch.waitForExistence(timeout: 8), "Alerts saved")
        pause(1); shot("106-money-saved")
        for _ in 0..<4 where !app.buttons["moneyToBudget"].isHittable { app.swipeUp() }
        app.buttons["moneyToBudget"].tap()
        XCTAssertTrue(app.segmentedControls["moneyTabs"].buttons.element(boundBy: 1).waitForExistence(timeout: 8), "The budget")
        XCTAssertTrue(app.segmentedControls["moneyTabs"].buttons.element(boundBy: 1).isSelected, "On its balances")
        app.terminate()
    }

    /// The trip's forecast from Ask: untick one thing, add the rest, take it back, add again and open Packing.
    func testWeatherAndPacking() {
        lang = "en"
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        openAsk()
        XCTAssertTrue(tapWhenReady(app.buttons["forecastEntry"]), "Weather and packing")
        let umbrella = app.buttons["forecast-umbrella"]
        XCTAssertTrue(umbrella.waitForExistence(timeout: 8), "What to pack")
        pause(1); shot("72-forecast")
        for _ in 0..<4 where !umbrella.isHittable { app.swipeUp() }
        umbrella.tap()
        let add = app.buttons["addForecast"]
        for _ in 0..<4 where !add.isHittable { app.swipeUp() }
        pause(1); shot("73-forecast-items")
        add.tap()
        let undo = app.buttons["undoForecast"]
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "Added, with Undo")
        pause(1); shot("74-forecast-added")
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 8), "Taken back")
        for _ in 0..<4 where !add.isHittable { app.swipeUp() }
        add.tap()
        let open = app.buttons["openPacking"]
        XCTAssertTrue(open.waitForExistence(timeout: 8), "Open Packing")
        for _ in 0..<4 where !open.isHittable { app.swipeUp() }
        open.tap()
        XCTAssertTrue(app.textFields["newTask"].waitForExistence(timeout: 8), "The packing list")
        XCTAssertTrue(app.segmentedControls["listPart"].buttons["Packing"].isSelected, "Packing, not another list")
        pause(1); shot("75-forecast-packing")
        app.terminate()
    }

    /// The suggestions of an answer: untick one, change another's date, add the rest together, and take them back.
    func testPickSuggestedTasks() {
        lang = "en"
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        openAsk()
        let field = app.textFields["askField"].waitForExistence(timeout: 5) ? app.textFields["askField"] : app.textViews["askField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Ask field")
        field.tap(); field.typeText("Add a to-do to book car seats")
        app.buttons["askSend"].tap()
        let add = app.buttons["addPicks"]
        XCTAssertTrue(add.waitForExistence(timeout: 15), "The suggestions to pick from")
        XCTAssertTrue(add.label.contains("3"), "All ticked at first")
        pause(1); shot("69-picks")
        for _ in 0..<3 where !add.isHittable { app.swipeUp() }
        app.buttons["pick-1"].tap()
        XCTAssertTrue(add.label.contains("2"), "One unticked")
        app.buttons["editPick-0"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pickTitle"].firstMatch.waitForExistence(timeout: 5), "Its details")
        pause(1); shot("70-pick-edit")
        app.buttons["donePick"].tap()
        XCTAssertTrue(tapWhenReady(add), "Add the ticked ones")
        let undo = app.buttons["undoPicks"]
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "Added, with a way back")
        pause(1); shot("71-picks-added")
        for _ in 0..<3 where !undo.isHittable { app.swipeUp() }
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 8), "Taken back")
        app.terminate()
    }

    /// Money › Balances: who owes whom, settled and undone. Then a dinner split two ways, seen in the list, and deleted.
    func testSplitAndSettle() {
        lang = "en"
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_BR"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        tab("Money").tap()
        let parts = app.segmentedControls["moneyTabs"]
        XCTAssertTrue(parts.waitForExistence(timeout: 8), "Expenses and Balances switch")
        reveal(parts)
        parts.buttons.element(boundBy: 1).tap()

        // The phone's region is Brazil: Pix is only offered when the trip's money is in reais.
        let settle = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'settle-'")).firstMatch
        XCTAssertTrue(settle.waitForExistence(timeout: 5), "Who owes whom")
        pause(1); shot("60-balances")
        // Pix: the code to copy, then on to writing the payment down.
        let pix = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pix-'")).firstMatch
        XCTAssertTrue(pix.waitForExistence(timeout: 5), "Pay with Pix, for a trip in reais")
        reveal(pix)
        pix.tap()
        XCTAssertTrue(app.buttons["pixCopy"].waitForExistence(timeout: 8), "The code to pay with")
        app.buttons["pixToggleQR"].tap()
        XCTAssertTrue(app.images["pixQR"].waitForExistence(timeout: 5), "And as a QR code")
        pause(1); shot("64-pix")
        for _ in 0..<3 where !app.buttons["pixPaid"].isHittable { app.swipeUp() }
        app.buttons["pixPaid"].tap()
        XCTAssertTrue(app.buttons["markSettled"].waitForExistence(timeout: 8), "Then it's written down by hand")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["markSettled"].waitForNonExistence(timeout: 5), "Nothing recorded yet")
        let myKey = app.buttons["pixKey"]
        reveal(myKey)
        myKey.tap()
        XCTAssertTrue(app.textFields["pixKeyField"].waitForExistence(timeout: 5), "My own key")
        pause(1); shot("65-pix-key")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.textFields["pixKeyField"].waitForNonExistence(timeout: 5), "Closed")
        for _ in 0..<3 where !settle.isHittable { app.swipeDown() }
        settle.tap()
        XCTAssertTrue(app.buttons["markSettled"].waitForExistence(timeout: 5), "How much was paid, and when")
        pause(1); shot("61-settle")
        app.buttons["markSettled"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["allEven"].firstMatch.waitForExistence(timeout: 8), "Everyone is even")
        pause(1); shot("62-settled")
        let undo = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'undoSettle-'")).firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "The settle-up can be undone")
        reveal(undo)
        undo.tap()
        XCTAssertTrue(settle.waitForExistence(timeout: 8), "Owed again")

        for _ in 0..<3 where !parts.isHittable { app.swipeDown() }
        reveal(parts)
        parts.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["addExpense"].firstMatch), "New expense")
        let title = app.textFields["expenseTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "What it was")
        title.tap(); title.typeText("Pizza by the lake")
        let amount = app.textFields["expenseAmount"]
        amount.tap(); amount.typeText("100")
        let owes = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'owes-'")).firstMatch
        // Dragged by the left edge: a swipe from the middle starts on the Paid with picker and doesn't scroll the form.
        for _ in 0..<6 where !(owes.exists && owes.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.2)))
        }
        XCTAssertTrue(owes.exists, "Who owes whom for it, before saving")
        pause(1); shot("63-split-expense")
        app.buttons["saveExpense"].tap()
        XCTAssertTrue(app.buttons["saveExpense"].waitForNonExistence(timeout: 8), "Saved")
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'expense-' AND label CONTAINS 'Pizza by the lake'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "In the list")
        reveal(row)
        row.tap()
        XCTAssertTrue(app.buttons["editExpense"].waitForExistence(timeout: 5), "Its details")
        pause(1); shot("64-expense")
        for _ in 0..<3 where !app.buttons["deleteExpense"].isHittable { app.swipeUp() }
        app.buttons["deleteExpense"].firstMatch.tap()
        XCTAssertTrue(tapWhenReady(app.buttons["confirmDeleteExpense"].firstMatch), "Sure")
        XCTAssertTrue(row.waitForNonExistence(timeout: 8), "Gone")
        app.terminate()
    }

    /// Finding a stop near a plan (#148): no matches, a place with a rating and one without, adding it and undoing.
    func testFindPlace() {
        lang = "en"
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        tab("Plan").tap()
        XCTAssertTrue(tapWhenReady(app.buttons["day-2"], timeout: 8), "The day with a lunch at 12:30")
        pause(1)
        let entry = app.buttons["findPlace"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "Find a nearby place under the day's plans")
        for _ in 0..<4 where !entry.isHittable { app.swipeUp() }
        pause(1); shot("70-place-entry")
        entry.tap()

        let name = app.textFields["spotName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "Find a place")
        name.tap(); name.typeText("zzz\n")
        XCTAssertTrue(app.buttons["widerSearch"].waitForExistence(timeout: 8), "Nothing found: look further out")
        pause(1); shot("71-place-none")
        name.tap(); name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "\n")
        let first = app.buttons["spot-1"]
        XCTAssertTrue(first.waitForExistence(timeout: 8), "Cafes nearby")
        pause(1); shot("72-place-results")

        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'spot-' AND label CONTAINS 'Corner Bakery'")).firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["spotNoScore"].waitForExistence(timeout: 8), "No rating, no stars")
        pause(1); shot("73-place-no-rating")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5), "Back on the same results")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'spot-' AND label CONTAINS 'Palm Court'")).firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["spotScore"].waitForExistence(timeout: 8), "The score and whose it is")
        pause(1); shot("74-place-details")
        XCTAssertTrue(tapWhenReady(app.buttons["chooseTime"]), "Choose a time")
        XCTAssertTrue(app.buttons["addSpot"].waitForExistence(timeout: 5), "Day and time")
        pause(1); shot("75-place-time")
        app.buttons["addSpot"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["spotAdded"].waitForExistence(timeout: 8), "Added as an idea")
        pause(1); shot("76-place-added")
        XCTAssertTrue(tapWhenReady(app.buttons["undoSpot"]), "Undo addition")
        XCTAssertTrue(name.waitForExistence(timeout: 8), "Undone, back on the search")
        app.terminate()
    }

    /// Plan a similar trip (#117) from an ended one: what carries over, a return before the departure, a missing age, the new trip.
    func testPlanAgain() {
        lang = "en"
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let pass = app.buttons["trip-7"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "The trip that ended")
        for _ in 0..<4 where !pass.isHittable { app.swipeUp() }
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["passReview"], timeout: 8), "Its review")
        let entry = app.buttons["planAgain"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "Plan a similar trip")
        for _ in 0..<12 where !entry.isHittable { app.swipeUp() }
        pause(1); shot("80-again-entry")
        entry.tap()

        XCTAssertTrue(app.buttons["keepGroup"].waitForExistence(timeout: 8), "What should carry over?")
        pause(1); shot("81-again-keep")
        let money = app.buttons["keepBudget"]
        for _ in 0..<4 where !money.isHittable { app.swipeUp() }
        money.tap()
        XCTAssertTrue(tapWhenReady(app.buttons["againNext"]), "Choose new dates")
        let place = app.textFields["againPlace"]
        XCTAssertTrue(place.waitForExistence(timeout: 5), "Your new trip")
        place.tap(); place.typeText("Madrid\n")
        pause(1); shot("82-again-new")
        XCTAssertTrue(tapWhenReady(app.buttons["againCreate"]), "Create without the ages")
        XCTAssertTrue(app.staticTexts["Choose each child's age."].waitForExistence(timeout: 5), "The ages are asked again")
        for i in 0..<2 {
            let age = app.descendants(matching: .any).matching(identifier: "againAge-\(i)").firstMatch
            for _ in 0..<4 where !age.isHittable { app.swipeUp() }
            age.tap()
            XCTAssertTrue(tapWhenReady(app.buttons["\(i + 3) years"].firstMatch, timeout: 5), "An age")
            pause(1)
        }
        pause(1); shot("83-again-ages")
        XCTAssertTrue(tapWhenReady(app.buttons["againCreate"]), "Create the new trip")
        XCTAssertTrue(app.buttons["openAgain"].waitForExistence(timeout: 8), "New trip created")
        pause(1); shot("84-again-made")
        app.buttons["again-days"].firstMatch.tap()
        XCTAssertTrue(tab("Plan").waitForExistence(timeout: 15), "The new trip opens")
        pause(2); shot("85-again-days")
        XCTAssertTrue(tab("Plan").isSelected, "On its days")
    }

    /// Flight reminders (#110) from the flight's page: no travel time, the sum, saved, already checked in, off.
    func testFlightReminders() {
        lang = "en"
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        tab("Plan").tap()
        XCTAssertTrue(tapWhenReady(app.segmentedControls["planPart"].buttons.element(boundBy: 1), timeout: 8), "Its bookings")
        XCTAssertTrue(tapWhenReady(app.buttons["booking-1"], timeout: 8), "The flight")
        let entry = app.buttons["flightReminders"]
        XCTAssertTrue(entry.waitForExistence(timeout: 8), "Flight reminders on the flight's page")
        for _ in 0..<4 where !entry.isHittable { app.swipeUp() }
        pause(1); shot("90-reminders-entry")
        entry.tap()

        XCTAssertTrue(app.descendants(matching: .any)["checkinState"].firstMatch.waitForExistence(timeout: 8), "When check-in opens")
        pause(1); shot("91-reminders-main")
        XCTAssertTrue(tapWhenReady(app.buttons["planLeave"]), "Plan when to leave")
        XCTAssertTrue(tapWhenReady(app.buttons["saveReminders"]), "Save without a travel time")
        let wrong = app.staticTexts["travelWrong"]
        XCTAssertTrue(wrong.waitForExistence(timeout: 5), "It asks how long the way takes")
        pause(1); shot("92-reminders-missing")
        let travel = app.textFields["travelMin"]
        for _ in 0..<4 where !travel.isHittable { app.swipeDown() }
        travel.tap(); travel.typeText("50")
        XCTAssertTrue(app.staticTexts["remindersSum"].waitForExistence(timeout: 5), "The sum")
        XCTAssertTrue(app.staticTexts["remindersSum"].label.contains("05:25"), "08:15 minus 2 h 50")
        app.buttons["keyboardDone"].tap()
        pause(1); shot("93-reminders-form")
        XCTAssertTrue(tapWhenReady(app.buttons["saveReminders"]), "Save both")
        XCTAssertTrue(app.descendants(matching: .any)["remindersSet"].firstMatch.waitForExistence(timeout: 8), "Reminders set")
        pause(1); shot("94-reminders-set")
        app.buttons["remindersDone"].tap()

        XCTAssertTrue(tapWhenReady(entry, timeout: 8), "Open them again")
        XCTAssertTrue(app.descendants(matching: .any)["leaveBy"].firstMatch.waitForExistence(timeout: 8), "The departure day")
        XCTAssertTrue(tapWhenReady(app.buttons["checkedIn"]), "Already checked in")
        XCTAssertTrue(app.buttons["remindersPass"].waitForExistence(timeout: 5), "The boarding pass is next")
        pause(1); shot("95-reminders-checked")
        let off = app.buttons["remindersOff"]
        reveal(off)
        off.tap()
        XCTAssertTrue(app.staticTexts["No reminders for this flight."].waitForExistence(timeout: 5), "Turned off")
        pause(1); shot("96-reminders-off")
    }

    /// Plan › a day › Family rest and places: a nap for the youngest, a new time for the lunch it overlaps, undo, and places nearby.
    func testFamilyDay() {
        lang = "en"
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        tab("Plan").tap()
        XCTAssertTrue(tapWhenReady(app.buttons["day-2"], timeout: 8), "The day with a lunch at 12:30")
        pause(1)

        let entry = app.buttons["familyEntry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "Family rest and places under the day's plans")
        for _ in 0..<4 where !entry.isHittable { app.swipeUp() }
        entry.tap()
        XCTAssertTrue(tapWhenReady(app.buttons["addRest"]), "Add a nap or rest")
        XCTAssertTrue(app.buttons["saveRest"].waitForExistence(timeout: 5), "13:00 to 15:00 for the youngest")
        pause(1); shot("30-family-rest")
        app.buttons["saveRest"].tap()
        XCTAssertTrue(app.buttons["findPlaces"].waitForExistence(timeout: 8), "Back on Family")
        pause(1); shot("31-family")

        app.buttons["findPlaces"].tap()
        XCTAssertTrue(tapWhenReady(app.buttons["searchPlaces"]), "Show matching places")
        let unsure = app.switches["showUnsure"]
        for _ in 0..<4 where !unsure.exists { app.swipeUp() }
        XCTAssertTrue(unsure.waitForExistence(timeout: 8), "Places the map says nothing about are left out until asked for")
        pause(1); shot("32-family-places")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["closeFamily"]), "Close Family")

        let review = app.buttons["reviewDay"]
        for _ in 0..<4 where !review.isHittable { app.swipeDown() }
        XCTAssertTrue(tapWhenReady(review), "The lunch overlaps the nap")
        XCTAssertTrue(app.buttons["applyDay"].waitForExistence(timeout: 5), "A new time to review")
        pause(1); shot("33-family-review")
        app.buttons["applyDay"].tap()
        XCTAssertTrue(app.buttons["undoDay"].waitForExistence(timeout: 8), "Moved after the review")
        pause(1); shot("34-family-moved")
        app.buttons["undoDay"].tap()
        XCTAssertTrue(app.buttons["reviewDay"].waitForExistence(timeout: 8), "Undone: the overlap is back")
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
        pause(1); shot("40-price-watch")
        let stop = app.buttons["stopWatch"]
        for _ in 0..<5 where !(stop.exists && stop.isHittable) { app.swipeUp(); pause(0.5) }
        shot("41-price-watch-more")
        XCTAssertTrue(tapWhenReady(stop), "Stop this watch")
        XCTAssertTrue(app.buttons["confirmStop"].waitForExistence(timeout: 5), "What stopping means")
        pause(1); shot("42-price-watch-stop")
        app.buttons["confirmStop"].tap()
        XCTAssertTrue(stop.waitForNonExistence(timeout: 8), "Stopped")
        let start = app.buttons["startWatch"]
        for _ in 0..<5 where !(start.exists && start.isHittable) { app.swipeDown(); pause(0.5) }
        shot("43-price-watch-stopped")
        XCTAssertTrue(tapWhenReady(start), "Start it again")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["newWatch"]), "New watch")
        XCTAssertTrue(app.buttons["watchFrom"].waitForExistence(timeout: 5), "The form")
        app.buttons["saveWatch"].tap()
        XCTAssertTrue(any["watchProblem"].firstMatch.waitForExistence(timeout: 5), "Says what's missing")
        pause(1); shot("44-price-watch-form")
        app.terminate()
    }

    /// Scrolls slowly until it's clear of the Ask bar and the tab bar: under them it still counts as hittable, and a tap goes to the bar.
    func reveal(_ e: XCUIElement) {
        for _ in 0..<10 where !(e.exists && e.isHittable && e.frame.maxY < app.frame.height * 0.82) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.38)), withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        pause(0.4)
    }

    /// Build 148 feedback: pulling down refreshes the trip instead of closing it, the profile picture opens a drawer, and a
    /// store's link fills in what to buy and shows in Money.
    func feedback148(_ language: String, _ locale: String) {
        lang = language
        app.launchArguments = ["-demo", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        XCTAssertTrue(tapWhenReady(app.buttons["accountMenu"], timeout: 15), "Profile picture")
        XCTAssertTrue(app.buttons["openProfile"].waitForExistence(timeout: 5), "The drawer")
        pause(1); shot("150-drawer")
        app.buttons["closeDrawer"].tap()
        XCTAssertTrue(app.buttons["openProfile"].waitForNonExistence(timeout: 5), "Close puts it away")
        app.buttons["accountMenu"].tap()
        XCTAssertTrue(app.buttons["openProfile"].waitForExistence(timeout: 5))
        pause(0.6)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["openProfile"].waitForNonExistence(timeout: 5), "So does a tap beside it")

        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Today")
        pause(1)
        for i in 0..<5 {
            app.tripTabs.element(boundBy: i).tap()
            pause(0.8)
            for _ in 0..<2 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
                pause(1)
            }
            XCTAssertTrue(app.tripTabs.element(boundBy: i).isHittable, "Pulling down in tab \(i + 1) keeps the trip open")
            // The pass stays in the element tree under the trip, so what counts is whether it can be touched.
            XCTAssertFalse(app.buttons["openTrip"].isHittable, "Not back at the pass")
        }

        app.tripTabs.element(boundBy: 3).tap()
        let toBuy = app.buttons["budgetToBuy"]
        reveal(toBuy)
        XCTAssertTrue(toBuy.exists, "What's still to buy, in Money")
        pause(0.6); shot("151-money-to-buy")
        let before = toBuy.label
        toBuy.tap()
        XCTAssertTrue(tapWhenReady(app.buttons["addShopping"]), "It opens Shopping")
        let link = app.textFields["shopLink"]
        XCTAssertTrue(tapWhenReady(link), "The link comes first")
        link.typeText("https://shop.example.com/p/travel-pillow")
        let title = app.textFields["shopTitle"]
        expectation(for: NSPredicate(format: "value == 'Travel pillow'"), evaluatedWith: title)
        waitForExpectations(timeout: 10)
        pause(0.5); shot("152-shop-link")
        app.navigationBars.buttons.matching(NSPredicate(format: "label IN {'Add', 'Hinzufügen'}")).firstMatch.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 8), "Added")
        app.tripTabs.element(boundBy: 3).tap()
        XCTAssertTrue(toBuy.waitForExistence(timeout: 5))
        XCTAssertNotEqual(toBuy.label, before, "Money counts it right away")
        shot("153-money-after")
        app.terminate()
    }

    /// Build 151: where a tab has both, the (+) is the rightmost button and Trip is to its left.
    func testAddIsRightOfTrip() {
        lang = "en"
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        func check(_ id: String, _ name: String) {
            let add = app.buttons[id].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 8), "\(name): the (+)")
            XCTAssertTrue(app.tripButton.waitForExistence(timeout: 5), "\(name): Trip")
            pause(0.8)
            XCTAssertGreaterThanOrEqual(add.frame.minX, app.tripButton.frame.maxX, "\(name): (+) is right of Trip")
            shot("180-add-\(name)")
        }
        XCTAssertTrue(app.tripTabs.element(boundBy: 1).waitForExistence(timeout: 15), "The tabs")
        app.tripTabs.element(boundBy: 1).tap()
        check("addPlan", "days")
        app.segmentedControls.buttons["Bookings"].firstMatch.tap()
        check("addPlan", "bookings")
        app.tripTabs.element(boundBy: 3).tap()
        check("addExpense", "money")
        app.tripTabs.element(boundBy: 4).tap()
        app.segmentedControls.buttons["Shopping"].firstMatch.tap()
        check("addShopping", "shopping")
        app.terminate()
    }

    /// Build 151's feedback: the system's tab bar with AI in the middle, adding to a list several times from the top, the
    /// suggestions folded away under it, and the trip's budget changed from Money. Then packing by kind.
    func feedback151(_ language: String, _ locale: String, add: [String: String]) {
        lang = language
        app.launchArguments = ["-demo", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")

        XCTAssertEqual(app.tripTabs.count, 5, "Five tabs")
        XCTAssertEqual(app.tripTabs.element(boundBy: 2).frame.midX, app.frame.midX, accuracy: 12, "AI in the middle")

        // Two items without touching the field again in between.
        app.tripTabs.element(boundBy: 4).tap()
        let part = app.segmentedControls["listPart"], field = app.textFields["newTask"]
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Add a to-do")
        XCTAssertLessThan(field.frame.minY - part.frame.maxY, 48, "Right under the picker")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "The keyboard waits to be asked for")
        pause(1); shot("190-checklist")
        field.tap()
        field.typeText("Label the suitcases\n")
        expectation(for: NSPredicate(format: "NOT (value CONTAINS 'Label')"), evaluatedWith: field)
        waitForExpectations(timeout: 8)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Still typing after adding")
        field.typeText("Water the plants\n")
        expectation(for: NSPredicate(format: "NOT (value CONTAINS 'Water')"), evaluatedWith: field)
        waitForExpectations(timeout: 8)
        // Dragging the list down puts the keyboard away, and the tab bar is back.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "The keyboard is put away")
        pause(1)
        for title in ["Label the suitcases", "Water the plants"] {
            // The whole row is one button, with what it says as its label.
            let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'editTask-' AND label CONTAINS %@", title)).firstMatch
            XCTAssertTrue(app.scrollDown(to: row), "\(title) is on the list")
        }
        shot("191-checklist-added")
        let accept = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'acceptSuggestion-'")).firstMatch
        XCTAssertFalse(accept.exists, "Suggestions stay folded")

        // The budget: change it in its own sheet, and every number follows.
        app.tripTabs.element(boundBy: 3).tap()
        let total = app.staticTexts["budgetTotal"]
        XCTAssertTrue(total.waitForExistence(timeout: 8), "The limit")
        XCTAssertEqual(app.buttons["addExpense"].label, add["addExpense"], "What the (+) adds")
        let left = app.descendants(matching: .any)["budgetLeft"].firstMatch
        let before = (total.label, left.label)
        pause(1); shot("192-money")
        XCTAssertTrue(tapWhenReady(app.buttons["editBudget"]), "Edit budget")
        let amount = app.textFields["budgetAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5), "The amount")
        // It opens picked, so typing replaces it.
        pause(1); amount.typeText("61000")
        XCTAssertEqual(amount.value as? String, "61000", "Typing replaced the old amount")
        XCTAssertTrue(app.buttons["saveBudget"].isHittable, "Save above the keyboard")
        shot("193-budget-sheet")
        app.buttons["saveBudget"].tap()
        XCTAssertTrue(amount.waitForNonExistence(timeout: 8), "Saved")
        pause(1)
        XCTAssertNotEqual(total.label, before.0, "The new limit")
        XCTAssertNotEqual(left.label, before.1, "What's left follows")
        shot("194-money-after")

        app.tripTabs.element(boundBy: 4).tap()
        part.buttons.element(boundBy: 2).tap()
        XCTAssertTrue(app.buttons["addShopping"].waitForExistence(timeout: 5), "Shopping")
        XCTAssertEqual(app.buttons["addShopping"].label, add["addShopping"], "What the (+) adds")
        pause(1); shot("195-shopping")

        // Packing by kind: one kind at a time, and a kind chosen for a new item instead of the automatic one.
        part.buttons.element(boundBy: 1).tap()
        let clothing = app.buttons["packFilter-clothing"], medicine = app.buttons["packFilter-medicine"]
        XCTAssertTrue(clothing.waitForExistence(timeout: 8), "The kinds on the list")
        pause(1); shot("196-packing-kinds")
        XCTAssertFalse(medicine.exists, "Only kinds that are there")
        clothing.tap()
        XCTAssertTrue(clothing.isSelected, "Clothing only")
        pause(1); shot("197-packing-clothing")
        field.tap()
        XCTAssertTrue(tapWhenReady(app.buttons["newTaskCategory"]), "A kind for the new item")
        XCTAssertTrue(tapWhenReady(app.buttons[add["medicine"] ?? ""].firstMatch, timeout: 5), "Medicine")
        pause(1); shot("198-packing-new-kind")
        if !app.keyboards.firstMatch.exists { field.tap() }
        field.typeText("Blue box\n")
        XCTAssertTrue(medicine.waitForExistence(timeout: 8), "It went under the kind chosen")
        XCTAssertFalse(clothing.isSelected, "The new item is in view")
        pause(1); shot("199-packing-added")
        app.terminate()
    }

    func testFeedback151() { feedback151("en", "en_US", add: ["addExpense": "Add expense", "addShopping": "Add to shopping", "medicine": "Medicine"]) }
    func testFeedback151German() { feedback151("de", "de_DE", add: ["addExpense": "Ausgabe hinzufügen", "addShopping": "Zur Einkaufsliste", "medicine": "Medikamente"]) }

    func testFeedback148() { feedback148("en", "en_US") }
    func testFeedback148German() { feedback148("de", "de_DE") }

    func testPriceWatch() { priceWatch("en", "en_US") }
    func testPriceWatchGerman() { priceWatch("de", "de_DE") }

    /// The AI tab (travel#145): opening it asks and sends nothing, Wardrobe is two taps from Today, and Trip comes back
    /// to the tab it was opened from.
    func aiTab(_ language: String, _ locale: String) {
        lang = language
        app.launchArguments = ["-demo", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        pause(1.5); shot("170-today-bar")

        app.tripTabs.element(boundBy: 2).tap()
        XCTAssertTrue(app.buttons["aiAsk"].waitForExistence(timeout: 5), "The AI tools")
        XCTAssertTrue(app.tripTabs.element(boundBy: 2).isSelected, "AI is selected")
        XCTAssertFalse(app.buttons["aiConsentAgree"].exists, "Nothing asked")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "No keyboard")
        pause(1); shot("171-ai-tools")

        app.buttons["aiOutfits"].tap()
        XCTAssertTrue(app.buttons["planOutfits"].waitForExistence(timeout: 8), "Wardrobe, two taps from Today")
        app.buttons["closeWardrobe"].tap()

        XCTAssertTrue(tapWhenReady(app.buttons["aiForecast"]), "Forecast")
        XCTAssertTrue(tapWhenReady(app.buttons["closeForecast"]), "And back")

        app.tripButton.tap()
        XCTAssertTrue(app.buttons["trip-People"].waitForExistence(timeout: 5), "Trip")
        pause(1); shot("172-trip-over-ai")
        app.buttons["closeTripHome"].tap()
        XCTAssertTrue(app.buttons["aiAsk"].waitForExistence(timeout: 5), "Back on AI")

        app.tripButton.tap()
        XCTAssertTrue(tapWhenReady(app.buttons["trip-concierge"]), "Concierge link")
        XCTAssertTrue(app.descendants(matching: .any)["conciergeHero"].firstMatch.waitForExistence(timeout: 5), "Goals, inside AI")
        XCTAssertTrue(app.tripTabs.element(boundBy: 2).isSelected, "In the AI tab")
        pause(1); shot("173-goals")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(tapWhenReady(app.buttons["aiChecklist"]), "Suggest a checklist")
        let agree = app.buttons["aiConsentAgree"]
        if agree.waitForExistence(timeout: 4) { agree.tap() }
        // Coming to review them: they're unfolded and on screen without looking for them.
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'acceptSuggestion-'")).firstMatch.waitForExistence(timeout: 12), "Unfolded for review")
        XCTAssertTrue(app.scrollDown(to: app.buttons["acceptAllTasks"].firstMatch), "Waiting for review")
        pause(1); shot("174-checklist-review")
        app.terminate()
    }

    func testAITab() { aiTab("en", "en_US") }
    func testAITabPortuguese() { aiTab("pt-BR", "pt_BR") }

    func testEnglish() { tour("en", "en_US", tabs: ["Today", "Plan", "AI", "Money", "Lists"]) }
    func testGerman() { tour("de", "de_DE", tabs: ["Heute", "Plan", "KI", "Kosten", "Listen"]) }
}
