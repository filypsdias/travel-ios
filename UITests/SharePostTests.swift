import XCTest

/// Share → Tripola with a made-up post (-demo -sharePost shows the share menu's screen in the app): pick the places, change the
/// trip, add; and a new trip. English and German; screenshots in sharepost-screenshots.
/// The share menu itself (another app's Share button) needs a signed build on an iPhone.
final class SharePostTests: XCTestCase {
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

    func open(_ language: String, _ locale: String, _ more: [String] = []) {
        lang = language
        app.launchArguments = ["-demo", "-sharePost", "-AppleLanguages", "(\(language))", "-AppleLocale", locale] + more
        app.launch()
        XCTAssertTrue(app.buttons["sharePostPlace"].firstMatch.waitForExistence(timeout: 20), "The post's places")
        Thread.sleep(forTimeInterval: 0.8)
    }

    func flow(_ language: String, _ locale: String) {
        // Another trip than the suggested new one, with one place left out.
        open(language, locale)
        let places = app.buttons.matching(identifier: "sharePostPlace")
        XCTAssertEqual(places.count, 3)
        XCTAssertTrue(places.element(boundBy: 0).isSelected, "Places start ticked")
        shot("1-check")
        places.element(boundBy: 1).tap()
        XCTAssertFalse(places.element(boundBy: 1).isSelected)
        app.buttons["sharePostTrip"].tap()
        let trip = app.buttons["sharePostTrip-1"]
        XCTAssertTrue(trip.waitForExistence(timeout: 5), "The trips to choose from")
        Thread.sleep(forTimeInterval: 0.6); shot("2-trips")
        trip.tap()
        let save = app.buttons["sharePostSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["sharePostNewTitle"].exists, "No new trip's name once a trip is picked")
        Thread.sleep(forTimeInterval: 0.6); shot("3-picked")
        save.tap()
        XCTAssertTrue(app.staticTexts["sharePostDone"].waitForExistence(timeout: 5), "Added")
        Thread.sleep(forTimeInterval: 0.6); shot("4-added")
        app.buttons["sharePostFinish"].tap()
        XCTAssertTrue(app.staticTexts["sharePostDone"].waitForNonExistence(timeout: 5), "Done closes it")
        app.terminate()

        // The suggested new trip.
        open(language, locale)
        let name = app.textFields["sharePostNewTitle"]
        if !name.isHittable { app.swipeUp() }
        XCTAssertEqual(name.value as? String, "New York")
        shot("5-new-trip")
        app.buttons["sharePostSave"].tap()
        XCTAssertTrue(app.staticTexts["sharePostDone"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["sharePostDone"].label.contains("New York"))
        app.terminate()

        // No caption and nothing in the picture: the post itself goes to a trip.
        open(language, locale, ["-noCaption"])
        XCTAssertEqual(places.count, 1, "Only the post itself")
        XCTAssertTrue(places.element(boundBy: 0).isSelected)
        shot("6-no-caption")
        app.buttons["sharePostTrip"].tap()
        XCTAssertTrue(trip.waitForExistence(timeout: 5))
        trip.tap()
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(app.staticTexts["sharePostDone"].waitForExistence(timeout: 5), "Added")
        app.terminate()
    }

    func testEnglish() { flow("en", "en_US") }
    func testGerman() { flow("de", "de_DE") }
}
