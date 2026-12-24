import XCTest

/// Walks through the demo trip (made-up data, no network) and saves a screenshot of each screen.
/// CI records the simulator screen while this runs.
final class WalkthroughTests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    func launch(_ args: [String]) {
        app.launchArguments = args
        app.launch()
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// Back out of a page pushed inside a tab.
    func back() {
        let b = app.navigationBars.buttons.matching(NSPredicate(format: "label IN {'Trip', 'Back'}")).firstMatch
        if b.exists && b.isHittable { b.tap() } else { app.navigationBars.buttons.allElementsBoundByIndex.first { $0.isHittable }?.tap() }
        pause()
    }

    /// Close the trip; if it opens on its pass, go back to the wallet's list of trips.
    func closeToWallet() -> Bool {
        guard tapWhenReady(app.buttons["closeTrip"], timeout: 5) else { return false }
        if app.buttons["walletBack"].waitForExistence(timeout: 2.5) { app.buttons["walletBack"].tap(); pause(0.8) }
        return true
    }

    func pause(_ s: Double = 1.2) { Thread.sleep(forTimeInterval: s) }

    func tab(_ name: String) {
        if name != "Trip" { app.leaveTripHome() }
        let b = name == "Trip" ? app.tripButton : app.tripTabs[name]
        if b.waitForExistence(timeout: 5) { b.tap() } else { app.buttons[name].firstMatch.tap() }
        pause()
    }

