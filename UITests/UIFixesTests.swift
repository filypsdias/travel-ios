import XCTest
import UIKit

/// The 18 Dec 2026 UI fixes, in English and German, with screenshots in fixes-screenshots:
/// the join code boxes have no placeholder text, a pulled-out pass lists every other trip as a tappable strip
/// (seven trips with -manyTrips), the "Wallet" back button puts it back even after scrolling, and the Lists and Plan → Bookings tabs show their title.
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

    var stack: XCUIElementQuery { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stack-'")) }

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

        // 2. A pulled-out pass with the six other trips below it: each a full strip, 44 pt or taller, none missing.
        XCTAssertTrue(pass.waitForExistence(timeout: 5))
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(app.otherElements["boardingPass"].waitForExistence(timeout: 5) || app.buttons["openTrip"].waitForExistence(timeout: 5), "Boarding pass")
        pause(1.5)
        let others = stack.allElementsBoundByIndex
        XCTAssertGreaterThanOrEqual(others.count, 6, "Every other trip is listed (got \(others.count))")
        var ids: [String] = []
        for e in others {
            ids.append(e.identifier)
            XCTAssertGreaterThanOrEqual(e.frame.height, 44, "\(e.identifier) is at least 44 pt tall")
        }
        for (a, b) in zip(others, others.dropFirst()) {
            XCTAssertLessThanOrEqual(a.frame.maxY, b.frame.minY + 0.5, "\(a.identifier) and \(b.identifier) don't overlap")
        }
        shot("03-pass-others")
        let scroll = app.scrollViews["passScroll"]
        scroll.swipeUp(); pause(1)
        scroll.swipeUp(); pause(1.2)
        shot("04-pass-others-scrolled")
        let last = app.buttons[ids.last ?? "stack-none"]
        XCTAssertTrue(last.isHittable, "The last trip can be reached by scrolling")
        last.tap(); pause(1.5)
        XCTAssertFalse(app.buttons[ids.last ?? "stack-none"].exists, "Switched: that trip is now the open pass")
        XCTAssertTrue(app.buttons["stack-1"].exists, "The first trip is back in the list")
        shot("05-pass-switched")

        // The "Wallet" back button, with the trips below scrolled down: still on screen, 44 pt, and it puts the pass back.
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
        shot("06-wallet-after-pull")

        // 3. Lists and Plan → Bookings show a title, no empty band above the segmented control.
        XCTAssertTrue(pass.waitForExistence(timeout: 5))
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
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
}
