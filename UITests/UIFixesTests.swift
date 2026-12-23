import XCTest
import UIKit

/// The 18 Dec 2026 UI fixes, in English and German, with screenshots in fixes-screenshots:
/// the join code boxes have no placeholder text; a pulled-out pass swipes sideways to the next trip, the tops of up to three
/// other trips stick out of the wallet pocket below it as tabs, and tapping the pocket shows the whole wallet (eight trips with
/// -manyTrips); the "Wallet" back button puts it back even after scrolling, and the Lists and Plan → Bookings tabs show their title.
/// Directions on the day map asks whether to open Apple Maps or Google Maps (20 Dec 2026).
final class UIFixesTests: XCTestCase {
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

    /// While a trip opens, iOS builds the tab bar and can list a tab twice for a moment, so a tap by name finds two buttons.
    /// Waits for the five tabs, each there once, and fails if the bar never settles.
    func waitForTabBar(timeout: Double = 10) {
        let five = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 5"), object: app.tabBars.buttons)
        XCTAssertEqual(XCTWaiter().wait(for: [five], timeout: timeout), .completed, "Five tabs, each once (got \(app.tabBars.buttons.count))")
    }

    var pocketTabs: XCUIElementQuery { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tab-'")) }

    func run(_ language: String, _ locale: String, inviteLabel: String, listsTitle: String, bookingsTitle: String, tabs: [String]) {
        lang = language
        app.launchArguments = ["-demo", "-manyTrips", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        pause(1)

        // 1. Join a trip: empty boxes, no "Code" placeholder; VoiceOver still has a label; a pasted link fills the code.
        XCTAssertTrue(tapWhenReady(app.buttons["joinTrip"]), "Join with code")
        let field = app.textFields["joinCode"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Code field")
        pause(1.2)
        XCTAssertTrue((field.placeholderValue ?? "").isEmpty, "No placeholder text in the code boxes, got \(field.placeholderValue ?? "")")
        XCTAssertEqual(field.label, inviteLabel, "VoiceOver label for the code")
        shot("01-join-empty")
        UIPasteboard.general.string = "https://tripola.app/j/RX4M7KQP"
        if tapWhenReady(app.buttons["pasteLink"], timeout: 3) {
            pause(1.5)
            XCTAssertEqual(field.value as? String, "RX4M-7KQP", "A pasted link fills the code")
            shot("02-join-pasted")
        } else {
            XCTFail("Paste button")
        }
        XCTAssertTrue(tapWhenReady(app.buttons["joinCancel"]), "Close Join")
        pause(1)

        // 2. A pulled-out pass: neighbours peek at the sides, other trips stick out of the pocket as tabs (three at most, 44 pt each).
        XCTAssertTrue(pass.waitForExistence(timeout: 5))
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(app.otherElements["boardingPass"].waitForExistence(timeout: 5) || app.buttons["openTrip"].waitForExistence(timeout: 5), "Boarding pass")
        pause(1.5)
        let title = app.staticTexts["passTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Pass title")
        let first = title.label
        let rest = pocketTabs.allElementsBoundByIndex
        XCTAssertGreaterThanOrEqual(rest.count, 1, "Other trips stick out of the pocket")
        XCTAssertLessThanOrEqual(rest.count, 3, "Three tabs at most (got \(rest.count))")
        for e in rest { XCTAssertGreaterThanOrEqual(e.frame.height, 44, "\(e.identifier) is at least 44 pt tall") }
        XCTAssertFalse(app.buttons["tab-1"].exists, "The open trip has no tab")
        XCTAssertTrue(app.buttons["passPocket"].exists, "The wallet pocket")
        XCTAssertLessThan(app.buttons["passPocket"].frame.height, 200, "The pocket hugs its text and leaves the pass visible")
        shot("03-bc-rest")

        // Swipe sideways: the next trip's pass is out, and the first trip is a tab now.
        let pager = app.scrollViews["passPager"]
        XCTAssertTrue(pager.waitForExistence(timeout: 5), "Pass pager")
        pager.swipeLeft(); pause(1.5)
        XCTAssertNotEqual(app.staticTexts["passTitle"].label, first, "Swiping shows another trip's pass")
        XCTAssertTrue(app.buttons["tab-1"].waitForExistence(timeout: 3), "The first trip went into the pocket")
        shot("04-bc-swiped")

        // Tap a tab: that trip's pass is out.
        let tab = app.buttons["tab-1"]
        XCTAssertTrue(tab.isHittable, "The tab can be tapped")
        tab.tap(); pause(1.5)
        XCTAssertEqual(app.staticTexts["passTitle"].label, first, "Tapping the tab switched back to the first trip")
        XCTAssertFalse(app.buttons["tab-1"].exists, "The open trip left the pocket")
        shot("05-bc-tab")

        // Tap the pocket: the whole wallet is back.
        XCTAssertTrue(tapWhenReady(app.buttons["passPocket"], timeout: 3), "Pocket")
        XCTAssertTrue(app.otherElements["walletPocket"].waitForExistence(timeout: 5), "The pocket shows the whole wallet")
        XCTAssertFalse(app.buttons["walletBack"].exists, "The pass is put back")
        pause(1.2)
        shot("06-bc-pocket-back")
        XCTAssertTrue(pass.waitForExistence(timeout: 5))
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        let scroll = app.scrollViews["passScroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5), "Pass out again")
        pause(1.2)

        // The "Wallet" back button, with the pass scrolled down: still on screen, 44 pt, and it puts the pass back.
        scroll.swipeUp(); pause(1)
        let back = app.buttons["walletBack"]
        XCTAssertTrue(back.isHittable, "Wallet back button is reachable after scrolling")
        XCTAssertGreaterThanOrEqual(back.frame.height, 44, "Wallet back button is at least 44 pt tall")
        back.tap()
        XCTAssertTrue(app.otherElements["walletPocket"].waitForExistence(timeout: 5), "Back shows the whole wallet")
        XCTAssertFalse(app.buttons["walletBack"].exists, "The pass is put back")
        pause(1.2)
        shot("05b-back-to-wallet")
        XCTAssertTrue(pass.waitForExistence(timeout: 5))
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(scroll.waitForExistence(timeout: 5), "Pass out again")
        pause(1.2)

        // Pull down past the top to put the pass back.
        scroll.swipeDown(); scroll.swipeDown(); pause(1)
        let from = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        from.press(forDuration: 0.1, thenDragTo: scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        XCTAssertTrue(app.otherElements["walletPocket"].waitForExistence(timeout: 5) || pass.waitForExistence(timeout: 2), "Pulling down puts the pass back")
        pause(1.2)
        shot("06b-wallet-after-pull")

        // 3. Lists and Plan → Bookings show a title, no empty band above the segmented control.
        XCTAssertTrue(pass.waitForExistence(timeout: 5))
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        waitForTabBar()
        app.tabBars.buttons[tabs[3]].tap()
        XCTAssertTrue(app.segmentedControls["listPart"].waitForExistence(timeout: 5), "Lists")
        XCTAssertTrue(app.navigationBars[listsTitle].waitForExistence(timeout: 3), "Lists has its title")
        let bar = app.navigationBars[listsTitle].frame, picker = app.segmentedControls["listPart"].frame
        XCTAssertLessThan(picker.minY - bar.maxY, 30, "No empty band between the title and the switch")
        pause(1.2); shot("07-lists-checklist")
        app.segmentedControls["listPart"].buttons.element(boundBy: 2).tap(); pause(1.2)
        XCTAssertTrue(app.navigationBars[listsTitle].exists, "Shopping keeps the Lists title")
        shot("08-lists-shopping")
        app.tabBars.buttons[tabs[1]].tap()
        XCTAssertTrue(app.segmentedControls["planPart"].waitForExistence(timeout: 5), "Plan")
        app.segmentedControls["planPart"].buttons.element(boundBy: 1).tap(); pause(1.5)
        XCTAssertTrue(app.navigationBars[bookingsTitle].waitForExistence(timeout: 3), "Bookings has its title")
        shot("09-plan-bookings")

        // 4. Directions asks which maps app to open: Apple Maps or Google Maps.
        app.segmentedControls["planPart"].buttons.element(boundBy: 0).tap(); pause(1.5)
        XCTAssertTrue(tapWhenReady(app.buttons["directions"], timeout: 5), "Directions on the day map")
        XCTAssertTrue(app.buttons["openInAppleMaps"].waitForExistence(timeout: 5), "Open in Apple Maps")
        XCTAssertTrue(app.buttons["openInGoogleMaps"].exists, "Open in Google Maps")
        pause(0.8); shot("09b-directions-choice")
        if app.buttons["mapsCancel"].exists { app.buttons["mapsCancel"].tap() }
        else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap() }
        pause(1)
        XCTAssertFalse(app.buttons["openInGoogleMaps"].exists, "The choice closes without opening a maps app")

        app.tabBars.buttons[tabs[2]].tap(); pause(1.5)
        shot("10-money")
        app.terminate()
    }

    func testEnglish() {
        run("en", "en_US", inviteLabel: "Invite code", listsTitle: "Lists", bookingsTitle: "Bookings", tabs: ["Today", "Plan", "Money", "Lists", "Trip"])
    }
    func testGerman() {
        run("de", "de_DE", inviteLabel: "Einladungscode", listsTitle: "Listen", bookingsTitle: "Buchungen", tabs: ["Heute", "Plan", "Kosten", "Listen", "Reise"])
    }

    /// UX 01: the Flights filter opens a flight form, and the saved flight is confirmed on the list.
    func testFilterCarriesIntoNewPlan() {
        lang = "en"
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["trip-1"].waitForExistence(timeout: 15), "Trips wallet")
        app.buttons["trip-1"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"]), "Open trip")
        XCTAssertTrue(tapWhenReady(app.tabBars.buttons["Plan"], timeout: 15), "Plan tab")
        XCTAssertTrue(tapWhenReady(app.buttons["Bookings"]), "Bookings")
        XCTAssertTrue(tapWhenReady(app.buttons["Flight"]), "Flight filter")
        XCTAssertTrue(tapWhenReady(app.buttons["addPlan"]), "Add")
        XCTAssertTrue(app.navigationBars["Add flight"].waitForExistence(timeout: 5), "Flight form")
        let title = app.textFields["planTitle"]
        XCTAssertTrue(tapWhenReady(title), "Title")
        title.typeText("Flight to Lisbon")
        shot("ux01-add-flight")
        XCTAssertTrue(tapWhenReady(app.buttons["savePlan"]), "Save")
        XCTAssertTrue(app.staticTexts["Saved: Flight to Lisbon"].waitForExistence(timeout: 8), "Saved notice")
        shot("ux01-saved")
    }

    /// UX 05: a long wallet offers a search by name or city, and a result pulls its pass out.
    func testFindATrip() {
        lang = "en"
        app.launchArguments = ["-demo", "-manyTrips", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["trip-1"].waitForExistence(timeout: 15), "Trips wallet")
        app.swipeUp()
        XCTAssertTrue(tapWhenReady(app.buttons["findTrip"]), "Find a trip")
        let search = app.searchFields.firstMatch
        XCTAssertTrue(tapWhenReady(search), "Search field")
        search.typeText("patagonia")
        shot("ux05-search")
        let found = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'found-'"))
        XCTAssertEqual(found.count, 1, "One match")
        found.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["passTitle"].waitForExistence(timeout: 8), "The pass is pulled out")
        shot("ux05-found")
    }
}
