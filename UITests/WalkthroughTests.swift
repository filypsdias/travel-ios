import XCTest

/// Walks through the demo trip (made-up data, no network) and saves a screenshot of each screen.
/// CI records the simulator screen while this runs.
final class WalkthroughTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func pause(_ s: Double = 1.2) { Thread.sleep(forTimeInterval: s) }

    func tab(_ name: String) {
        let b = app.tabBars.buttons[name]
        if b.waitForExistence(timeout: 5) { b.tap() } else { app.buttons[name].firstMatch.tap() }
        pause()
    }

    func testWalkthrough() throws {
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

        tab("More")
        shot("10-more")
        let checklist = app.buttons["more-Checklist"]
        if checklist.waitForExistence(timeout: 5) {
            checklist.tap(); pause(); shot("11-checklist")
            let task = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'task-'")).firstMatch
            if task.exists { task.tap(); pause(1.2); shot("12-checklist-done") }
            app.navigationBars.buttons.firstMatch.tap(); pause()
        }
        let budget = app.buttons["more-Budget"]
        if budget.waitForExistence(timeout: 5) {
            budget.tap(); pause(2); shot("13-budget")
            app.navigationBars.buttons.firstMatch.tap(); pause()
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
