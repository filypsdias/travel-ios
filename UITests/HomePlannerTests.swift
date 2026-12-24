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
        let origin = app.textFields["exploreOrigin"]
        XCTAssertTrue(origin.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["exploreContinue"].isEnabled, "No origin, no next step")
        origin.tap()
        origin.typeText("Brasília\n")
        shot("e01-from")
        tap("exploreContinue")
        tap("exploreBirthday")
        tap("interest-animals")
        shot("e02-occasion")
        tap("exploreBack")
        XCTAssertEqual(origin.value as? String, "Brasília", "Answers kept")
        tap("exploreContinue")
        tap("exploreSeeIdeas")
        tap("idea-Sample Bay")
        shot("e03-ideas")
        tap("exploreDates")
        XCTAssertTrue(app.buttons["exploreSearchLink"].waitForExistence(timeout: 5))
        shot("e04-dates")
    }
}
