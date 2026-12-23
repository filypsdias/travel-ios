import XCTest

/// Must-see places (board 5) in the demo, recorded: after the interests, search "Statue" and pin it, add "a Broadway show"
/// as a wish, then five suggested cards (like 3 by swipe and button, skip 2), the recap, and the draft with the 📌 / ♥ places
/// in the days and the skipped ones left out. Then in Portuguese: "Nothing in mind yet" goes straight to the cards.
final class PlannerMustSeeTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func pause(_ s: Double = 1) { Thread.sleep(forTimeInterval: s) }

    func tapWhenReady(_ e: XCUIElement, timeout: Double = 10) -> Bool {
        guard e.waitForExistence(timeout: timeout) else { return false }
        if !e.isHittable { app.swipeUp(velocity: .slow); pause(0.5) }
        e.tap(); return true
    }

    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    func waitForReply(_ timeout: Double = 20) {
        let drafting = any("plannerDrafting")
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: drafting)
        wait(for: [gone], timeout: timeout)
        pause(0.8)
    }

    /// Types the trip, then answers the interests tiles: the must-see question comes next.
    func startTrip(_ text: String) {
        app.launch()
        XCTAssertTrue(tapWhenReady(app.buttons["newTrip"], timeout: 15), "New trip")
        XCTAssertTrue(tapWhenReady(app.buttons["chooseAI"]), "Plan with AI")
        let field = app.descendants(matching: .any).matching(identifier: "plannerField").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Planner field")
        field.tap(); pause(0.4)
        field.typeText(text)
        XCTAssertTrue(tapWhenReady(app.buttons["plannerSend"], timeout: 3), "Send")
        waitForReply()
        let folded = any("plannerBriefFolded")
        if !app.buttons["brief-interests"].exists, folded.waitForExistence(timeout: 3) { folded.tap(); pause(0.6) }
        XCTAssertTrue(tapWhenReady(app.buttons["brief-interests"]), "Interests chip")
        XCTAssertTrue(any("tilesWidget").waitForExistence(timeout: 15), "Tiles")
        for t in ["kids", "museums"] { XCTAssertTrue(tapWhenReady(app.buttons["tile-\(t)"], timeout: 3), "Tile \(t)"); pause(0.3) }
        XCTAssertTrue(tapWhenReady(app.buttons["widgetConfirm"]), "Interests done")
        waitForReply()
    }

    /// The recap is open once its "Draft my trip" button shows.
    var recap: XCUIElement { app.buttons["mustDraft"] }

    /// The 📌 / ♥ badges on the places in the days.
    func badges(_ id: String) -> XCUIElementQuery { app.descendants(matching: .any).matching(identifier: id) }

    /// The card in view's position, "2 / 5".
    var progress: String { any("mustProgress").label }

    func testMustSeeEnglish() throws {
        app.launchArguments = ["-demo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        startTrip("New York with a toddler")

        // W12a: the search box finds the real place; picks become dark 📌 pills.
        XCTAssertTrue(any("mustPickWidget").waitForExistence(timeout: 10), "Must-see question after the interests")
        XCTAssertTrue(app.staticTexts["Is there anything in New York you already know you want to see? I'll make sure it's in the plan."].exists, "The question")
        pause(0.8); shot("m01-ask")
        let search = app.textFields["mustSearch"]
        XCTAssertTrue(tapWhenReady(search), "Search box")
        search.typeText("Statue")
        let statue = app.buttons["mustResult-Statue of Liberty"]
        XCTAssertTrue(statue.waitForExistence(timeout: 8), "Statue of Liberty found")
        pause(1.2); shot("m02-search")
        statue.tap(); pause(0.8)
        XCTAssertTrue(any("mustPin-Statue of Liberty").exists, "Pinned")

        // Free text that isn't a place on the list: a wish in the person's own words.
        search.typeText("a Broadway show")
        XCTAssertTrue(tapWhenReady(app.buttons["mustAddText"], timeout: 8), "Add the wish")
        pause(0.6)
        XCTAssertTrue(any("mustPin-a Broadway show").exists, "Wish pinned")
        search.typeText("\n"); pause(0.8)
        shot("m03-pins")
        XCTAssertTrue(tapWhenReady(app.buttons["mustDone"]), "Done · show me ideas")
        waitForReply()

        // W12b: five cards, one at a time, each a real place with its photo credit and "✓ why it fits".
        XCTAssertTrue(any("mustCardsWidget").waitForExistence(timeout: 10), "Cards")
        let card = any("mustCard")
        XCTAssertTrue(card.waitForExistence(timeout: 5), "A card")
        XCTAssertEqual(progress, "1 / 5")
        XCTAssertTrue(card.label.contains("Central Park Zoo"), "First card, got \(card.label)")
        XCTAssertTrue(card.label.contains("Photo: Tim Rodenberg / Wikimedia Commons"), "Photo credit shown, got \(card.label)")
        XCTAssertTrue(card.label.contains("✓ Toddlers · animals"), "Why it fits")
        // The brief shows the step running: "2 + picking…".
        XCTAssertTrue(any("plannerBriefFolded").label.contains("2 + picking…"), "Brief chip picking, got \(any("plannerBriefFolded").label)")
        pause(2); shot("m04-card")

        // Like by swiping right, then the buttons: ♥ AMNH, skip Brooklyn Bridge, ♥ Bryant Park, swipe left on the Empire State.
        card.swipeRight(velocity: .default); pause(1.2)
        if progress != "2 / 5" { XCTFail("Swipe right didn't like the card (\(progress))"); app.buttons["mustLike"].tap(); pause(1) }
        XCTAssertTrue(tapWhenReady(app.buttons["mustLike"]), "Interested"); pause(1.4)
        XCTAssertTrue(any("mustCard").label.contains("Brooklyn Bridge"))
        shot("m05-card3")
        XCTAssertTrue(tapWhenReady(app.buttons["mustSkip"]), "Skip"); pause(1.4)
        XCTAssertTrue(tapWhenReady(app.buttons["mustLike"]), "Interested"); pause(1.4)
        XCTAssertEqual(progress, "5 / 5")
        any("mustCard").swipeLeft(velocity: .default); pause(1.4)
        if !recap.waitForExistence(timeout: 4) { XCTFail("Swipe left didn't skip the last card"); _ = tapWhenReady(app.buttons["mustSkip"], timeout: 2); pause(1) }

        // The recap: 📌 yours, ♥ liked, "2 skipped · undo".
        XCTAssertTrue(recap.waitForExistence(timeout: 5), "Recap")
        for name in ["Statue of Liberty", "a Broadway show", "Central Park Zoo", "American Museum of Natural History", "Bryant Park"] {
            XCTAssertTrue(any("mustRecap-\(name)").exists, "\(name) in the recap")
        }
        XCTAssertTrue(app.staticTexts["mustSkipped"].label.hasPrefix("2 skipped"), "Skipped line, got \(app.staticTexts["mustSkipped"].label)")
        XCTAssertTrue(app.buttons["mustUndo"].exists, "Undo")
        // Opening the recap scrolls its last button into view, above the message box.
        pause(1.5)
        XCTAssertTrue(app.buttons["mustMore"].isHittable, "Show 5 more spots in view")
        let more = app.buttons["mustMore"].frame, field = app.descendants(matching: .any)["plannerField"].frame
        XCTAssertLessThanOrEqual(more.maxY, field.minY, "Show 5 more spots above the message box (\(more) vs \(field))")
        shot("m06-recap")

        // Draft my trip: every pin and like is in the days, marked; the skipped places are not.
        XCTAssertTrue(tapWhenReady(app.buttons["mustDraft"]), "Draft my trip")
        waitForReply()
        XCTAssertTrue(app.staticTexts["planTitle"].waitForExistence(timeout: 10), "The plan")
        pause(1.5)
        let pins = badges("mustBadgePin"), likes = badges("mustBadgeLike")
        XCTAssertEqual(pins.count, 2, "Both pins in the days")
        XCTAssertEqual(likes.count, 3, "All three likes in the days")
        XCTAssertEqual(pins.firstMatch.label, "📌 Yours")
        XCTAssertEqual(likes.firstMatch.label, "♥ Liked")
        XCTAssertTrue(app.staticTexts["Statue of Liberty"].exists)
        XCTAssertTrue(app.staticTexts["The Lion King on Broadway"].exists, "The wish became a real show")
        XCTAssertFalse(app.staticTexts["Brooklyn Bridge"].exists, "Skipped: not in the days")
        XCTAssertFalse(app.staticTexts["Empire State Building"].exists, "Skipped: not in the days")
        // Costs in the en-US trip currency.
        let costs = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '$'"))
        XCTAssertGreaterThan(costs.count, 0, "Costs shown")
        for c in costs.allElementsBoundByIndex.prefix(12) { XCTAssertTrue(c.label.contains("US$"), "Cost in US dollars, got \(c.label)") }
        app.swipeUp(velocity: .slow); pause(1.2)
        shot("m07-days")
        app.swipeUp(velocity: .slow); pause(1.2)
        shot("m08-days-more")
        app.swipeUp(velocity: .slow); pause(1.5)
    }

    /// Portuguese: the labels come from the server in the person's language; "Nada em mente ainda" skips to the cards.
    func testMustSeePortuguese() throws {
        app.launchArguments = ["-demo", "-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR"]
        startTrip("Nova York com uma criança")
        XCTAssertTrue(any("mustPickWidget").waitForExistence(timeout: 10), "Pergunta dos imperdíveis")
        XCTAssertEqual(app.buttons["mustDone"].label, "Pronto · me dê ideias")
        XCTAssertEqual(app.textFields["mustSearch"].placeholderValue, "Buscar lugares em New York")
        pause(0.8); shot("m11-ptBR-ask")
        XCTAssertTrue(tapWhenReady(app.buttons["mustNone"]), "Nada em mente ainda")
        waitForReply()
        let card = any("mustCard")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "Cartões")
        // Nothing pinned, so the Statue is the first card.
        XCTAssertTrue(card.label.contains("Statue of Liberty"), "Primeiro cartão, got \(card.label)")
        XCTAssertTrue(card.label.contains("Foto: AskALotl / Wikimedia Commons"), "Crédito da foto, got \(card.label)")
        XCTAssertTrue(card.label.contains("✓ Primeira visita"), "Tag em português, got \(card.label)")
        XCTAssertTrue(app.buttons["mustLike"].label.contains("Tenho interesse"))
        XCTAssertTrue(any("plannerBriefFolded").label.contains("0 + escolhendo…"), "got \(any("plannerBriefFolded").label)")
        pause(1.5); shot("m12-ptBR-card")
        XCTAssertTrue(tapWhenReady(app.buttons["mustLike"])); pause(1.2)
        XCTAssertTrue(tapWhenReady(app.buttons["mustLike"])); pause(1.2)
        XCTAssertTrue(tapWhenReady(app.buttons["mustSkip"])); pause(1.2)
        XCTAssertTrue(tapWhenReady(app.buttons["mustToRecap"]), "Montar com 2 imperdíveis")
        XCTAssertTrue(recap.waitForExistence(timeout: 5), "Resumo")
        XCTAssertTrue(app.staticTexts["mustSkipped"].label.hasPrefix("1 pulados"), "got \(app.staticTexts["mustSkipped"].label)")
        pause(1.2); shot("m13-ptBR-recap")
        XCTAssertTrue(tapWhenReady(app.buttons["mustDraft"]), "Montar minha viagem")
        waitForReply()
        XCTAssertTrue(app.staticTexts["planTitle"].waitForExistence(timeout: 10))
        let likes = badges("mustBadgeLike")
        XCTAssertEqual(likes.count, 2)
        XCTAssertEqual(likes.firstMatch.label, "♥ Curtido")
        XCTAssertEqual(badges("mustBadgePin").count, 0, "Nada fixado")
        XCTAssertFalse(app.staticTexts["Brooklyn Bridge"].exists, "Pulado")
        app.swipeUp(velocity: .slow); pause(1)
        shot("m14-ptBR-days")
    }
}
