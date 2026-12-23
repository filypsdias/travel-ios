import XCTest

/// Planner round 2 (travel #120) in the demo, with a screenshot of each: the drafting plane, who with needs,
/// several months then their comparison, interest tiles, and the budget in another currency with a typed amount;
/// then the budget in Portuguese with reais.
final class PlannerRound2Tests: XCTestCase {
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
        e.tap(); return true
    }

    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    func buttons(startingWith prefix: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    }

    /// Waits for the AI's turn to finish (the drafting card goes away).
    func waitForReply(_ timeout: Double = 20) {
        let drafting = any("plannerDrafting")
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: drafting)
        wait(for: [gone], timeout: timeout)
        pause(0.8)
    }

    /// A chip of the trip brief: asks that topic again, with its widget.
    func edit(_ topic: String, widget: String) -> Bool {
        // With a widget open the brief is folded to one line: a tap shows its chips again.
        let folded = app.buttons["plannerBriefFolded"]
        let chip = app.buttons["brief-\(topic)"]
        if !chip.exists, folded.waitForExistence(timeout: 3) {
            folded.tap()
            if !chip.waitForExistence(timeout: 2), folded.exists, folded.isHittable {
                folded.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
            }
        }
        guard tapWhenReady(chip) else { return false }
        let ok = any(widget).waitForExistence(timeout: 15)
        pause(1)
        return ok
    }

    func testPlannerWidgetsAndDrafting() throws {
        app.launchArguments = ["-demo", "-slowPlanner", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(tapWhenReady(app.buttons["newTrip"], timeout: 15), "New trip")
        XCTAssertTrue(tapWhenReady(app.buttons["chooseAI"]), "Plan with AI")
        XCTAssertTrue(app.staticTexts["plannerHeading"].waitForExistence(timeout: 5), "Planner opens")

        // Drafting: the plane and "Drafting your trip…" with the days done; the input is locked meanwhile.
        let field = app.descendants(matching: .any).matching(identifier: "plannerField").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Planner field")
        field.tap(); pause(0.4)
        field.typeText("Orlando with a toddler")
        XCTAssertTrue(tapWhenReady(app.buttons["plannerSend"], timeout: 3), "Send")
        XCTAssertTrue(any("plannerDrafting").waitForExistence(timeout: 5), "Drafting animation")
        pause(2.5)
        XCTAssertTrue(app.staticTexts["Drafting your trip…"].exists, "Drafting text")
        XCTAssertFalse(app.buttons["plannerSend"].isEnabled, "Locked while drafting")
        shot("r01-drafting")
        waitForReply()

        // Who: one column of counts, and what to plan around.
        XCTAssertTrue(edit("who", widget: "whoWidget"), "Who widget")
        let kids = app.steppers["whoKids"]
        if kids.exists { kids.buttons.element(boundBy: 1).tap(); pause(0.6) }
        XCTAssertTrue(tapWhenReady(app.buttons["need-stroller"], timeout: 5), "Needs chips")
        XCTAssertTrue(tapWhenReady(app.buttons["need-naps"], timeout: 3))
        pause(0.8); shot("r02-who-needs")
        XCTAssertTrue(tapWhenReady(app.buttons["widgetConfirm"]), "Send who")
        waitForReply()

        // When: three months picked, then compared (estimates, one suggested), then one confirmed.
        XCTAssertTrue(edit("when", widget: "whenWidget"), "When widget")
        let months = buttons(startingWith: "month-")
        XCTAssertGreaterThanOrEqual(months.count, 3, "Months to pick")
        for i in [1, 2, 4] where i < months.count { months.element(boundBy: i).tap(); pause(0.5) }
        XCTAssertTrue(any("whenMultiHint").exists, "Pick several hint")
        pause(0.6); shot("r03-when-multi")
        XCTAssertTrue(tapWhenReady(app.buttons["widgetConfirm"]), "Compare these months")
        waitForReply()
        XCTAssertTrue(any("compareWidget").waitForExistence(timeout: 10), "Compare cards")
        XCTAssertTrue(any("compareSuggested").exists, "A suggested month")
        pause(0.8); shot("r04-compare")
        let rows = buttons(startingWith: "compare-")
        XCTAssertEqual(rows.count, 3, "One card per month")
        if rows.count > 1 { rows.element(boundBy: 1).tap() }
        waitForReply()

        // Interests: icon tiles, several at once.
        XCTAssertTrue(edit("interests", widget: "tilesWidget"), "Tiles widget")
        for t in ["food", "theme_parks", "nature"] { XCTAssertTrue(tapWhenReady(app.buttons["tile-\(t)"], timeout: 3), "Tile \(t)"); pause(0.4) }
        XCTAssertTrue(app.buttons["tilesChoose"].exists, "You choose")
        pause(0.6); shot("r05-tiles")
        XCTAssertTrue(tapWhenReady(app.buttons["widgetConfirm"]), "Tiles done")
        // The picks show ✓ in the brief at once: on the folded line while the reply drafts, or on the Interests chip once it's back.
        let folded = any("plannerBriefFolded"), chip = app.buttons["brief-interests"]
        XCTAssertTrue(folded.waitForExistence(timeout: 3) || chip.exists, "Brief shown")
        let ticked = folded.exists ? folded.label : chip.label
        XCTAssertTrue(ticked.contains("Food"), "Interests ticked at once, got \(ticked)")
        waitForReply()

        // Budget: the symbol before the amount is the currency picker; switch to dollars, then type the amount like money.
        guard edit("budget", widget: "budgetWidget") else { XCTFail("Budget widget"); return }
        XCTAssertFalse(app.buttons["brief-who"].isHittable && app.buttons["brief-who"].frame.maxY > any("budgetWidget").frame.minY,
                       "The brief doesn't cover the widget")
        shot("r06-budget")
        XCTAssertTrue(tapWhenReady(any("budgetCurrency"), timeout: 5), "Currency picker on the symbol")
        pause(0.8); shot("r07-budget-currencies")
        let usd = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'USD'")).firstMatch
        XCTAssertTrue(tapWhenReady(usd, timeout: 5), "US dollars")
        pause(1)
        XCTAssertTrue(app.buttons["budgetAmount"].label.hasPrefix("$"), "Amounts in dollars, got \(app.buttons["budgetAmount"].label)")
        XCTAssertTrue(tapWhenReady(app.buttons["budgetAmount"]), "Tap the amount")
        let amount = app.textFields["budgetAmountField"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5), "Amount field")
        if !amount.hasFocus { amount.tap() }
        // Clear what's there, then type 7-8-0-0-0-0: 7,800.00.
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12))
        amount.typeText("7800001")
        amount.typeText(XCUIKeyboardKey.delete.rawValue)
        pause(0.8)
        XCTAssertEqual(any("budgetAmountTyped").label, "7,800.00", "Money mask shown")
        shot("r08-budget-typed")
        XCTAssertTrue(tapWhenReady(app.buttons["budgetAmountDone"], timeout: 3), "Done typing")
        pause(1)
        XCTAssertTrue(app.buttons["budgetAmount"].label.contains("7,800"), "Typed amount kept, got \(app.buttons["budgetAmount"].label)")
        shot("r09-budget-done")
        XCTAssertTrue(tapWhenReady(app.buttons["widgetConfirm"]), "Use this budget")
        waitForReply()
        shot("r10-after-budget")
    }

    /// The budget in Portuguese with reais (the default): "R$" picker before the number, typed as 7.800,00.
    func testPlannerBudgetPortuguese() throws {
        app.launchArguments = ["-demo", "-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR"]
        app.launch()
        XCTAssertTrue(tapWhenReady(app.buttons["newTrip"], timeout: 15), "New trip")
        XCTAssertTrue(tapWhenReady(app.buttons["chooseAI"]), "Plan with AI")
        let field = app.descendants(matching: .any).matching(identifier: "plannerField").firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Planner field")
        field.tap(); pause(0.4)
        field.typeText("Orlando com uma criança")
        XCTAssertTrue(tapWhenReady(app.buttons["plannerSend"], timeout: 3), "Send")
        waitForReply()
        XCTAssertTrue(edit("budget", widget: "budgetWidget"), "Budget widget")
        let currency = any("budgetCurrency")
        XCTAssertTrue(currency.waitForExistence(timeout: 5), "Currency picker")
        XCTAssertTrue((currency.value as? String ?? "").hasPrefix("BRL"), "Reais by default, got \(currency.value ?? "nil")")
        XCTAssertTrue(app.buttons["budgetAmount"].label.hasPrefix("R$"), "Amount in reais, got \(app.buttons["budgetAmount"].label)")
        XCTAssertTrue(tapWhenReady(app.buttons["budgetAmount"]), "Tap the amount")
        let amount = app.textFields["budgetAmountField"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5), "Amount field")
        if !amount.hasFocus { amount.tap() }
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12))
        amount.typeText("780000")
        pause(0.8)
        XCTAssertEqual(any("budgetAmountTyped").label, "7.800,00", "Money mask shown in Portuguese")
        shot("r11-budget-ptBR-typed")
        XCTAssertTrue(tapWhenReady(app.buttons["budgetAmountDone"], timeout: 3), "Done typing")
        pause(1)
        XCTAssertEqual(app.buttons["budgetAmount"].label, "R$ 7.800", "One format: R$ 7.800")
        shot("r12-budget-ptBR-done")
    }
}
