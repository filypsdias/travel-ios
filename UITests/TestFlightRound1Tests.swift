import XCTest

/// TestFlight round 1 (20 Dec 2026), in English and German, with screenshots in round1-screenshots:
/// the first-launch "Choose your language" screen and Account → App language switch the words at once; an earlier
/// widget answer in the planner chat opens its widget again, filled in; a place on the draft opens its card
/// (photo, stars, links, Directions with Apple Maps or Google Maps). The demo's made-up place info stands in for the server.
/// The checklist comes with AI suggestions for the trip (each with its why), to accept or dismiss.
final class TestFlightRound1Tests: XCTestCase {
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

    func pause(_ s: Double = 1) { Thread.sleep(forTimeInterval: s) }

    func tapWhenReady(_ e: XCUIElement, timeout: Double = 10) -> Bool {
        guard e.waitForExistence(timeout: timeout) else { return false }
        e.tap(); return true
    }

    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    func launch(_ extra: [String], _ language: String, _ locale: String) {
        app.launchArguments = extra + ["-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
    }

    func waitForReply(_ timeout: Double = 20) {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: any("plannerDrafting"))
        wait(for: [gone], timeout: timeout)
        pause(0.8)
    }

    func type(_ text: String) {
        let field = app.descendants(matching: .any).matching(identifier: "plannerField").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Planner field")
        field.tap(); pause(0.4)
        field.typeText(text)
        XCTAssertTrue(tapWhenReady(app.buttons["plannerSend"], timeout: 3), "Send")
    }

    /// 1. First launch: the phone's language is ticked; tapping another shows the screen in it at once.
    func chooseLanguage(_ language: String, _ locale: String, title: String, other: String, otherTitle: String) {
        launch(["-intro", "-chooseLanguage"], language, locale)
        let heading = app.staticTexts["languageTitle"]
        XCTAssertTrue(heading.waitForExistence(timeout: 15), "Choose your language comes first")
        XCTAssertEqual(heading.label, title)
        XCTAssertTrue(app.buttons["language-\(language)"].isSelected, "The phone's language is ticked")
        // The list is lazy: the last of the ten shows after a swipe.
        let last = app.buttons["language-zh-Hans"]
        if !last.exists { app.swipeUp(); pause(0.6) }
        XCTAssertTrue(last.waitForExistence(timeout: 3), "Ten languages, down to 简体中文")
        if !app.buttons["language-\(language)"].isHittable { app.swipeDown(); pause(0.6) }
        pause(); shot("01-choose-language")
        XCTAssertTrue(tapWhenReady(app.buttons["language-\(other)"]), "Pick \(other)")
        pause(1.2)
        XCTAssertEqual(heading.label, otherTitle, "The screen switches at once")
        shot("02-choose-language-\(other)")
        XCTAssertTrue(tapWhenReady(app.buttons["languageContinue"]), "Continue")
        XCTAssertTrue(any("introPage-0").waitForExistence(timeout: 8), "Then the intro")
        pause(); shot("03-intro-after-language")
        app.terminate()
    }

