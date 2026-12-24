import XCTest

/// The AI Concierge in the demo trip, slowly enough for the screen recording: the Shopping goal with its ranked
/// outlets, accepting and undoing a suggestion, a new Food goal searching and ranking, Add to day, and where the
/// suggestions wait in Shopping and the Checklist.
final class ConciergeDemoTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func pause(_ s: Double = 1.5) { Thread.sleep(forTimeInterval: s) }

    func tapWhenReady(_ e: XCUIElement, timeout: Double = 10) -> Bool {
        guard e.waitForExistence(timeout: timeout) else { return false }
        e.tap(); return true
    }

    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    func first(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    /// A slow swipe up from the lower part of the screen, clear of maps.
    func scroll(_ amount: Double = 0.4) {
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
            .press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85 - amount)), withVelocity: .slow, thenHoldForDuration: 0.1)
        pause(1)
    }

    func scrollTo(_ e: XCUIElement, tries: Int = 8) -> Bool {
        for _ in 0..<tries {
            if e.exists && e.isHittable { return true }
            scroll(0.35)
        }
        return e.exists && e.isHittable
    }

    func back() {
        let b = app.navigationBars.buttons.element(boundBy: 0)
        if b.exists { b.tap() }
        pause()
    }

    func testConcierge() throws {
        app.launchArguments = ["-demo"]
        app.launch()
        // The wallet: pull out the Miami pass, then Open trip.
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Demo trip")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens")
        pause(2)

        // Trip tab → AI Concierge
        XCTAssertTrue(tapWhenReady(app.tripButton, timeout: 5), "Trip")
        pause(2)
        shot("c01-trip-tab")
        XCTAssertTrue(tapWhenReady(app.buttons["trip-concierge"]), "Concierge tile on the Trip tab")
        XCTAssertTrue(any("conciergeHero").waitForExistence(timeout: 5), "Concierge page")
        pause(2.5)
        shot("c02-concierge")

        // The ready Shopping goal: ranked outlets on a map, meters, suggestions.
        XCTAssertTrue(tapWhenReady(app.buttons["goal-300"]), "Shopping goal")
        XCTAssertTrue(any("goalHeader").waitForExistence(timeout: 5), "Goal page")
        pause(3)
        shot("c03-shopping-goal")
        XCTAssertTrue(any("goalMap").exists, "Map of the places")
        scroll(0.35); pause(1.5)
        shot("c04-meters")
        let accept = first("acceptSuggestion-")
        XCTAssertTrue(scrollTo(accept), "A suggestion to accept")
        pause(1.5)
        shot("c05-suggestions")
        accept.tap()
        let undo = app.buttons["undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Undo after accepting")
        shot("c06-accepted-undo")
        if undo.exists { undo.tap() }
        pause(2)
        shot("c07-undone")
        // Accept it again for real, and dismiss another.
        if first("acceptSuggestion-").waitForExistence(timeout: 3) { first("acceptSuggestion-").tap(); pause(2) }
        if first("dismissSuggestion-").exists && first("dismissSuggestion-").isHittable { first("dismissSuggestion-").tap(); pause(2) }
        shot("c08-decided")
        // The ranked places with their reasons.
        for _ in 0..<3 { scroll(0.45) }
        pause(1)
        shot("c09-places")
        for _ in 0..<3 { scroll(0.45) }
        pause(1)
        shot("c10-guidance")
        back()

        // A new Food goal: search, AI ranking, ready.
        XCTAssertTrue(tapWhenReady(app.buttons["newGoal"]), "New goal")
        pause(1.5)
        XCTAssertTrue(tapWhenReady(app.buttons["goalKind-food"], timeout: 5), "Food")
        pause(1)
        let prompt = app.textViews["goalPrompt"].exists ? app.textViews["goalPrompt"] : app.textFields["goalPrompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5), "Prompt")
        prompt.tap()
        prompt.typeText("Kid-friendly lunch near the hotel, sandwiches or Cuban food")
        pause(1)
        let budget = app.textFields["goalBudget"]
        if budget.exists { budget.tap(); budget.typeText("300"); pause(0.6) }
        shot("c11-new-goal")
        XCTAssertTrue(tapWhenReady(app.buttons["saveGoal"]), "Find places")
        XCTAssertTrue(any("goalWorking").waitForExistence(timeout: 8), "Searching")
        pause(0.6)
        shot("c12-searching")
        pause(1.6)
        shot("c13-ranking")
        let firstPlace = first("addToDay-")
        XCTAssertTrue(firstPlace.waitForExistence(timeout: 20), "Places are ready")
        pause(3)
        shot("c14-food-ready")
        scroll(0.4); pause(1.5)
        shot("c15-food-suggestions")

        // Add the best place to a day.
        XCTAssertTrue(scrollTo(first("addToDay-")), "Add to day")
        first("addToDay-").tap()
        XCTAssertTrue(tapWhenReady(app.buttons["scheduleDay-2"], timeout: 5), "Pick day 2")
        pause(1.2)
        shot("c16-schedule")
        XCTAssertTrue(tapWhenReady(app.buttons["confirmSchedule"]), "Add")
        XCTAssertTrue(first("scheduled-").waitForExistence(timeout: 5) || app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'scheduled-'")).firstMatch.waitForExistence(timeout: 3), "Shows the day")
        pause(2)
        shot("c17-scheduled")
        back()
        pause(1.5)
        shot("c18-two-goals")
        back()

        // Where the suggestions wait: Shopping (with lists and meters) and the Checklist.
        let lists = app.tripTabs["Lists"]
        if lists.waitForExistence(timeout: 5) { lists.tap(); pause(1) }
        if tapWhenReady(app.segmentedControls["listPart"].buttons["Shopping"], timeout: 5) {
            XCTAssertTrue(app.buttons["list-All"].waitForExistence(timeout: 3), "Shopping")
            app.unfold("aiSuggestions")
            pause(2.5)
            shot("c19-shopping")
            app.swipeDown(velocity: .fast)
            if tapWhenReady(app.buttons["list-Grandma's list"], timeout: 3) { pause(2); shot("c20-grandmas-list") }
        }
        if tapWhenReady(app.segmentedControls["listPart"].buttons["Checklist"], timeout: 5) {
            app.unfold("aiSuggestions")
            pause(2.5)
            shot("c21-checklist")
        }
        pause(1)
    }
}
