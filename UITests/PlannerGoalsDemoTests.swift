import XCTest

/// The trip planner asking what the family wants, slowly enough for the screen recording: tick boxes with Other,
/// the shopping follow-up, a message that isn't about the trip, the AI Concierge card, Create trip, and the
/// goals searching on the new trip.
final class PlannerGoalsDemoTests: XCTestCase {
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

    /// A slow swipe up from the lower part of the screen, clear of maps.
    func scroll(_ amount: Double = 0.4) {
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            .press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8 - amount)), withVelocity: .slow, thenHoldForDuration: 0.1)
        pause(1)
    }

    func type(_ text: String) {
        let field = app.descendants(matching: .any).matching(identifier: "plannerField").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Planner field")
        field.tap()
        pause(0.4)
        field.typeText(text)
        pause(0.8)
        XCTAssertTrue(tapWhenReady(app.buttons["plannerSend"], timeout: 3), "Send")
    }

    func testPlannerAsksWhatYouWant() throws {
        app.launchArguments = ["-demo"]
        app.launch()
        XCTAssertTrue(tapWhenReady(app.buttons["newTrip"], timeout: 15), "New trip")
        XCTAssertTrue(tapWhenReady(app.buttons["chooseAI"]), "Plan with AI")
        XCTAssertTrue(app.staticTexts["plannerHeading"].waitForExistence(timeout: 5), "Planner opens")
        pause(2); shot("p01-planner")

        // The usual questions, one tap each.
        XCTAssertTrue(tapWhenReady(app.buttons["New York with a toddler"]))
        pause(1)
        for chip in ["In May, 4 days", "Two adults and a toddler", "R$ 10.000", "Relaxed"] {
            XCTAssertTrue(tapWhenReady(app.buttons["chip-\(chip)"]), "Planner asks next question (\(chip))")
            pause(1)
        }

        // What would you like from New York? Tick boxes, and Other with a few words.
        XCTAssertTrue(app.buttons["pick-Shopping"].waitForExistence(timeout: 10), "Interests are tick boxes")
        pause(2); shot("p02-tick-boxes")
        XCTAssertTrue(tapWhenReady(app.buttons["pick-Shopping"])); pause(0.8)
        XCTAssertTrue(tapWhenReady(app.buttons["pick-Attractions"])); pause(0.8)
        XCTAssertTrue(tapWhenReady(app.buttons["pick-Other"])); pause(0.8)
        let other = app.textFields["pickOtherText"]
        XCTAssertTrue(other.waitForExistence(timeout: 3), "Other opens a text field")
        if !other.hasFocus { other.tap() }
        other.typeText("Broadway show for kids")
        pause(1.2); shot("p03-ticked-with-other")
        XCTAssertTrue(app.buttons["Continue with 3"].exists, "Continue counts the picks")
        XCTAssertTrue(tapWhenReady(app.buttons["picksContinue"], timeout: 3))

        // Shopping asks one follow-up.
        XCTAssertTrue(app.buttons["pick-Kids' clothes"].waitForExistence(timeout: 10), "Shopping follow-up")
        pause(2); shot("p04-shopping-follow-up")
        XCTAssertTrue(tapWhenReady(app.buttons["pick-Kids' clothes"])); pause(0.8)
        XCTAssertTrue(tapWhenReady(app.buttons["pick-Outlets"])); pause(1.2)
        shot("p05-follow-up-ticked")
        XCTAssertTrue(tapWhenReady(app.buttons["picksContinue"], timeout: 3))

        // The draft, with what the AI Concierge will look for.
        XCTAssertTrue(app.staticTexts["planTitle"].waitForExistence(timeout: 15), "Draft appears on the Plan tab")
        pause(2.5); shot("p06-draft")
        XCTAssertTrue(any("plannerConcierge").waitForExistence(timeout: 5), "AI Concierge card on the plan")
        scroll(0.3); pause(2); shot("p07-concierge-card")

        // Only the trip: a message about something else gets the fixed answer.
        XCTAssertTrue(tapWhenReady(app.segmentedControls.buttons["Chat"], timeout: 3), "Back to the chat")
        pause(1.5)
        type("Can you write me a Python script?")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'I can only help plan this trip'")).firstMatch.waitForExistence(timeout: 10), "Off-topic answer")
        pause(1)
        pause(2.5); shot("p08-off-topic")

        // Create trip: the goals start searching on the new trip.
        XCTAssertTrue(tapWhenReady(app.buttons["seePlan"], timeout: 5) || tapWhenReady(app.segmentedControls.buttons["Plan"], timeout: 3), "Back to the plan")
        pause(1.5)
        XCTAssertTrue(tapWhenReady(app.buttons["createPlannedTrip"]), "Create trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "The new trip opens")
        pause(2.5); shot("p09-new-trip")
        let tripTab = app.tabBars.buttons["Trip"]
        if tripTab.waitForExistence(timeout: 5) { tripTab.tap() } else { app.buttons["Trip"].firstMatch.tap() }
        pause(1.5)
        XCTAssertTrue(tapWhenReady(app.buttons["trip-concierge"]), "Concierge tile on the Trip tab")
        XCTAssertTrue(any("conciergeHero").waitForExistence(timeout: 5), "Concierge page")
        pause(1.2); shot("p10-goals-searching")
        pause(5); shot("p11-goals-ready")

        // The Broadway goal: kids' theatre, ranked.
        let goals = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'goal-'"))
        XCTAssertTrue(goals.firstMatch.waitForExistence(timeout: 5), "Goals listed")
        XCTAssertEqual(goals.count, 3, "One goal per pick")
        let named = goals.matching(NSPredicate(format: "label CONTAINS[c] 'Broadway'")).firstMatch
        let shows = named.exists ? named : goals.element(boundBy: 2)
        if !shows.isHittable { scroll(0.3) }
        shows.tap()
        XCTAssertTrue(any("goalHeader").waitForExistence(timeout: 15), "Goal page")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'addToDay-'")).firstMatch.waitForExistence(timeout: 15), "Places are ready")
        pause(3); shot("p12-shows-goal")
        scroll(0.45); pause(2); shot("p13-shows-places")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        pause(1.5)

        // The Shopping goal from the follow-up: outlets for kids' clothes.
        goals.element(boundBy: 0).tap()
        XCTAssertTrue(any("goalHeader").waitForExistence(timeout: 15), "Shopping goal")
        pause(3); shot("p14-shopping-goal")
        scroll(0.45); pause(2.5); shot("p15-shopping-places")
    }
}