    /// 2. Account → App language: Automatic and the ten; a pick changes the words on screen right away.
    func appLanguage(_ language: String, _ locale: String, title: String, other: String, otherTitle: String) {
        launch(["-demo"], language, locale)
        XCTAssertTrue(tapWhenReady(app.buttons["accountMenu"], timeout: 15), "Account menu")
        XCTAssertTrue(tapWhenReady(app.buttons["openAccount"]), "Account")
        XCTAssertTrue(tapWhenReady(app.buttons["openAppLanguage"]), "App language row")
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "App language page")
        XCTAssertTrue(app.buttons["language-auto"].isSelected, "Automatic to start with")
        pause(); shot("04-app-language")
        XCTAssertTrue(tapWhenReady(app.buttons["language-\(other)"]), "Pick \(other)")
        XCTAssertTrue(app.navigationBars[otherTitle].waitForExistence(timeout: 5), "The title switches at once")
        XCTAssertTrue(app.buttons["language-\(other)"].isSelected, "Ticked")
        pause(); shot("05-app-language-\(other)")
        XCTAssertTrue(tapWhenReady(app.buttons["language-auto"]), "Back to Automatic")
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "And back")
        app.terminate()

        // Profile → Language opens the same in-app picker, not the iPhone's Settings.
        launch(["-demo"], language, locale)
        XCTAssertTrue(tapWhenReady(app.buttons["accountMenu"], timeout: 15), "Account menu")
        XCTAssertTrue(tapWhenReady(app.buttons["openProfile"]), "Profile")
        XCTAssertTrue(app.buttons["profileEdit"].waitForExistence(timeout: 8), "Profile opens")
        // The list is lazy and Language is below the fold: it exists only after a swipe.
        let row = app.buttons["profileLanguage"]
        for _ in 0..<3 where !(row.exists && row.isHittable) { app.swipeUp(); pause(0.6) }
        XCTAssertTrue(tapWhenReady(row), "Profile language row")
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "App language page from the profile")
        XCTAssertTrue(app.buttons["language-auto"].isSelected, "Automatic")
        pause(); shot("06-profile-language")
        app.terminate()
    }

    /// 3. Planner: a who answer opens again with what was picked, and a changed answer stays in its place.
    func editAnswer(_ language: String, _ locale: String, editLabel: String) {
        launch(["-demo"], language, locale)
        XCTAssertTrue(tapWhenReady(app.buttons["newTrip"], timeout: 15), "New trip")
        XCTAssertTrue(tapWhenReady(app.buttons["chooseAI"]), "Plan with AI")
        type("New York with a toddler")
        waitForReply()
        let folded = any("plannerBriefFolded")
        if !app.buttons["brief-who"].exists, folded.waitForExistence(timeout: 3) { folded.tap(); pause(0.6) }
        XCTAssertTrue(tapWhenReady(app.buttons["brief-who"]), "Who chip")
        XCTAssertTrue(any("whoWidget").waitForExistence(timeout: 15), "Who widget")
        XCTAssertTrue(tapWhenReady(app.buttons["need-naps"], timeout: 5), "Nap time")
        XCTAssertTrue(tapWhenReady(app.buttons["widgetConfirm"]), "Send who")
        waitForReply()

        let mine = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'myBubble-'"))
        let count = mine.count
        XCTAssertGreaterThanOrEqual(count, 2)
        let answer = mine.element(boundBy: count - 1)
        let before = answer.label
        answer.tap(); pause(0.8)
        let edit = app.buttons["editAnswer"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "Edit answer under your line")
        XCTAssertEqual(edit.label, editLabel)
        shot("06-edit-answer-button")
        edit.tap(); pause(1.2)
        let editor = any("answerEditor")
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "The widget opens under the answer")
        let naps = editor.buttons["need-naps"]
        XCTAssertTrue(naps.waitForExistence(timeout: 3) && naps.isSelected, "Filled in with what was picked")
        shot("07-edit-answer-prefilled")
        XCTAssertTrue(tapWhenReady(editor.buttons["need-stroller"], timeout: 3), "Add Stroller")
        XCTAssertTrue(tapWhenReady(editor.buttons["widgetConfirm"]), "Save the new answer")
        waitForReply()
        XCTAssertFalse(any("answerEditor").exists, "Editor closed")
        XCTAssertNotEqual(mine.element(boundBy: count - 1).label, before, "The answer changed in place")
        XCTAssertEqual(mine.count, count, "Later answers stay, nothing added")
        pause(); shot("08-edit-answer-done")
        app.terminate()
    }

    /// 4. Plan: the draft's places have photos and stars; one opens its card with links and Directions.
    func placeCard(_ language: String, _ locale: String) {
        launch(["-demo"], language, locale)
        XCTAssertTrue(tapWhenReady(app.buttons["newTrip"], timeout: 15), "New trip")
        XCTAssertTrue(tapWhenReady(app.buttons["chooseAI"]), "Plan with AI")
        type("New York with a toddler")
        for chip in ["In May, 4 days", "Two adults and a toddler", "R$ 10.000", "Relaxed"] {
            XCTAssertTrue(tapWhenReady(app.buttons["chip-\(chip)"], timeout: 15), "Next question (\(chip))")
            pause(0.8)
        }
        XCTAssertTrue(tapWhenReady(app.buttons["pick-Attractions"], timeout: 15), "Interests")
        XCTAssertTrue(tapWhenReady(app.buttons["picksContinue"], timeout: 3))
        XCTAssertTrue(app.staticTexts["planTitle"].waitForExistence(timeout: 20), "Draft on the Plan tab")
        let rating = app.descendants(matching: .any)["placeRating"].firstMatch
        XCTAssertTrue(rating.waitForExistence(timeout: 10), "Stars from the place info")
        pause(1.5); shot("09-plan-place-cards")
        XCTAssertTrue(tapWhenReady(app.buttons["placeCard-1-1"]), "Open the first place")
        XCTAssertTrue(any("placeDetail").waitForExistence(timeout: 5), "Place card")
        XCTAssertTrue(any("placeWebsite").waitForExistence(timeout: 3), "Website")
        XCTAssertTrue(any("placeWiki").exists, "Wikipedia")
        XCTAssertTrue(any("placeHours").exists, "Opening hours")
        pause(1.5); shot("10-place-detail")
        XCTAssertTrue(tapWhenReady(app.buttons["placeDirections"]), "Directions")
        XCTAssertTrue(app.buttons["openInAppleMaps"].waitForExistence(timeout: 5), "Apple Maps")
        XCTAssertTrue(app.buttons["openInGoogleMaps"].exists, "Google Maps")
        pause(0.8); shot("11-place-directions")
        if app.buttons["mapsCancel"].exists { app.buttons["mapsCancel"].tap() }
        else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap() }
        pause(1)
        XCTAssertTrue(tapWhenReady(app.buttons["placeDetailDone"]), "Close the card")
        app.terminate()
    }

    /// 5. Checklist: opened for the first time, it comes with AI suggestions for the trip, each saying why;
    /// one is accepted onto the list and one dismissed.
    func aiChecklist(_ language: String, _ locale: String) {
        launch(["-demo"], language, locale)
        let pass = app.buttons["trip-1"]
        XCTAssertTrue(pass.waitForExistence(timeout: 15), "Demo trip")
        pause(1)
        pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5), "Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens")
        pause(1.5)
        // Lists (the last tab) opens on the checklist, with the suggestions folded away under it.
        XCTAssertTrue(tapWhenReady(app.tripTabs.element(boundBy: 4), timeout: 5), "Lists tab")
        XCTAssertTrue(app.buttons["aiSuggestions"].waitForExistence(timeout: 8), "AI suggestions")
        XCTAssertFalse(app.staticTexts["Check that passports are valid for the trip"].exists, "Folded until asked for")
        XCTAssertTrue(app.unfold("aiSuggestions"), "Unfolds")
        if any("taskSuggesting").waitForExistence(timeout: 2) { shot("12-checklist-suggesting") }
        XCTAssertTrue(app.staticTexts["Check that passports are valid for the trip"].waitForExistence(timeout: 10), "Suggested for a trip abroad")
        let why = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'suggestionWhy-'")).firstMatch
        XCTAssertTrue(why.waitForExistence(timeout: 3), "Each suggestion says why")
        pause(); shot("13-checklist-ai")
        // "Accept all" comes after the last suggestion, below the screen: the list only builds it once scrolled to.
        let all = app.buttons["acceptAllTasks"]
        var swipes = 0
        while !all.exists && swipes < 4 { app.swipeUp(); pause(0.5); swipes += 1 }
        XCTAssertTrue(all.waitForExistence(timeout: 3), "Accept all")
        for _ in 0..<swipes { app.swipeDown(); pause(0.5) }

        let accept = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'acceptSuggestion-'")).firstMatch
        XCTAssertTrue(accept.waitForExistence(timeout: 3), "Accept")
        let accepted = accept.identifier
        accept.tap(); pause(1.5)
        XCTAssertFalse(app.buttons[accepted].exists, "Accepted: no longer a suggestion")
        XCTAssertTrue(any("undo").waitForExistence(timeout: 3), "Undo")
        shot("14-checklist-accepted")

        let dismiss = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'dismissSuggestion-'")).firstMatch
        XCTAssertTrue(dismiss.waitForExistence(timeout: 3), "Dismiss")
        let dismissed = dismiss.identifier
        dismiss.tap(); pause(1.5)
        XCTAssertFalse(app.buttons[dismissed].exists, "Dismissed: gone")
        shot("15-checklist-dismissed")
        app.terminate()
    }

    func testEnglish() {
        lang = "en"
        chooseLanguage("en", "en_US", title: "Choose your language", other: "fr", otherTitle: "Choisis ta langue")
        appLanguage("en", "en_US", title: "App language", other: "de", otherTitle: "App-Sprache")
        editAnswer("en", "en_US", editLabel: "Edit answer")
        placeCard("en", "en_US")
        aiChecklist("en", "en_US")
    }

    func testGerman() {
        lang = "de"
        chooseLanguage("de", "de_DE", title: "Wähle deine Sprache", other: "fr", otherTitle: "Choisis ta langue")
        appLanguage("de", "de_DE", title: "App-Sprache", other: "en", otherTitle: "App language")
        editAnswer("de", "de_DE", editLabel: "Antwort bearbeiten")
        placeCard("de", "de_DE")
        aiChecklist("de", "de_DE")
    }
}
