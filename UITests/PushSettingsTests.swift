import XCTest

/// Account → Notifications → Trips in the demo: the four trip notification switches, on by default, kept when changed.
/// English and Brazilian Portuguese; screenshots in push-screenshots.
final class PushSettingsTests: XCTestCase {
    var app: XCUIApplication!
    var lang = ""

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = "\(lang)-\(name)"
        a.lifetime = .keepAlways
        add(a)
    }

    func tapWhenReady(_ e: XCUIElement, timeout: Double = 10) -> Bool {
        guard e.waitForExistence(timeout: timeout) else { return false }
        e.tap(); return true
    }

    func flow(_ language: String, _ locale: String) {
        lang = language
        app.launchArguments = ["-demo", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        XCTAssertTrue(app.buttons["trip-1"].waitForExistence(timeout: 15), "Trips list")
        XCTAssertTrue(tapWhenReady(app.buttons["accountMenu"]), "Account menu")
        Thread.sleep(forTimeInterval: 0.8)
        // The first launch on a cold simulator is slow, and a tap while the menu still slides in can be dropped: tap again once.
        XCTAssertTrue(tapWhenReady(app.buttons["openAccount"], timeout: 10), "Account and data")
        let notifications = app.buttons["openNotifications"]
        if !notifications.waitForExistence(timeout: 10), app.buttons["openAccount"].isHittable { app.buttons["openAccount"].tap() }
        XCTAssertTrue(tapWhenReady(notifications, timeout: 10), "Account → Notifications")

        let ids = ["pushCountdown", "pushJoins", "pushChanges", "pushTravelDay"]
        for id in ids {
            let s = app.switches[id]
            XCTAssertTrue(s.waitForExistence(timeout: 5), "\(id) shows")
            XCTAssertEqual(s.value as? String, "1", "\(id) is on by default")
        }
        Thread.sleep(forTimeInterval: 1); shot("push-settings")

        // Turn one off, leave and come back: it stays off.
        // A tap right after the screen settles is sometimes dropped by the simulator: wait for the value, tap once more if needed.
        let changes = app.switches["pushChanges"]
        let off = NSPredicate(format: "value == '0'")
        for _ in 0..<2 where changes.value as? String != "0" {
            changes.switches.firstMatch.tap()
            _ = XCTWaiter.wait(for: [expectation(for: off, evaluatedWith: changes)], timeout: 3)
        }
        XCTAssertEqual(changes.value as? String, "0")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openNotifications"], timeout: 5))
        XCTAssertTrue(app.switches["pushChanges"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertEqual(app.switches["pushChanges"].value as? String, "0", "The choice is kept")
        app.terminate()
    }

    func testEnglish() { flow("en", "en_US") }
    func testPortugueseBrazil() { flow("pt-BR", "pt_BR") }

    /// The bell on the trips list: the demo's notifications, one opened (it's read now), then Open in trip.
    func inbox(_ language: String, _ locale: String) {
        lang = language
        app.launchArguments = ["-demo", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        XCTAssertTrue(app.buttons["trip-1"].waitForExistence(timeout: 15), "Trips list")
        Thread.sleep(forTimeInterval: 1); shot("inbox-bell")
        XCTAssertTrue(tapWhenReady(app.buttons["openInbox"]), "Bell")
        XCTAssertTrue(app.buttons["inboxReadAll"].waitForExistence(timeout: 5), "Unread ones to mark read")
        Thread.sleep(forTimeInterval: 0.8); shot("inbox-list")
        XCTAssertTrue(tapWhenReady(app.buttons.matching(identifier: "inboxRow").firstMatch), "A notification")
        XCTAssertTrue(app.buttons["inboxOpenTrip"].waitForExistence(timeout: 5), "Its details")
        Thread.sleep(forTimeInterval: 0.8); shot("inbox-detail")
        app.buttons["inboxOpenTrip"].tap()
        // The trip's own bar (Ask about this trip) shows once it has loaded; then it moves to the Plan tab.
        XCTAssertTrue(app.buttons["askAccessory"].waitForExistence(timeout: 20), "The trip opens")
        let plan = app.tabBars.buttons.element(boundBy: 1)
        _ = XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: plan)], timeout: 5)
        XCTAssertTrue(plan.isSelected, "Open day plan lands on the Plan tab")
        Thread.sleep(forTimeInterval: 0.8)
        shot("inbox-opened-trip")
        app.terminate()
    }

    func testInboxEnglish() { inbox("en", "en_US") }
    func testInboxPortugueseBrazil() { inbox("pt-BR", "pt_BR") }
}
