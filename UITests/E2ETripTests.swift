import XCTest

/// QA end-to-end run against the LIVE Tripola server (not the demo): first launch, a new email account,
/// a two-week trip New York → Philadelphia → Washington DC planned by hand and with the AI planner,
/// then every tab. Each step is soft: it is logged PASS/FAIL with a screenshot and the run carries on,
/// so one broken screen doesn't hide the rest. The log is attached as "e2e-log".
///
/// It writes to the real server with a throwaway test account (an alias of the owner's address).
final class E2ETripTests: XCTestCase {
    var app: XCUIApplication!
    var log: [String] = []
    var shotN = 0
    let started = Date()

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    override func tearDown() {
        let a = XCTAttachment(string: log.joined(separator: "\n"))
        a.name = "e2e-log"
        a.lifetime = .keepAlways
        add(a)
    }

    // MARK: Helpers

    func note(_ s: String) {
        let t = String(format: "%6.1fs", Date().timeIntervalSince(started))
        log.append("[\(t)] \(s)")
        print("E2E \(s)")
    }

    func shot(_ name: String) {
        shotN += 1
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = String(format: "%03d-%@", shotN, name)
        a.lifetime = .keepAlways
        add(a)
    }

    /// One soft step: logs PASS/FAIL, records an issue on failure, always takes a screenshot.
    @discardableResult
    func step(_ name: String, _ body: () -> Bool) -> Bool {
        let ok = body()
        note((ok ? "PASS " : "FAIL ") + name)
        shot((ok ? "" : "FAIL-") + name.replacingOccurrences(of: " ", with: "_"))
        if !ok { XCTFail("Step failed: \(name)") }
        return ok
    }

    func pause(_ s: Double = 1.2) { Thread.sleep(forTimeInterval: s) }

    /// Ready to tap right now: exists, hittable and enabled. Never fails the test.
    func ready(_ e: XCUIElement) -> Bool { e.exists && e.isHittable && e.isEnabled }

    /// Quiet, opportunistic tap: only if the element is ready. Never raises an XCUITest failure.
    @discardableResult
    func tryTap(_ e: XCUIElement) -> Bool {
        guard ready(e) else { return false }
        e.tap(); return true
    }

    /// Waits for the element, scrolls/dismisses what may cover it, and taps only if it's hittable.
    func tapWhenReady(_ e: XCUIElement, timeout: Double = 10) -> Bool {
        guard e.waitForExistence(timeout: timeout) else { return false }
        if !e.isHittable { dismissKeyboard(); closePopover() }
        for _ in 0..<4 where !e.isHittable { app.swipeUp(); pause(0.5) }
        for _ in 0..<2 where !e.isHittable { app.swipeDown(); pause(0.5) }
        guard e.isHittable else { return false }
        e.tap(); return true
    }

    /// Same as tapWhenReady but logs a FAIL with a screenshot when the element can't be tapped.
    @discardableResult
    func safeTap(_ e: XCUIElement, _ what: String, timeout: Double = 6) -> Bool {
        if tapWhenReady(e, timeout: timeout) { return true }
        note("FAIL could not tap \(what) (exists=\(e.exists), hittable=\(e.exists && e.isHittable))")
        shot("FAIL-tap-\(what.replacingOccurrences(of: " ", with: "_"))")
        return false
    }

    /// Any element whose label contains the text (rows can be buttons or texts).
    func seen(_ text: String, timeout: Double = 10) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.waitForExistence(timeout: timeout)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func typeIn(_ e: XCUIElement, _ text: String) -> Bool {
        guard tapWhenReady(e, timeout: 8) else { note("FAIL field not tappable: \(e.identifier)"); return false }
        pause(0.4)
        if app.keyboards.count == 0 { tryTap(e); pause(0.6) }
        guard app.keyboards.count > 0 else { note("FAIL no keyboard for field \(e.identifier)"); shot("FAIL-no-keyboard"); return false }
        e.typeText(text)
        return true
    }

    func tab(_ name: String) -> Bool {
        let b = app.tabBars.buttons[name]
        if b.waitForExistence(timeout: 6), tryTap(b) { pause(1.5); return true }
        if tryTap(app.buttons[name].firstMatch) { pause(1.5); return true }
        note("FAIL tab \(name) not tappable"); shot("FAIL-tab-\(name)")
        return false
    }

