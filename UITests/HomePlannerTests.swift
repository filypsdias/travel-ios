import XCTest

/// Home's two ways into a new trip (travel#242), with screenshots: the planner chat and the three Explore steps.
final class HomePlannerTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
    }

    func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.8)
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func tap(_ id: String, timeout: Double = 10) {
        let e = app.buttons[id].firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: timeout), id)
        // Home's rows can be below the wallet.
        for _ in 0..<4 where !e.isHittable { app.swipeUp(velocity: .slow) }
        e.tap()
    }

    func testPlanWithAIFromHomeKeepsTheDraft() {
        XCTAssertTrue(app.buttons["homePlan"].waitForExistence(timeout: 15))
        shot("h01-home")
        tap("homePlan")
        let field = app.descendants(matching: .any).matching(identifier: "plannerField").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Planner opens")
        field.tap()
        field.typeText("A birthday trip, flexible dates")
        shot("h02-planner")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap("homePlan")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "A birthday trip, flexible dates", "Draft restored")
    }

    func testExploreInThreeSteps() {
        tap("homeExplore", timeout: 15)
        let origin = app.buttons["exploreOrigin"]
        XCTAssertTrue(origin.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["exploreContinue"].isEnabled, "No origin, no next step")
        XCTAssertTrue(app.pickPlace("exploreOrigin", "brasilia", "airport-BSB"), "Found by its city, without the accent")
        XCTAssertTrue(origin.label.contains("Brasília"), "The field shows the city, not only its code")
        shot("e01-from")
        tap("exploreContinue")
        tap("exploreBirthday")
        tap("interest-animals")
        shot("e02-occasion")
        tap("exploreBack")
        XCTAssertTrue(origin.label.contains("Brasília"), "Answers kept")
        tap("exploreContinue")
        tap("exploreSeeIdeas")
        tap("idea-Sample Bay")
        shot("e03-ideas")
        tap("exploreDates")
        XCTAssertTrue(app.buttons["exploreSearchLink"].waitForExistence(timeout: 5))
        shot("e04-dates")
    }

    /// With a destination, its flights come next (the report's "Destination: Anywhere" couldn't be changed).
    func testExploreADestination() {
        tap("homeExplore", timeout: 15)
        XCTAssertTrue(app.pickPlace("exploreOrigin", "brasilia", "airport-BSB"), "Origin")
        XCTAssertTrue(app.pickPlace("exploreDestination", "munich", "airport-MUC"), "Destination")
        XCTAssertFalse(app.buttons["exploreSearch"].isEnabled, "A date first")
        tap("exploreDepart")
        shot("e05-destination")
        // A child is searched for with an age, never without one.
        let more = app.steppers["exploreChildren"].buttons.element(boundBy: 1)
        for _ in 0..<4 where !(more.exists && more.isHittable) { app.swipeUp(velocity: .slow) }
        more.tap()
        XCTAssertTrue(app.staticTexts["exploreAgesNeeded"].waitForExistence(timeout: 5), "The age is asked for")
        XCTAssertFalse(app.buttons["exploreSearch"].isEnabled, "An age first")
        shot("e05b-child-age")
        tap("exploreAge-0")
        app.buttons["5 years"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["exploreAgesNeeded"].waitForNonExistence(timeout: 5), "Chosen")
        tap("exploreSearch")
        XCTAssertTrue(app.staticTexts["exploreRoute"].waitForExistence(timeout: 8), "The flights")
        XCTAssertTrue(app.staticTexts["exploreRoute"].label.contains("MUC"))
        shot("e06-flights")
        tap("exploreBack")
        XCTAssertTrue(app.buttons["exploreDestination"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["exploreDestination"].label.contains("Munich"), "Answers kept")
    }
}