    /// Scroll from below the map so the swipe moves the page, not the map.
    func scrollPage() {
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)))
    }

    /// Taps a sheet's close button until the sheet is really gone: a tap during the opening animation can be lost.
    func dismiss(_ button: XCUIElement) -> Bool {
        for _ in 0..<3 {
            guard button.waitForExistence(timeout: 3) else { return true }
            if button.isHittable { button.tap() }
            if button.waitForNonExistence(timeout: 3) { pause(0.6); return true }
        }
        return !button.exists
    }

    func tapWhenReady(_ e: XCUIElement, timeout: Double = 10) -> Bool {
        guard e.waitForExistence(timeout: timeout) else { return false }
        e.tap(); return true
    }

    /// Passes overlap in the wallet: tap near the top of one, on the strip that shows.
    func tapPass(_ id: String, timeout: Double = 10) -> Bool {
        let e = app.buttons[id]
        guard e.waitForExistence(timeout: timeout) else { return false }
        e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap(); return true
    }

    /// Trips wallet → pull a pass out → Open trip.
    func openTrip(_ id: Int) -> Bool {
        guard tapPass("trip-\(id)") else { return false }
        return tapWhenReady(app.buttons["openTrip"], timeout: 5)
    }

    /// Trips list → account menu → Account and data.
    func openAccount() -> Bool {
        guard tapWhenReady(app.buttons["accountMenu"]) else { return false }
        pause(0.8)
        return tapWhenReady(app.buttons.matching(NSPredicate(format: "identifier == 'openAccount' OR label == 'Settings and data'")).firstMatch, timeout: 3)
    }

    /// The share sheet's own Close button, or a tap on the dimmed area above it.
    func dismissShareSheet() {
        let close = app.buttons.matching(NSPredicate(format: "label IN {'Close', 'Cancel'}")).firstMatch
        if close.waitForExistence(timeout: 2) && close.isHittable { close.tap() }
        else { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap() }
        pause()
    }

    /// First launch: the four intro pages, Create account and Sign in, then the AI planner in the demo.
    func testIntroSignUpAndPlanner() throws {
        launch(["-intro"])
        XCTAssertTrue(app.buttons["introNext"].waitForExistence(timeout: 15), "Intro shows on first launch")
        // Slow enough that the screen recording shows each page and the mascot's flight between them.
        pause(4); shot("a01-intro-1")
        for n in 2...4 {
            app.buttons["introNext"].tap(); pause(2.8); shot("a0\(n)-intro-\(n)")
        }
        pause(1.5)
        XCTAssertTrue(tapWhenReady(app.buttons["introCreate"]), "Last page offers Create account")
        pause()
        let name = app.textFields["regName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "Create account form")
        name.tap(); name.typeText("Alex\n")
        pause(0.6)
        app.typeText("alex@example.com")
        pause(0.8); shot("a05a-register-email")
        app.typeText("\n")
        pause(0.6)
        // No Return here: on the last field it would create the account on the real server.
        app.typeText("a-long-password")
        pause(1); shot("a05-register")
        XCTAssertTrue(tapWhenReady(app.buttons["togglePassword"], timeout: 3), "Show password")
        pause(1); shot("a05b-register-peek")
        app.swipeDown(); pause(0.6)
        XCTAssertTrue(tapWhenReady(app.buttons["toSignIn"], timeout: 3), "Sign in from Create account")
        pause(); shot("a06-sign-in")
        XCTAssertTrue(tapWhenReady(app.buttons["forgotPassword"], timeout: 3), "Forgot password on Sign in")
        XCTAssertTrue(app.textFields["forgotEmail"].waitForExistence(timeout: 5), "Forgot password asks for the email")
        XCTAssertTrue(app.buttons["sendForgot"].exists, "Forgot password can send the link")
        pause(); shot("a06b-forgot-password")
        // Sending would reach the real server, so the walkthrough only looks.
        XCTAssertTrue(tapWhenReady(app.buttons["cancelForgot"], timeout: 3))
        pause()
        XCTAssertTrue(tapWhenReady(app.buttons["useCode"], timeout: 3), "Connect with a code")
        pause(); shot("a07-pair-code")
        // The demo is not offered to signed-out people: the rest runs on the demo data for tests only.
        XCTAssertFalse(app.buttons["tryDemo"].exists, "No demo on the sign-in screen")
        app.terminate()
        launch(["-demo"])

        XCTAssertTrue(tapWhenReady(app.buttons["newTrip"], timeout: 15), "The wallet's New button plans a trip")
        XCTAssertTrue(tapWhenReady(app.buttons["chooseAI"]), "Plan with AI")
        XCTAssertTrue(app.staticTexts["plannerHeading"].waitForExistence(timeout: 5), "Planner opens")
        pause(1.5); shot("a08-planner-start")
        XCTAssertTrue(tapWhenReady(app.buttons["New York with a toddler"]))
        for chip in ["In May, 4 days", "Two adults and a toddler", "R$ 10.000"] {
            XCTAssertTrue(tapWhenReady(app.buttons["chip-\(chip)"]), "Planner asks next question (\(chip))")
            pause(0.4)
        }
        XCTAssertTrue(app.buttons["chip-Relaxed"].waitForExistence(timeout: 10))
        pause(); shot("a09-planner-questions")
        app.buttons["chip-Relaxed"].tap()
        // "What would you like?" is tick boxes: pick one, then Continue.
        XCTAssertTrue(tapWhenReady(app.buttons["pick-Parks and playgrounds"]), "Interests are tick boxes")
        XCTAssertTrue(tapWhenReady(app.buttons["picksContinue"], timeout: 3))
        XCTAssertTrue(app.staticTexts["planTitle"].waitForExistence(timeout: 15), "Draft appears on the Plan tab")
        pause(3); shot("a10-planner-draft")
        scrollPage(); pause(1.2); shot("a11-planner-days")

        XCTAssertTrue(tapWhenReady(app.buttons["dayChip-Day 2"], timeout: 3), "Day filter")
        pause(1.5)
        var menu = app.descendants(matching: .any).matching(identifier: "placeMenu-2-1").firstMatch
        if !menu.waitForExistence(timeout: 2) {
            // Some iOS versions name a Menu after its label's symbol instead of its identifier.
            menu = app.descendants(matching: .any).matching(identifier: "planDay-2").firstMatch
                .descendants(matching: .any).matching(identifier: "ellipsis").firstMatch
        }
        var tries = 0
        while !(menu.exists && menu.isHittable) && tries < 5 { scrollPage(); pause(0.6); tries += 1 }
        XCTAssertTrue(menu.exists, "Place menu on day 2")
        // The label image inside a Menu reports no hit point, so tap where it sits on screen.
        if menu.waitForExistence(timeout: 5) {
            menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            pause(0.8); shot("a12-place-menu")
            if tapWhenReady(app.buttons["Swap for something else"], timeout: 3) {
                pause(2.5); shot("a13-planner-swapped")
                _ = tapWhenReady(app.segmentedControls.buttons["Plan"], timeout: 3)
                pause()
            }
        }
        XCTAssertTrue(tapWhenReady(app.buttons["createPlannedTrip"]), "Create trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "The new trip opens")
        pause(2.5); shot("a14-planned-trip")
    }

    func testWalkthrough() throws {
        launch(["-demo"])
        let trip = app.buttons["trip-1"]
        XCTAssertTrue(trip.waitForExistence(timeout: 15), "Trips list shows the demo trip")
        pause(1.5)
        shot("01-trips")

        XCTAssertTrue(openAccount(), "Account and data from the account menu")
        let export = app.buttons["exportAccount"]
        XCTAssertTrue(export.waitForExistence(timeout: 5), "Export my data")
        pause(); shot("01a-account")
        export.tap()
        let share = app.buttons["exportAccount-share"]
        XCTAssertTrue(share.waitForExistence(timeout: 10), "The export is ready to share")
        if share.exists {
            share.tap(); pause(2); shot("01b-export-share")
            dismissShareSheet()
        }
        XCTAssertTrue(tapWhenReady(app.buttons["deleteAccount"]), "Delete account")
        let explainer = app.descendants(matching: .any)["deleteExplainer"]
        XCTAssertTrue(explainer.waitForExistence(timeout: 5), "Delete account explains what goes")
        XCTAssertTrue(explainer.label.contains("handed to another member"), "Shared trips are handed on")
        XCTAssertTrue(app.secureTextFields["deletePassword"].exists, "Delete account asks for the password")
        XCTAssertFalse(app.buttons["confirmDelete"].isEnabled, "Nothing is deleted without the password")
        pause(); shot("01c-delete-account")
        XCTAssertTrue(dismiss(app.buttons["cancelDelete"]), "Delete account closes")
        // Flight alerts: the same choices as the website, and this iPhone's permission.
        XCTAssertTrue(tapWhenReady(app.buttons["openNotifications"], timeout: 5), "Account → Notifications")
        XCTAssertTrue(app.switches["notifyCheckin"].waitForExistence(timeout: 5), "Flight alert choices")
        pause(); shot("01d-notifications")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(dismiss(app.buttons["closeAccount"]), "Account closes")

        // The wallet: the next trip in front, the pocket counting down to it.
        XCTAssertTrue(app.descendants(matching: .any)["walletPocket"].exists, "The pocket shows the next trip")
        pause(); shot("w01-wallet")
        XCTAssertTrue(tapPass("trip-1"), "Pull out the Miami pass")
        XCTAssertTrue(app.buttons["openTrip"].waitForExistence(timeout: 5), "The boarding pass has Open trip")
        XCTAssertTrue(app.descendants(matching: .any)["passCode"].waitForExistence(timeout: 5), "The owner sees the invite code")
        pause(2); shot("w02-pass-out")
        XCTAssertTrue(tapPass("tab-8", timeout: 5), "Switch trips from a pocket tab")
        XCTAssertTrue(app.staticTexts["Rio long weekend"].waitForExistence(timeout: 5), "Rio's pass is out")
        pause(2); shot("w03-pass-switched")
        XCTAssertTrue(tapPass("tab-1", timeout: 5), "Back to Miami from a pocket tab")
        pause()
        XCTAssertTrue(tapWhenReady(app.buttons["openTrip"], timeout: 5))

        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "Trip opens on Today")
        pause(2.5)
        shot("02-today")
        app.swipeUp(); pause(); shot("03-today-tiles")
        app.swipeDown(); pause(0.6)

        tab("Plan")
        pause(3.5)
        shot("04-days-map")
        let day3 = app.buttons["day-3"]
        if day3.waitForExistence(timeout: 3) { day3.tap(); pause(3.5); shot("05-day-3") }

        XCTAssertTrue(tapWhenReady(app.segmentedControls["planPart"].buttons["Bookings"], timeout: 5), "Bookings in the Plan tab")
        pause()
        shot("06-bookings")
        let firstBooking = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'booking-'")).firstMatch
        if firstBooking.waitForExistence(timeout: 5) {
            firstBooking.tap(); pause(1.5); shot("07-booking-detail")
            app.swipeDown(velocity: .fast); pause()
        }

        tab("Trip")
        shot("08a-trip")
        XCTAssertTrue(tapWhenReady(app.buttons["trip-docs"], timeout: 5), "Docs on the Trip tab")
        pause()
        shot("08-docs")
        let pass = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pass-'")).firstMatch
        if pass.waitForExistence(timeout: 5) {
            pass.tap(); pause(1.8); shot("09-boarding-pass")
            XCTAssertTrue(app.otherElements["passCode"].exists || app.images.count > 0)
            app.buttons["closePass"].tap(); pause()
        }
        back()

        tab("Lists")
        shot("10-lists")
        do {
            pause(); shot("11-checklist")
            let task = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'task-'")).firstMatch
            if task.exists { task.tap(); pause(1.2); shot("12-checklist-done") }
        }
        tab("Money")
        do {
            pause(2); shot("13-budget")
            if tapWhenReady(app.buttons["addExpense"], timeout: 3) {
                let title = app.textFields["expenseTitle"]
                XCTAssertTrue(title.waitForExistence(timeout: 5), "New expense form")
                app.navigationBars["New expense"].swipeUp(); pause(0.6)
                let picker = app.segmentedControls["expensePayment"]
                let cash = picker.exists ? picker.buttons["Cash"] : app.buttons["Cash"].firstMatch
                XCTAssertTrue(cash.waitForExistence(timeout: 3), "Paid with: Card, Cash or Other")
                cash.tap(); pause(0.6)
                title.tap(); title.typeText("Taxi to the hotel")
                let amount = app.textFields["expenseAmount"]
                amount.tap(); amount.typeText("80")
                pause(0.6); shot("13a-expense-payment")
                XCTAssertTrue(tapWhenReady(app.buttons["saveExpense"], timeout: 3))
                XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS ' Cash '")).firstMatch.waitForExistence(timeout: 5), "The expense shows how it was paid")
                pause(); shot("13b-budget-paid-cash")
            }
        }

        app.leaveTripHome()
        if app.tripTabs.element(boundBy: 2).exists { app.tripTabs.element(boundBy: 2).tap(); pause() }
        let ask = app.buttons["aiAsk"]
        if ask.waitForExistence(timeout: 5) {
            ask.tap(); pause()
            let field = app.textFields["askField"].exists ? app.textFields["askField"] : app.textViews["askField"]
            if field.waitForExistence(timeout: 5) {
                field.tap()
                field.typeText("Add a to-do to book car seats")
                app.buttons["askSend"].tap()
                let apply = app.buttons["addPicks"]
                if apply.waitForExistence(timeout: 10) {
                    pause(); shot("14-ask-ai")
                    apply.tap(); pause(2); shot("15-ask-applied")
                }
            }
        }
    }

    /// Sharing in the demo: the owner's invite code screen, who's going (email invite, member menu), joining with a
    /// code (a wrong one shakes, a right one sends the plane round the sky, then shows the trip), Maria's trip seen as
    /// view only, and Rosa's invite waiting on the trips page.
    /// The owner changes the trip's photo: Commons photos of the place, a search, a pick, and back to automatic.
    func testTripPhoto() throws {
        launch(["-demo"])
        XCTAssertTrue(openTrip(1), "Pull out the pass, then Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15))
        let credit = app.descendants(matching: .any)["headerCredit"].firstMatch
        XCTAssertTrue(credit.waitForExistence(timeout: 5), "The automatic photo is credited under the title")
        XCTAssertTrue(credit.label.contains("Katie Rommel-Esham"), credit.label)
        pause(1.5); shot("h01-hero-with-credit")

        XCTAssertTrue(tapWhenReady(app.buttons["changeHeader"], timeout: 5), "Camera button on the trip photo")
        let options = app.buttons.matching(identifier: "headerOption")
        XCTAssertTrue(options.firstMatch.waitForExistence(timeout: 10), "Commons photos of the trip's place")
        XCTAssertEqual(options.count, 3)
        XCTAssertEqual(app.buttons["headerAuto"].value as? String, "Selected", "Automatic is ticked")
        let field = app.textFields["headerSearch"]
        XCTAssertEqual(field.value as? String, "Miami & Orlando", "The search starts from the trip's place")
        pause(1.5); shot("h02-picker")

        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20))
        field.typeText("tram\n")
        let tram = app.buttons.matching(NSPredicate(format: "identifier == 'headerOption' AND label CONTAINS 'tram'")).firstMatch
        XCTAssertTrue(tram.waitForExistence(timeout: 10), "Searching finds the Lisbon tram")
        pause(1.5); shot("h03-search-results")

        tram.tap()
        XCTAssertTrue(app.buttons["changeHeader"].waitForExistence(timeout: 10), "The sheet closes after a pick")
        let picked = NSPredicate(format: "label CONTAINS 'Yvesdebxl'")
        expectation(for: picked, evaluatedWith: app.descendants(matching: .any)["headerCredit"].firstMatch)
        waitForExpectations(timeout: 10)
        pause(1.5); shot("h04-picked")

        XCTAssertTrue(tapWhenReady(app.buttons["changeHeader"], timeout: 5))
        XCTAssertTrue(tapWhenReady(app.buttons["headerAuto"], timeout: 10), "Back to automatic")
        XCTAssertTrue(app.buttons["changeHeader"].waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "label CONTAINS 'Katie Rommel-Esham'"), evaluatedWith: app.descendants(matching: .any)["headerCredit"].firstMatch)
        waitForExpectations(timeout: 10)
        pause(1.5); shot("h05-automatic")
    }

    func testSharing() throws {
        launch(["-demo"])
        let inviteCard = app.buttons["invite-500"]
        XCTAssertTrue(inviteCard.waitForExistence(timeout: 15), "Rosa's email invite waits on the trips page")
        pause(1.5); shot("s01-trips-invite")

        // Owner: the share sheet opens on the invite code.
        XCTAssertTrue(openTrip(1), "Pull out the pass, then Open trip")
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15))
        pause(1.5)
        tab("Trip")
        XCTAssertTrue(tapWhenReady(app.buttons["trip-Invite"]), "Invite on the Trip tab")
        let code = app.descendants(matching: .any)["shareCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 5), "The invite code shows")
        XCTAssertEqual(code.label, "LX7K-4P9Q")
        pause(1.5); shot("s02-share-code")
        XCTAssertTrue(tapWhenReady(app.buttons["Can edit"].firstMatch, timeout: 3), "View only / Can edit switch")
        pause(); shot("s03-share-can-edit")

        // Who's going: invite by email, then a member's access menu.
        XCTAssertTrue(tapWhenReady(app.buttons["openPeople"], timeout: 3), "Who's going from the code screen")
        let email = app.textFields["inviteEmail"]
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        email.tap(); email.typeText("lucia@example.com")
        XCTAssertTrue(tapWhenReady(app.buttons["sendInvite"], timeout: 3))
        XCTAssertTrue(app.staticTexts["Lucia"].waitForExistence(timeout: 5), "Lucia shows as invited")
        pause(); shot("s04-people-invited")
        if tapWhenReady(app.buttons["member-2"], timeout: 3) {
            pause(0.8); shot("s05-member-menu")
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.12)).tap(); pause()
        }
        // Who's going and the code screen are pushed on the Trip tab; Today has the way back to the trips.
        tab("Today")
        XCTAssertTrue(closeToWallet())
        pause(1.5)

        // Join with a code. One that has ended turns the boxes red.
        XCTAssertTrue(tapWhenReady(app.buttons["joinTrip"]), "Join with code on the trips page")
        let field = app.textFields["joinCode"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); typeCode(field, "zz4n-8tp2")
        XCTAssertTrue(app.staticTexts["joinError"].waitForExistence(timeout: 5), "A code that doesn't work says so")
        pause(0.8); shot("s06-join-wrong-code")
        // A good code: the plane flies a lap, then the trip slides in.
        typeCode(field, "rx4m-7kqp")
        pause(0.6); shot("s07-join-plane-flying")
        XCTAssertTrue(app.staticTexts["Chapada dos Veadeiros"].waitForExistence(timeout: 6), "The code's trip shows before joining")
        pause(); shot("s08-join-preview")
        XCTAssertTrue(tapWhenReady(app.buttons["joinCancel"], timeout: 3))
        pause()

        // Viewer: Maria's trip, view only. Ticks are personal and new items are private.
        XCTAssertTrue(openTrip(8), "Maria's shared trip is in the wallet")
        XCTAssertTrue(app.descendants(matching: .any)["accessChip"].waitForExistence(timeout: 15), "View only chip on the trip")
        pause(1.5); shot("s09-viewer-today")
        tab("Lists")
        if tapWhenReady(app.segmentedControls["listPart"].buttons["Packing"], timeout: 5) {
            XCTAssertTrue(tapWhenReady(app.buttons["task-91"], timeout: 3), "A viewer can tick a shared item")
            let add = app.textFields["newTask"]
            if add.waitForExistence(timeout: 3) { add.tap(); add.typeText("Snorkel mask\n"); pause(1.2) }
            XCTAssertTrue(app.scrollDown(to: app.staticTexts["Snorkel mask"].firstMatch), "The viewer's own item is added")
            shot("s10-viewer-packing-private")
        }
        tab("Trip")
        if tapWhenReady(app.buttons["trip-People"], timeout: 5) {
            XCTAssertTrue(app.buttons["leaveTrip"].waitForExistence(timeout: 5), "A viewer can leave")
            pause(); shot("s11-viewer-people")
            back()
        }
        tab("Today")
        XCTAssertTrue(closeToWallet())
        pause(1.5)

        // Rosa's invite: the card opens it in full; accepting shows "You're in", then opens the trip.
        app.swipeDown(); pause(0.6)
        XCTAssertTrue(tapWhenReady(app.buttons["invite-500"]))
        XCTAssertTrue(app.buttons["acceptInvite-500"].waitForExistence(timeout: 5))
        pause(); shot("s12-invite-sheet")
        app.buttons["acceptInvite-500"].tap()
        let open = app.buttons["joinOpenTrip"]
        XCTAssertTrue(open.waitForExistence(timeout: 5), "You're in")
        pause(1.2); shot("s13-youre-in")
        open.tap()
        XCTAssertTrue(app.staticTexts["tripTitle"].waitForExistence(timeout: 15), "The accepted trip opens")
        pause(2); shot("s14-invite-accepted")
    }

    /// Demo only: deleting the made-up account signs out to the sign-in screen.
    func testDeleteDemoAccount() throws {
        launch(["-demo"])
        XCTAssertTrue(app.buttons["trip-1"].waitForExistence(timeout: 15), "Trips list shows the demo trip")
        XCTAssertTrue(openAccount(), "Account and data from the account menu")
        XCTAssertTrue(tapWhenReady(app.buttons["deleteAccount"]), "Delete account")
        let password = app.secureTextFields["deletePassword"]
        XCTAssertTrue(password.waitForExistence(timeout: 5), "Delete account asks for the password")
        password.tap(); password.typeText("demo-password")
        let confirm = app.buttons["confirmDelete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3) && confirm.isEnabled, "Delete is ready once the password is in")
        pause(); shot("d01-delete-confirm")
        confirm.tap()
        XCTAssertTrue(app.buttons["authSubmit"].waitForExistence(timeout: 15), "Signed out to the sign-in screen")
        XCTAssertFalse(app.buttons["trip-1"].exists)
        pause(1.5); shot("d02-signed-out")
    }

    /// Types an invite code, retyping if the simulator keyboard drops a letter (it sometimes loses the first one).
    private func typeCode(_ field: XCUIElement, _ code: String) {
        let want = code.uppercased()
        for _ in 0..<3 {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10))
            field.typeText(code)
            if (field.value as? String)?.uppercased() == want { return }
            pause(0.5)
        }
    }
}