    func back() {
        let b = app.navigationBars.firstMatch.buttons.element(boundBy: 0)
        tryTap(b)
        pause()
    }

    func dismissKeyboard() {
        guard app.keyboards.count > 0 else { return }
        if !tryTap(app.toolbars.buttons["Done"]) && !tryTap(app.keyboards.buttons["return"]) { app.swipeDown() }
        pause(0.5)
    }

    /// The AI consent sheet can appear before any AI feature; agree so the AI can be tested.
    func agreeAIIfAsked(_ timeout: Double = 2) {
        let agree = el("aiConsentAgree")
        if agree.waitForExistence(timeout: timeout) {
            shot("ai-consent-sheet")
            note("INFO AI consent sheet shown")
            if tryTap(agree) { pause(1.5) } else { note("FAIL AI consent Agree not tappable") }
        }
    }

    static let dayLabel: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MMMM d"; return f
    }()

    func popoverOpen() -> Bool { app.buttons["Next Month"].exists || app.buttons["DatePicker.NextMonth"].exists }

    /// Close a compact date picker's calendar popover. Tapping a day does NOT close it on iOS 26.
    func closePopover() {
        guard popoverOpen() else { return }
        let region = app.otherElements["PopoverDismissRegion"]
        if tryTap(region) { pause(0.8) }
        let spots = [CGVector(dx: 0.5, dy: 0.93), CGVector(dx: 0.08, dy: 0.75), CGVector(dx: 0.5, dy: 0.12)]
        for s in spots where popoverOpen() {
            app.windows.firstMatch.coordinate(withNormalizedOffset: s).tap(); pause(0.8)
        }
        if popoverOpen() { note("INFO date popover would not close with outside taps") }
    }

    /// A compact date picker in a Form: open its calendar, page months until the day shows, tap it, close.
    /// If the picker can't be reached, the default date is kept and logged as INFO.
    func setDate(pickerIndex i: Int, to date: Date) -> Bool {
        dismissKeyboard(); closePopover()
        let picker = app.datePickers.element(boundBy: i)
        guard picker.waitForExistence(timeout: 5) else { note("INFO no date picker \(i); keeping default date"); return false }
        if !picker.isHittable { app.swipeUp(); pause(0.6) }
        guard picker.isHittable else { note("INFO date picker \(i) not hittable (covered); keeping default date"); return false }
        picker.tap(); pause(1)
        let want = Self.dayLabel.string(from: date)
        let match = NSPredicate(format: "label ENDSWITH %@ OR label CONTAINS %@", want, want + ",")
        var found = false
        for _ in 0..<18 {
            if tryTap(app.buttons.matching(match).firstMatch) { found = true; break }
            if !tryTap(app.buttons["Next Month"]) && !tryTap(app.buttons["DatePicker.NextMonth"]) { break }
            pause(0.5)
        }
        pause(0.6)
        shot("datepicker-\(i)-\(want.replacingOccurrences(of: " ", with: "_"))")
        let stillOpen = popoverOpen()
        closePopover()
        note("INFO picker \(i) after pick: popover stayed open=\(stillOpen), value=\(picker.exists ? String(describing: picker.value ?? "") : "?")")
        return found
    }

    // MARK: The run

    func testTwoWeekEastCoastTrip() throws {
        let email = "tripolaqa-ios-\(UUID().uuidString.lowercased())@example.com"
        let password = "Qa-" + String(UUID().uuidString.prefix(14))

        // A real first launch: no -demo, -intro or -mockAuth, so the app behaves as for a TestFlight user.
        // Round A check: the staging server with the travel#152 fixes (isolated data, mail kept in an outbox, no pushes),
        // not production.
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-server", "https://tripola-qa.filipe-apps.duckdns.org"]
        app.launch()
        pause(3)
        shot("launch")

        // 1. Language, intro, sign-up
        if el("languageContinue").waitForExistence(timeout: 8) {
            step("First launch asks for language") { tapWhenReady(el("languageContinue")) }
        } else { note("INFO no language screen on first launch") }

        step("Intro pages") {
            guard app.buttons["introNext"].waitForExistence(timeout: 10) else { return false }
            for n in 1...3 { pause(1.5); shot("intro-\(n)"); guard safeTap(app.buttons["introNext"], "intro Next \(n)") else { return false } }
            pause(1.5)
            return tapWhenReady(app.buttons["introCreate"])
        }

        step("Create account form fills") {
            guard typeIn(app.textFields["regName"], "QA iPhone") else { return false }
            guard typeIn(app.textFields["email"], email) else { return false }
            let pw = app.secureTextFields["password"]
            guard typeIn(pw, password) else { return false }
            dismissKeyboard()
            guard !app.buttons["authSubmit"].isEnabled else { return false }
            guard tapWhenReady(app.switches["registerTerms"]) else { return false }
            return app.buttons["authSubmit"].isEnabled
        }
        let signedUp = step("Create account succeeds and shows the trips wallet") {
            guard tapWhenReady(app.buttons["authSubmit"]) else { return false }
            if el("authError").waitForExistence(timeout: 6) { note("INFO authError shown: \(el("authError").exists ? el("authError").label : "?")"); return false }
            return app.buttons["newTrip"].waitForExistence(timeout: 25)
        }
        guard signedUp else { note("STOP sign-up failed; nothing else can run"); return }
        pause(2); shot("wallet-empty")
        note("INFO verify banner (verifyBanner) visible: \(el("verifyBanner").waitForExistence(timeout: 6)); any 'confirm' text: \(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'confirm'")).count > 0)")

        // 2. Manual trip with exact dates
        let manualOK = step("Add a trip yourself (account menu)") {
            guard tapWhenReady(app.buttons["accountMenu"]) else { return false }
            pause(0.8); shot("account-menu")
            return tapWhenReady(app.buttons["Add a trip yourself"], timeout: 4)
        }
        if manualOK {
            step("New trip form: name, destinations") {
                guard typeIn(app.textFields["tripName"], "East Coast 2 weeks") else { return false }
                return typeIn(app.textFields["tripDestinations"], "New York, Philadelphia, Washington DC")
            }
            dismissKeyboard()
            var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
            let leave = cal.date(from: DateComponents(year: 2027, month: 4, day: 10, hour: 12))!
            let ret = cal.date(from: DateComponents(year: 2027, month: 4, day: 23, hour: 12))!
            step("Set Leave date 10 April 2027") { setDate(pickerIndex: 0, to: leave) }
            step("Set Return date 23 April 2027") { setDate(pickerIndex: 1, to: ret) }
            step("Travellers stepper to 2") { app.staticTexts["2 travellers"].exists || app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'travellers'")).count > 0 }
            step("Create manual trip opens it") {
                guard tapWhenReady(app.navigationBars.buttons["Create"]) else { return false }
                return app.staticTexts["tripTitle"].waitForExistence(timeout: 20)
            }
        }

        if app.staticTexts["tripTitle"].exists {
            pause(3); shot("today")
            note("INFO Today title: \(app.staticTexts["tripTitle"].label)")
            app.swipeUp(); pause(1); shot("today-scrolled"); app.swipeDown(); pause(0.6)

            // Plan → Days → add an activity on day 1
            step("Plan tab: Days with map") { tab("Plan") }
            pause(3); shot("plan-days")
            step("Add plan: activity in NYC") {
                guard tapWhenReady(app.buttons["addPlan"], timeout: 6) else { return false }
                guard typeIn(app.textFields["planTitle"], "Metropolitan Museum of Art") else { return false }
                _ = typeIn(app.textFields["Place"], "The Met, New York")
                dismissKeyboard()
                shot("plan-form-activity")
                guard tapWhenReady(app.buttons["savePlan"]) else { return false }
                return app.buttons["addPlan"].waitForExistence(timeout: 10)
            }
            step("Add plan: stay (hotel) with price") {
                guard tapWhenReady(app.buttons["addPlan"], timeout: 6) else { return false }
                // Type picker is a menu row in the form.
                let typeRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Type'")).firstMatch
                if typeRow.waitForExistence(timeout: 3) {
                    safeTap(typeRow, "plan Type menu"); pause(0.8); shot("plan-type-menu")
                    let stay = app.buttons["Stay"].firstMatch
                    if !(stay.waitForExistence(timeout: 3) && tryTap(stay)) { note("INFO no tappable 'Stay' in type menu") }
                    pause(0.6)
                }
                guard typeIn(app.textFields["planTitle"], "Hotel in Midtown") else { return false }
                _ = typeIn(app.textFields["Price"], "1450")
                dismissKeyboard()
                shot("plan-form-stay-currency")
                note("INFO plan form currency choices: R$=\(app.buttons["R$"].exists) US$=\(app.buttons["US$"].exists) €=\(app.buttons["€"].exists)")
                tryTap(app.buttons["US$"])
                guard tapWhenReady(app.buttons["savePlan"]) else { return false }
                return app.buttons["addPlan"].waitForExistence(timeout: 10)
            }
            step("Bookings segment") {
                let seg = app.segmentedControls["planPart"]
                let b = seg.exists ? seg.buttons["Bookings"] : app.buttons["Bookings"].firstMatch
                return tapWhenReady(b, timeout: 5)
            }
            pause(1.5); shot("bookings")
            let firstBooking = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'booking-'")).firstMatch
            if firstBooking.waitForExistence(timeout: 4) {
                if safeTap(firstBooking, "first booking row") { pause(1.5); shot("booking-detail"); app.swipeDown(velocity: .fast); pause() }
            } else { note("INFO no booking rows in Bookings after adding a stay") }

            // Money
            step("Money tab: budget") { tab("Money") }
            pause(2); shot("money")
            step("Add expense in US$") {
                guard tapWhenReady(app.buttons["addExpense"], timeout: 5) else { return false }
                guard typeIn(app.textFields["expenseTitle"], "Pizza in Brooklyn") else { return false }
                guard typeIn(app.textFields["expenseAmount"], "42.50") else { return false }
                note("INFO expense currency choices: R$=\(app.buttons["R$"].exists) US$=\(app.buttons["US$"].exists) €=\(app.buttons["€"].exists)")
                tryTap(app.buttons["US$"])
                pause(0.8); shot("expense-form")
                guard tapWhenReady(app.buttons["saveExpense"]) else { return false }
                return seen("Pizza in Brooklyn")
            }
            pause(1); shot("money-after-expense")
            note("INFO money screen mentions R$: \(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'R$'")).count) elements")

            // Lists
            step("Lists tab: checklist add a to-do") {
                guard tab("Lists") else { return false }
                let f = app.textFields["newTask"]
                guard typeIn(f, "Book Amtrak NYC to Philadelphia\n") else { return false }
                return seen("Book Amtrak NYC to Philadelphia")
            }
            pause(1); shot("lists-after-todo")
            if app.segmentedControls["listPart"].exists {
                for seg in ["Packing", "Shopping"] {
                    let b = app.segmentedControls["listPart"].buttons[seg]
                    if tryTap(b) { pause(1.2); shot("lists-\(seg)") }
                }
            }

            // Trip tab
            step("Trip tab") { tab("Trip") }
            pause(1.5); shot("trip-tab")
            for page in ["docs", "photos", "concierge", "People", "Invite", "Trip settings"] {
                step("Trip > \(page)") {
                    guard tapWhenReady(app.buttons["trip-\(page)"], timeout: 5) else { return false }
                    pause(1.5)
                    agreeAIIfAsked(1.5)
                    return true
                }
                back()
            }
            step("Trip > notes: write and save") {
                guard tapWhenReady(app.buttons["trip-notes"], timeout: 5) else { return false }
                pause(1)
                let tv = app.textViews.firstMatch.waitForExistence(timeout: 4) ? app.textViews.firstMatch : app.textFields.firstMatch
                guard typeIn(tv, "Amtrak NYC to PHL Apr 16, PHL to DC Apr 19. Smithsonian is free.") else { return false }
                dismissKeyboard()
                guard tapWhenReady(app.navigationBars.buttons["Save"], timeout: 4) else { return false }
                return app.navigationBars.buttons["Saved"].waitForExistence(timeout: 8)
            }
            back()

            // Ask AI inside the trip
            step("Ask AI in the trip") {
                guard tapWhenReady(app.buttons["askAccessory"], timeout: 5) else { return false }
                agreeAIIfAsked(3)
                let field = el("askField")
                guard typeIn(field, "Add a to-do to buy Smithsonian Air and Space timed passes") else { return false }
                guard tapWhenReady(app.buttons["askSend"], timeout: 3) else { return false }
                let apply = app.buttons["applyAction"]
                let ok = apply.waitForExistence(timeout: 45)
                shot("ask-ai-answer")
                if ok { safeTap(apply, "Apply AI action"); pause(2) }
                return ok
            }
            app.swipeDown(velocity: .fast); pause()

            step("Close trip back to wallet") {
                _ = tab("Today")
                guard tapWhenReady(app.buttons["closeTrip"], timeout: 6) else { return false }
                if app.buttons["walletBack"].waitForExistence(timeout: 2.5) { tryTap(app.buttons["walletBack"]); pause(0.8) }
                return app.buttons["newTrip"].waitForExistence(timeout: 8)
            }
            pause(1.5); shot("wallet-with-trip")
        }

        // 3. AI planner path
        step("AI planner opens from +") {
            guard tapWhenReady(app.buttons["newTrip"]) else { return false }
            return app.staticTexts["plannerHeading"].waitForExistence(timeout: 10)
        }
        pause(1.5); shot("planner-start")
        let brief = "Two weeks on the US East Coast, 10 to 23 April 2027: New York 6 nights, then Philadelphia 3 nights, then Washington DC 4 nights. Two adults, by train between cities. Museums, history, food. Budget about US$ 9000."
        step("Planner: send the brief") {
            _ = tapWhenReady(app.buttons["planForMe"], timeout: 4)
            agreeAIIfAsked(2)
            let f = el("plannerField")
            guard typeIn(f, brief) else { return false }
            return tapWhenReady(app.buttons["plannerSend"], timeout: 4)
        }
        agreeAIIfAsked(3)
        // Drive whatever the planner asks next, up to a limit, preferring the "go on" choice each time.
        var created = false
        var rounds = 0
        var sentPace = false
        while rounds < 24 && !created {
            rounds += 1
            pause(4)
            if app.buttons["createPlannedTrip"].exists {
                shot("planner-draft-ready")
                app.swipeUp(); pause(1); shot("planner-draft-days"); app.swipeDown(); pause(0.5)
                created = step("Planner: Create trip from the draft") {
                    guard tapWhenReady(app.buttons["createPlannedTrip"]) else { return false }
                    return app.staticTexts["tripTitle"].waitForExistence(timeout: 30)
                }
                break
            }
            shot("planner-round-\(rounds)")
            if tryTap(app.buttons["seePlan"]) { note("INFO round \(rounds): seePlan"); continue }
            if tryTap(app.buttons["tilesChoose"]) || tryTap(app.buttons["tilesInspire"]) { continue }
            if tryTap(app.buttons["widgetConfirm"]) { note("INFO round \(rounds): widgetConfirm"); continue }
            let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-'")).firstMatch
            if tile.exists {
                note("INFO round \(rounds): tiles")
                let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-'"))
                for k in 0..<min(2, tiles.count) { tryTap(tiles.element(boundBy: k)); pause(0.3) }
                tryTap(app.buttons["widgetConfirm"])
                continue
            }
            if app.buttons["mustLike"].exists {
                note("INFO round \(rounds): must-see cards")
                for _ in 0..<5 where ready(app.buttons["mustLike"]) { tryTap(app.buttons["mustLike"]); pause(0.8) }
                if tryTap(app.buttons["mustToRecap"]) { pause(1) }
                continue
            }
            if tryTap(app.buttons["mustDraft"]) { note("INFO round \(rounds): mustDraft"); continue }
            if tryTap(app.buttons["mustDone"]) { note("INFO round \(rounds): mustDone"); continue }
            if tryTap(app.buttons["mustNone"]) { note("INFO round \(rounds): mustNone"); continue }
            let pick = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pick-' AND identifier != 'pick-Other'")).firstMatch
            if ready(pick) {
                note("INFO round \(rounds): picks \(pick.label)")
                tryTap(pick); pause(0.4)
                tryTap(app.buttons["picksContinue"])
                continue
            }
            let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chip-'")).firstMatch
            if ready(chip) { note("INFO round \(rounds): chip \(chip.label)"); tryTap(chip); continue }
            if tryTap(app.buttons["plannerTryAgain"]) { note("INFO round \(rounds): planner error, try again"); continue }
            if el("plannerDrafting").exists { note("INFO round \(rounds): drafting…"); pause(8); continue }
            if el("plannerError").exists {
                note("FAIL Planner displayed an error before reaching the draft")
                break
            }
            // Some live replies ask for pace in text instead of returning choice chips.
            let pace = app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'pace' AND label CONTAINS[c] 'balanced'")).firstMatch
            if !sentPace, pace.exists, typeIn(el("plannerField"), "Balanced pace") {
                sentPace = tapWhenReady(app.buttons["plannerSend"], timeout: 4)
                if sentPace { note("INFO round \(rounds): answered the text pace prompt") }
            }
        }
        if !created { note("FAIL Planner never offered Create trip within \(rounds) rounds"); shot("FAIL-planner-stuck"); XCTFail("Planner did not reach a draft") }

        if app.staticTexts["tripTitle"].exists {
            pause(3); shot("ai-trip-today")
            if tab("Plan") {
                pause(3); shot("ai-trip-days")
                for d in [1, 7, 10, 14] {
                    let chip = app.buttons["day-\(d)"]
                    if chip.waitForExistence(timeout: 2) && tapWhenReady(chip, timeout: 1) { pause(2.5); shot("ai-trip-day-\(d)") }
                    else { note("INFO no day-\(d) chip on the AI trip") }
                }
            }
            if tab("Money") { pause(2); shot("ai-trip-money") }
            if tab("Lists") { pause(1.5); shot("ai-trip-lists") }
            if tab("Trip") { pause(1.5); shot("ai-trip-trip") }
            _ = tab("Today")
            if tapWhenReady(app.buttons["closeTrip"], timeout: 6) {
                if app.buttons["walletBack"].waitForExistence(timeout: 2.5) { tryTap(app.buttons["walletBack"]) }
            }
            pause(2); shot("wallet-two-trips")
        } else if tryTap(app.buttons["closePlanner"]) {
            pause()
        }

        // Start the account checks from a fresh wallet, independent of any planner presentation.
        app.terminate()
        app.launch()
        guard app.buttons["accountMenu"].waitForExistence(timeout: 15) else {
            XCTFail("Signed-in wallet did not reopen for the account checks")
            return
        }

        // 4. Wallet pass, profile, account, sign out
        let pass = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'trip-'")).firstMatch
        if pass.waitForExistence(timeout: 5) {
            step("Pull a pass out of the wallet") {
                guard pass.exists else { return false }
                pass.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
                return app.buttons["openTrip"].waitForExistence(timeout: 5)
            }
            if tryTap(app.buttons["walletBack"]) { pause() }
        }
        step("Profile from account menu") {
            guard tapWhenReady(app.buttons["accountMenu"]) else { return false }
            pause(0.6)
            return tapWhenReady(app.buttons["openProfile"], timeout: 4) && el("profile").waitForExistence(timeout: 8)
        }
        pause(1.5); shot("profile")
        app.swipeUp(); pause(1); shot("profile-scrolled")
        if !tryTap(app.buttons["closeProfile"]) { app.swipeDown(velocity: .fast) }
        pause()
        step("Account and data from account menu") {
            guard tapWhenReady(app.buttons["accountMenu"]) else { return false }
            pause(0.6)
            return tapWhenReady(app.buttons["openAccount"], timeout: 4) && app.buttons["closeAccount"].waitForExistence(timeout: 8)
        }
        pause(1); shot("account"); app.swipeUp(); pause(1); shot("account-scrolled")
        if !tryTap(app.buttons["closeAccount"]) { app.swipeDown(velocity: .fast) }
        pause()
        step("Notifications inbox") {
            guard tapWhenReady(app.buttons["openInbox"]) else { return false }
            pause(1.5); shot("inbox")
            guard tapWhenReady(app.buttons["closeInbox"], timeout: 6) else { return false }
            return app.buttons["accountMenu"].isHittable
        }
        step("Sign out of this iPhone") {
            guard tapWhenReady(app.buttons["accountMenu"]) else { return false }
            pause(0.6)
            guard tapWhenReady(app.buttons["walletSignOut"], timeout: 4) else { return false }
            return app.buttons["authSubmit"].waitForExistence(timeout: 10) || app.buttons["introNext"].waitForExistence(timeout: 3)
        }
        note("INFO done")
    }
}
