import StoreKitTest
import XCTest

/// Plans, bought from Xcode's test store (UITests/StoreKit/Tripola.storekit: no account, no money) in the demo with
/// -plans, where the free AI requests are used up. Screenshots in plans-screenshots. The demo accepts the test store's
/// purchases; the real server refuses them, because only Apple's own signature counts there.
final class PlansTests: XCTestCase {
    var app: XCUIApplication!
    var store: SKTestSession!
    var lang = ""

    override func setUpWithError() throws {
        continueAfterFailure = false
        store = try SKTestSession(configurationFileNamed: "Tripola")
        store.resetToDefaultState()
        store.disableDialogs = true
        store.clearTransactions()
        app = XCUIApplication()
    }

    override func tearDown() {
        app.terminate()
        store.clearTransactions()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = "\(lang)-\(name)"
        a.lifetime = .keepAlways
        add(a)
    }

    func pause(_ s: Double = 1.2) { Thread.sleep(forTimeInterval: s) }

    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    func tap(_ id: String, _ what: String, timeout: Double = 10) {
        let e = app.buttons[id].firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: timeout), what)
        for _ in 0..<4 where !e.isHittable { app.swipeUp(); pause(0.5) }
        e.tap()
    }

    func launch(_ language: String = "en", _ locale: String = "en_US", plans: Bool = true) {
        lang = language
        app.launchArguments = ["-demo", "-AppleLanguages", "(\(language))", "-AppleLocale", locale] + (plans ? ["-plans"] : [])
        app.launch()
        XCTAssertTrue(app.buttons["trip-1"].waitForExistence(timeout: 20), "Trips list")
        pause()
    }

    func openTrip() {
        app.buttons["trip-1"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        tap("openTrip", "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "The trip opens")
    }

    func openTripSettings() {
        app.tripButton.tap()
        tap("trip-Trip settings", "Trip settings")
        XCTAssertTrue(app.buttons["settings-AI settings"].waitForExistence(timeout: 5), "Trip settings open")
    }

    func openYourPlan() {
        tap("accountMenu", "Account menu")
        tap("openAccount", "Account and data")
        tap("openPlan", "Your plan")
        XCTAssertTrue(any("planName").waitForExistence(timeout: 10), "Your plan opens")
    }

    /// From the list of plans to one plan's review.
    func review(_ plan: String) { tap("plan-\(plan)", "\(plan) on the list", timeout: 15) }

    /// Trip settings → See plans → Trip Pass: the trip is covered, and the purchase is listed under Your plan.
    func tripPass(_ language: String, _ locale: String) {
        launch(language, locale)
        openTrip()
        openTripSettings()
        XCTAssertTrue(any("tripPlan").waitForExistence(timeout: 5), "This trip's plan")
        pause(); shot("01-trip-free")
        tap("tripSeePlans", "See plans")
        XCTAssertTrue(app.buttons["plan-trip_pass"].waitForExistence(timeout: 15), "The Trip Pass is on the list")
        pause(); shot("02-plans")
        app.swipeUp(); pause(); shot("03-plans-more")
        app.swipeDown(); pause(0.6)
        review("trip_pass")
        XCTAssertTrue(any("planPrice").waitForExistence(timeout: 10), "The review says what it costs")
        XCTAssertFalse(app.buttons["anotherTrip"].exists, "Opened from one trip, so the pass is for that one")
        pause(); shot("03b-review")
        tap("buy-trip_pass", "Buy the Trip Pass")
        XCTAssertTrue(any("planBought").waitForExistence(timeout: 20), "The plan is in place")
        pause(); shot("04-all-set")
        tap("closePlans", "Done")
        pause(1.5)
        XCTAssertFalse(app.buttons["tripSeePlans"].exists, "The trip is covered now")
        shot("05-trip-covered")
    }

    func testTripPassEnglish() { tripPass("en", "en_US") }
    func testTripPassPortugueseBrazil() { tripPass("pt-BR", "pt_BR") }
    func testTripPassGerman() { tripPass("de", "de_DE") }

    /// Account → Your plan → the annual plan, then what Your plan says about it.
    func testAnnualPlan() {
        launch()
        openYourPlan()
        pause(); shot("06-your-plan-free")
        tap("seePlans", "See plans")
        review("annual")
        XCTAssertTrue(any("planPrice").waitForExistence(timeout: 10), "The review says what it costs")
        pause(); shot("06b-review-annual")
        tap("buy-annual", "Buy the annual plan", timeout: 15)
        XCTAssertTrue(any("planBought").waitForExistence(timeout: 20), "The plan is in place")
        tap("closePlans", "Done")
        XCTAssertTrue(any("purchase-annual").waitForExistence(timeout: 10), "The purchase is listed")
        XCTAssertTrue(app.buttons["manageSubscription"].exists, "It can be managed")
        pause(); shot("07-your-plan-annual")
    }

    /// Asking the AI with nothing left offers the plans; once one is bought, the question is answered.
    func testAskOffersPlans() {
        launch()
        openTrip()
        let ai = app.tripTabs.element(boundBy: 2)
        XCTAssertTrue(ai.waitForExistence(timeout: 15), "The AI tab")
        ai.tap()
        tap("aiAsk", "Ask")
        // Ask asks once whether the AI may be used, over the question field.
        let agree = app.buttons["aiConsentAgree"]
        if agree.waitForExistence(timeout: 5) { agree.tap() }
        let field = app.textFields["askField"].waitForExistence(timeout: 5) ? app.textFields["askField"] : app.textViews["askField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Ask field")
        field.tap()
        field.typeText("Add a to-do to book car seats")
        tap("askSend", "Send")
        XCTAssertTrue(any("planWhy").waitForExistence(timeout: 10), "The sheet says the free requests are used up")
        pause(); shot("08-ask-needs-plan")
        review("trip_pass")
        tap("buy-trip_pass", "Buy the Trip Pass", timeout: 15)
        XCTAssertTrue(any("planBought").waitForExistence(timeout: 20), "The plan is in place")
        tap("closePlans", "Done")
        XCTAssertTrue(app.buttons["addPicks"].waitForExistence(timeout: 15), "The question is answered without asking again")
        pause(); shot("09-ask-answered")
    }

    /// Closing the sheet without buying changes nothing.
    func testNothingBought() {
        launch()
        openYourPlan()
        tap("seePlans", "See plans")
        review("annual")
        XCTAssertTrue(app.buttons["buy-annual"].waitForExistence(timeout: 15), "The annual plan can be bought")
        tap("closePlans", "Done")
        XCTAssertTrue(app.buttons["seePlans"].waitForExistence(timeout: 5), "Back on Your plan, still free")
        XCTAssertFalse(any("purchase-annual").exists)
    }

    /// Your plan → Trip Pass asks which trip it's for. Bought once, that trip has nothing left to pay.
    func testPickTheTripThenNothingToPay() {
        launch()
        openYourPlan()
        for time in 1...2 {
            tap("seePlans", "See plans")
            review("trip_pass")
            tap("pickTrip-1", "The trip the pass is for")
            if time == 1 {
                tap("buy-trip_pass", "Buy the Trip Pass", timeout: 15)
                XCTAssertTrue(any("planBought").waitForExistence(timeout: 20), "The plan is in place")
                pause(); shot("10-pass-on")
            } else {
                XCTAssertTrue(any("planBlocked").waitForExistence(timeout: 10), "The trip is covered already")
                XCTAssertFalse(app.buttons["buy-trip_pass"].exists, "So it can't be paid for twice")
                pause(); shot("11-already-covered")
            }
            tap("closePlans", "Done")
            pause(1.5)
        }
    }

    /// Account → Price Watch → buy: the monthly add-on on its own, then the first route can be added.
    func testPriceWatch() {
        launch()
        tap("accountMenu", "Account menu")
        tap("openAccount", "Account and data")
        tap("openPriceWatch", "Price Watch")
        XCTAssertTrue(app.buttons["buy-price_watch"].waitForExistence(timeout: 15), "The offer with the App Store's price")
        shot("price-watch-offer")
        tap("buy-price_watch", "Buy")
        XCTAssertTrue(app.buttons["newWatch"].waitForExistence(timeout: 20), "Routes can be added")
        shot("price-watch-bought")
    }

    /// Payments are off: no plan anywhere.
    func testHiddenWhenOff() {
        launch(plans: false)
        tap("accountMenu", "Account menu")
        tap("openAccount", "Account and data")
        pause()
        XCTAssertFalse(app.buttons["openPlan"].exists, "No Your plan in Account")
        app.terminate()
        launch(plans: false)
        openTrip()
        openTripSettings()
        XCTAssertFalse(any("tripPlan").exists, "No plan in Trip settings")
        XCTAssertFalse(app.buttons["tripSeePlans"].exists)
    }
}
