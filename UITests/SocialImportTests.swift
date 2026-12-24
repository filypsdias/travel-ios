import XCTest

/// Days → Import from social media, with the demo's made-up post: paste, choose, save, view the saved ideas.
/// English and German (long words); screenshots in social-screenshots. The demo saves to its own trip.
final class SocialImportTests: XCTestCase {
    var app: XCUIApplication!
    var lang = ""

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.8)
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = "\(lang)-\(name)"
        a.lifetime = .keepAlways
        add(a)
    }

    func tap(_ e: XCUIElement, _ what: String) {
        XCTAssertTrue(e.waitForExistence(timeout: 15), what)
        e.tap()
    }

    func flow(_ language: String, _ locale: String) {
        lang = language
        app.launchArguments = ["-demo", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        Thread.sleep(forTimeInterval: 1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        tap(app.buttons["openTrip"], "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        tap(app.tabBars.buttons.element(boundBy: 1), "Plan")

        let entry = app.buttons["socialImport"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "The entry on Days")
        shot("1-entry")
        entry.tap()

        let link = app.textFields["socialLink"]
        tap(link, "The link field")
        link.typeText("instagram.com\n")
        XCTAssertTrue(app.staticTexts["socialInvalid"].waitForExistence(timeout: 5), "Not a post's link")
        XCTAssertFalse(app.buttons["socialFind"].isEnabled)
        shot("2-invalid")
        tap(app.buttons["Clear link"].firstMatch.exists ? app.buttons["Clear link"].firstMatch : app.buttons["Link löschen"].firstMatch, "Clear")
        link.tap()
        link.typeText("https://www.instagram.com/p/demo/\n")
        shot("3-link")
        tap(app.buttons["socialFind"], "Find places")

        let places = app.buttons.matching(identifier: "socialPlace")
        XCTAssertTrue(places.firstMatch.waitForExistence(timeout: 10), "What was found")
        XCTAssertEqual(places.count, 3)
        places.element(boundBy: 1).tap()
        XCTAssertFalse(places.element(boundBy: 1).isSelected)
        shot("4-review")
        tap(app.buttons["socialTrip"], "Save to")
        XCTAssertTrue(app.buttons["socialTrip-1"].waitForExistence(timeout: 5), "The trips to choose from")
        shot("5-trips")
        tap(app.buttons["socialTripDone"], "Done")

        tap(app.buttons["socialSave"], "Save")
        XCTAssertTrue(app.staticTexts["socialSaved"].waitForExistence(timeout: 10), "Saved")
        shot("6-saved")
        tap(app.buttons["socialView"], "View saved ideas")
        XCTAssertTrue(app.staticTexts["socialSaved"].waitForNonExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1.5)
        shot("7-ideas")

        // By hand, without a read.
        app.terminate()
        app.launch()
        XCTAssertTrue(pass.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        tap(app.buttons["openTrip"], "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15))
        tap(app.tabBars.buttons.element(boundBy: 1), "Plan")
        tap(app.buttons["socialImport"].firstMatch, "Import")
        tap(link, "The link field")
        link.typeText("https://vm.tiktok.com/ZMabc/\n")
        tap(app.buttons["socialManual"], "Without AI")
        let name = app.textFields["socialName"]
        tap(name, "Place name")
        name.typeText("South Pointe Park")
        shot("8-manual")
        tap(app.buttons["socialSave"], "Save")
        XCTAssertTrue(app.staticTexts["socialSaved"].waitForExistence(timeout: 10))
        app.terminate()
    }

    /// Plan (+) → a post's link fills in the form; what was typed stays; nothing is saved before Save.
    func planFlow(_ language: String, _ locale: String) {
        lang = language
        app.launchArguments = ["-demo", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Trips wallet")
        Thread.sleep(forTimeInterval: 1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        tap(app.buttons["openTrip"], "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        tap(app.tabBars.buttons.element(boundBy: 1), "Plan")
        tap(app.buttons["addPlan"].firstMatch, "Add plan")

        let link = app.textFields["planLink"], title = app.textFields["planTitle"]
        XCTAssertTrue(link.waitForExistence(timeout: 10), "The link comes first")
        XCTAssertLessThan(link.frame.minY, title.frame.minY)
        shot("plan-1-empty")

        // Not a post: said so, and nothing is filled in.
        link.tap()
        link.typeText("instagram.com\n")
        XCTAssertTrue(app.staticTexts["planLinkInvalid"].waitForExistence(timeout: 5))
        tap(app.buttons["planLinkClear"], "Clear link")

        // One place: the title is filled in.
        link.tap()
        link.typeText("https://www.instagram.com/p/one-place/\n")
        XCTAssertTrue(app.descendants(matching: .any)["planFromPost"].firstMatch.waitForExistence(timeout: 10), "Filled in")
        XCTAssertEqual(title.value as? String, "Juliana's Pizza")
        shot("plan-2-filled")

        // Several places: one is picked, and a typed title stays.
        tap(app.buttons["planLinkClear"], "Clear link")
        XCTAssertNotEqual(title.value as? String, "Juliana's Pizza", "Goes with its link")
        title.tap()
        title.typeText("Our day\n")
        link.tap()
        link.typeText("https://www.instagram.com/p/demo/\n")
        let places = app.buttons.matching(identifier: "planPlace")
        XCTAssertTrue(places.firstMatch.waitForExistence(timeout: 10), "Places to pick from")
        XCTAssertEqual(places.count, 3)
        shot("plan-3-several")
        places.element(boundBy: 0).tap()
        XCTAssertTrue(places.element(boundBy: 0).isSelected)
        XCTAssertEqual(title.value as? String, "Our day")
        shot("plan-4-picked")
        tap(app.buttons["savePlan"], "Save")
        XCTAssertTrue(title.waitForNonExistence(timeout: 8), "Saved and closed")
        app.terminate()
    }

    func testPlanFromAPostEnglish() { planFlow("en", "en_US") }
    func testPlanFromAPostGerman() { planFlow("de", "de_DE") }
    func testEnglish() { flow("en", "en_US") }
    func testGerman() { flow("de", "de_DE") }
}
