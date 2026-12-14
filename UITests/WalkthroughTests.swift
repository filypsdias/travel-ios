import XCTest

/// Walks through the demo trip (made-up data, no network) and saves a screenshot of each screen.
/// CI records the simulator screen while this runs.
final class WalkthroughTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    func launch(_ args: [String]) {
        app.launchArguments = args
        app.launch()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// Back out of a page pushed inside the Everything sheet (the trips list behind it has its own nav bar).
    func back() {
        let b = app.navigationBars.buttons.matching(NSPredicate(format: "label IN {'Everything', 'Back'}")).firstMatch
        if b.exists && b.isHittable { b.tap() } else { app.navigationBars.buttons.allElementsBoundByIndex.first { $0.isHittable }?.tap() }
        pause()
    }

    func pause(_ s: Double = 1.2) { Thread.sleep(forTimeInterval: s) }

    func tab(_ name: String) {
        let b = app.tabBars.buttons[name]
        if b.waitForExistence(timeout: 5) { b.tap() } else { app.buttons[name].firstMatch.tap() }
        pause()
    }

    /// Scroll from below the map so the swipe moves the page, not the map.
    func scrollPage() {
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)))
    }

    func tapWhenReady(_ e: XCUIElement, timeout: Double = 10) -> Bool {
        guard e.waitForExistence(timeout: timeout) else { return false }
        e.tap(); return true
    }

    /// First launch: the four intro pages, Create account and Sign in, then the AI planner in the demo.
    func testIntroSignUpAndPlanner() throws {
        launch(["-intro"])
        XCTAssertTrue(app.buttons["introNext"].waitForExistence(timeout: 15), "Intro shows on first launch")
        // Slow enough that the screen recording shows each page and the mascot's flight between them.
        pause(4); shot("a01-intro-1")
        for n in 2...4 {
            app.buttons["introNext"].tap(); pause(2.8); shot("a0\(n)-intro-\(n)")
        }
        pause(1.5)
        XCTAssertTrue(tapWhenReady(app.buttons["introCreate"]), "Last page offers Create account")
        pause()
        let name = app.textFields["regName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "Create account form")
        name.tap(); name.typeText("Alex\n")
        pause(0.6)
        app.typeText("alex@example.com\n")
        pause(0.6)
        app.typeText("a-long-password\n")
        pause(0.6); shot("a05-register")
        app.swipeDown(); pause(0.6)
        XCTAssertTrue(tapWhenReady(app.buttons["toSignIn"], timeout: 3), "Sign in from Create account")
        pause(); shot("a06-sign-in")
        XCTAssertTrue(tapWhenReady(app.buttons["useCode"], timeout: 3), "Connect with a code")
        pause(); shot("a07-pair-code")
        XCTAssertTrue(tapWhenReady(app.buttons["tryDemo"]), "Demo from the sign-in screen")

        XCTAssertTrue(tapWhenReady(app.buttons["planTrip"], timeout: 15), "Home has Where do you want to go?")
        XCTAssertTrue(app.staticTexts["plannerHeading"].waitForExistence(timeout: 5), "Planner opens")
        pause(1.5); shot("a08-planner-start")
        XCTAssertTrue(tapWhenReady(app.buttons["New York with a toddler"]))
        for chip in ["In May, 4 days", "Two adults and a toddler", "R$ 10.000"] {
            XCTAssertTrue(tapWhenReady(app.buttons["chip-\(chip)"]), "Planner asks next question (\(chip))")
            pause(0.4)
        }
        XCTAssertTrue(app.buttons["chip-Relaxed"].waitForExistence(timeout: 10))
        pause(); shot("a09-planner-questions")
        app.buttons["chip-Relaxed"].tap()
        XCTAssertTrue(tapWhenReady(app.buttons["chip-Parks and playgrounds"]))
        XCTAssertTrue(app.staticTexts["planTitle"].waitForExistence(timeout: 15), "Draft appears on the Plan tab")
        pause(3); shot("a10-planner-draft")
        scrollPage(); pause(1.2); shot("a11-planner-days")

        XCTAssertTrue(tapWhenReady(app.buttons["dayChip-Day 2"], timeout: 3), "Day filter")
        pause(1.5)
        var menu = app.descendants(matching: .any).matching(identifier: "placeMenu-2-1").firstMatch
        if !menu.waitForExistence(timeout: 2) {
            // Some iOS versions name a Menu after its label's symbol instead of its identifier.
            menu = app.descendants(matching: .any).matching(identifier: "planDay-2").firstMatch
                .descendants(matching: .any).matching(identifier: "ellipsis").firstMatch
        }
        var tries = 0
        while !(menu.exists && menu.isHittable) && tries < 5 { scrollPage(); pause(0.6); tries += 1 }
        XCTAssertTrue(menu.exists, "Place menu on day 2")
        // The label image inside a Menu reports no hit point, so tap where it sits on screen.
        if menu.waitForExistence(timeout: 5) {
            menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            pause(0.8); shot("a12-place-menu")
            if tapWhenReady(app.buttons["Swap for something else"], timeout: 3) {
                pause(2.5); shot("a13-planner-swapped")
                _ = tapWhenReady(app.segmentedControls.buttons["Plan"], timeout: 3)
                pause()
            }
        }
        XCTAssertTrue(tapWhenReady(app.buttons["createPlannedTrip"]), "Create trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "The new trip opens")
        pause(2.5); shot("a14-planned-trip")
    }

    func testWalkthrough() throws {
        launch(["-demo"])
        let trip = app.buttons["trip-1"]
        XCTAssertTrue(trip.waitForExistence(timeout: 15), "Trips list shows the demo trip")
        pause(1.5)
        shot("01-trips")
        trip.tap()

        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        pause(2.5)
        shot("02-today")
        app.swipeUp(); pause(); shot("03-today-tiles")
        app.swipeDown(); pause(0.6)

        tab("Days")
        pause(3.5)
        shot("04-days-map")
        let day3 = app.buttons["day-3"]
        if day3.waitForExistence(timeout: 3) { day3.tap(); pause(3.5); shot("05-day-3") }

        tab("Bookings")
        shot("06-bookings")
        let firstBooking = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'booking-'")).firstMatch
        if firstBooking.waitForExistence(timeout: 5) {
            firstBooking.tap(); pause(1.5); shot("07-booking-detail")
            app.swipeDown(velocity: .fast); pause()
        }

        tab("Docs")
        shot("08-docs")
        let pass = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pass-'")).firstMatch
        if pass.waitForExistence(timeout: 5) {
            pass.tap(); pause(1.8); shot("09-boarding-pass")
            XCTAssertTrue(app.otherElements["passCode"].exists || app.images.count > 0)
            app.buttons["closePass"].tap(); pause()
        }

        tab("All")
        shot("10-more")
        let checklist = app.buttons["more-Checklist"]
        if checklist.waitForExistence(timeout: 5) {
            checklist.tap(); pause(); shot("11-checklist")
            let task = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'task-'")).firstMatch
            if task.exists { task.tap(); pause(1.2); shot("12-checklist-done") }
            back()
        }
        let budget = app.buttons["more-Budget"]
        if budget.waitForExistence(timeout: 5) {
            budget.tap(); pause(2); shot("13-budget")
            back()
        }

        let ask = app.buttons["more-Ask AI"]
        if ask.waitForExistence(timeout: 5) {
            ask.tap(); pause()
            let field = app.textFields["askField"].exists ? app.textFields["askField"] : app.textViews["askField"]
            if field.waitForExistence(timeout: 5) {
                field.tap()
                field.typeText("Add a to-do to book car seats")
                app.buttons["askSend"].tap()
                let apply = app.buttons["applyAction"]
                if apply.waitForExistence(timeout: 10) {
                    pause(); shot("14-ask-ai")
                    apply.tap(); pause(2); shot("15-ask-applied")
                }
            }
        }
    }
}
