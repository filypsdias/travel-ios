import XCTest
@testable import TravelKit

/// Planner round 2 (travel #120): the new widgets, the money mask, the budget slider's steps and drafting as a job.
extension TravelKitTests {
    func testPlannerRound2WidgetsDecode() throws {
        let who = try Coders.decoder.decode(PlanUI.self, from: Data(#"""
        {"type":"who","props":{"adults":2,"kids":1,"babies":0,"ages":[3],"needs":["naps","nope"],"needs_title":"Anything to plan around?",
         "need_options":[{"id":"stroller","label":"Stroller"},{"id":"naps","label":"Nap time"},{"id":"","label":"Broken"}]}}
        """#.utf8))
        guard case .who(let w) = who else { return XCTFail("who widget") }
        XCTAssertEqual(w.needOptions.map(\.id), ["stroller", "naps"], "options without an id are dropped")
        XCTAssertEqual(w.needsTitle, "Anything to plan around?")
        XCTAssertTrue(w.needs.contains("naps"))

        let when = try Coders.decoder.decode(PlanUI.self, from: Data(#"""
        {"type":"when","props":{"months":[{"value":"2027-01","label":"Jan 2027"},{"value":"2027-02","label":"Feb 2027"}],"month":null,
         "selected":["2027-01","2027-02"],"multi":true,"nights":60,"min":1,"max":180,"mode":"month","suggested":"2027-02"}}
        """#.utf8))
        guard case .when(let m) = when else { return XCTFail("when widget") }
        XCTAssertTrue(m.multi); XCTAssertEqual(m.selected, ["2027-01", "2027-02"])
        XCTAssertEqual(m.max, 180); XCTAssertEqual(m.nights, 60, "up to 180 nights now")

        let compare = try Coders.decoder.decode(PlanReply.self, from: Data(#"""
        {"reply":"Here's how they compare","ask":"confirm","chips":["January 2027","February 2027","You choose"],
         "ui":{"type":"compare","props":{"rows":[{"value":"2027-01","label":"January 2027","weather":"27°C","crowds":"Busy","price":"Higher","suggested":false},
           {"value":"2027-02","label":"February 2027","weather":"26°C","crowds":"Quieter","price":"Lower","suggested":true},{"label":"no value"}],
           "nights":5,"estimates":true,"title":"How these months compare (estimates):"}}}
        """#.utf8))
        guard case .compare(let c)? = compare.ui else { return XCTFail("compare widget") }
        XCTAssertEqual(c.rows.map(\.value), ["2027-01", "2027-02"], "a row without a month is dropped, the rest stay")
        XCTAssertEqual(c.rows.first { $0.suggested }?.value, "2027-02")
        XCTAssertEqual(c.nights, 5); XCTAssertTrue(c.estimates); XCTAssertEqual(c.title, "How these months compare (estimates):")
        XCTAssertEqual(compare.ui?.topic, "when")

        let tiles = try Coders.decoder.decode(PlanUI.self, from: Data(#"""
        {"type":"tiles","props":{"topic":"vibe","options":[{"id":"beach","label":"Beach and sun"},{"id":"snow","label":"Snow"}],"selected":[],"multi":true,"choose":"You choose","inspire":"Inspire me"}}
        """#.utf8))
        guard case .tiles(let t) = tiles else { return XCTFail("tiles widget") }
        XCTAssertEqual(t.topic, "vibe"); XCTAssertEqual(t.options.count, 2); XCTAssertEqual(t.inspire, "Inspire me")
        XCTAssertEqual(tiles.topic, "vibe")

        // Empty compare or tiles, or a type this app doesn't know: no widget, never a crash.
        for odd in [#"{"type":"compare","props":{"rows":[]}}"#, #"{"type":"tiles","props":{"options":[]}}"#, #"{"type":"map","props":{"x":1}}"#] {
            let r = try Coders.decoder.decode(PlanReply.self, from: Data(#"{"reply":"Hi","chips":["A"],"ui":\#(odd)}"#.utf8))
            XCTAssertNil(r.ui, odd); XCTAssertEqual(r.chips, ["A"])
        }
        // Kept on the phone and decoded again: the same widgets.
        for ui in [who, when, tiles, compare.ui!] { XCTAssertEqual(try JSONDecoder().decode(PlanUI.self, from: JSONEncoder().encode(ui)), ui) }
    }

    func testPlannerBudgetCurrencies() throws {
        let ui = try Coders.decoder.decode(PlanUI.self, from: Data(#"""
        {"type":"budget","props":{"currency":"BRL","scope":"trip","amount":10000,"min":2000,"max":40000,"step":500,"travellers":3,"nights":5,
         "levels":{"budget":6000,"comfortable":10000,"premium":18000},"typical":{"low":7000,"high":14000},
         "currencies":["BRL","USD","EUR","XXX"],"rates":{"USD":1,"BRL":5.5,"EUR":0.92,"BAD":-1}}}
        """#.utf8))
        guard case .budget(let b) = ui else { return XCTFail("budget widget") }
        XCTAssertEqual(b.currencies, ["BRL", "USD", "EUR"], "only currencies the rates can convert to")
        XCTAssertNil(b.rates["BAD"])
        XCTAssertTrue(b.canConvert(to: "USD")); XCTAssertFalse(b.canConvert(to: "XXX"))
        let usd = b.converted(to: "USD")
        XCTAssertEqual(usd.currency, "USD")
        XCTAssertEqual(usd.amount, 1800, "10.000 / 5.5 = 1.818, rounded to a nice step")
        XCTAssertEqual(usd.min, 365); XCTAssertEqual(usd.max, 7250)
        XCTAssertEqual(usd.levels?.premium, 3250)
        XCTAssertEqual(usd.typical?.low, 1250)
        XCTAssertEqual(b.converted(to: "XXX"), b, "no rate: unchanged")
        XCTAssertEqual(b.converted(to: "BRL"), b)
        // An older server without currencies or rates still gives the widget.
        let old = try Coders.decoder.decode(PlanUI.self, from: Data(#"{"type":"budget","props":{"currency":"BRL","amount":10000,"min":2000,"max":40000,"step":500,"travellers":2,"nights":4}}"#.utf8))
        guard case .budget(let o) = old else { return XCTFail("old budget widget") }
        XCTAssertTrue(o.currencies.isEmpty); XCTAssertTrue(o.rates.isEmpty)
    }

    func testPlannerRound2Answers() {
        let who = PlanAnswer.who(adults: 2, kids: 1, babies: 0, ages: [3], needs: ["stroller", "naps"]).json
        XCTAssertEqual(who["needs"], .array([.string("stroller"), .string("naps")]))
        let months = PlanAnswer.months(["2027-03", "2027-01", "2027-02"], nights: 6).json
        XCTAssertEqual(months["months"], .array([.string("2027-01"), .string("2027-02"), .string("2027-03")]), "in calendar order")
        XCTAssertEqual(months["nights"]?.number, 6)
        XCTAssertNil(months["month"])
        XCTAssertEqual(PlanAnswer.months(["2027-03"], nights: 4).json["month"]?.string, "2027-03", "one month is a plain month")
        XCTAssertEqual(PlanAnswer.months((1...9).map { "2027-0\($0)" }, nights: 4).json["months"]?.array?.count, 6, "at most six")
        let tiles = PlanAnswer.tiles("interests", ids: ["food", "shows"])
        XCTAssertEqual(tiles.topic, "interests")
        XCTAssertEqual(tiles.json["ids"], .array([.string("food"), .string("shows")]))
        let budget = PlanAnswer.budget(amount: 1800, perPerson: true, currency: "USD").json
        XCTAssertEqual(budget["currency"]?.string, "USD"); XCTAssertEqual(budget["scope"]?.string, "person")
        XCTAssertNil(PlanAnswer.budget(amount: 1800, perPerson: false).json["currency"])
    }

    func testMoneyMask() {
        let pt = Locale(identifier: "pt_BR"), en = Locale(identifier: "en_US")
        XCTAssertEqual(MoneyMask.format("780000", locale: pt), "7.800,00")
        XCTAssertEqual(MoneyMask.format("780000", locale: en), "7,800.00")
        XCTAssertEqual(MoneyMask.format("", locale: pt), "0,00")
        XCTAssertEqual(MoneyMask.format("5", locale: en), "0.05", "digits fill from the right")
        // Typing over the formatted text: every digit counts, the separators don't.
        XCTAssertEqual(MoneyMask.digits("7.800,001"), "7800001")
        XCTAssertEqual(MoneyMask.digits("0,05"), "5", "leading zeros go")
        XCTAssertEqual(MoneyMask.digits("R$ 12a3"), "123")
        XCTAssertEqual(MoneyMask.digits(String(repeating: "9", count: 20)).count, MoneyMask.maxDigits)
        XCTAssertEqual(MoneyMask.value("780000"), 7800)
        XCTAssertEqual(MoneyMask.digits(for: 7800), "780000")
        XCTAssertEqual(MoneyMask.digits(for: 12.5), "1250")
    }

    func testBudgetSliderSteps() {
        XCTAssertEqual(BudgetScale.step(for: 7800), 50)
        XCTAssertEqual(BudgetScale.step(for: 24000), 500)
        XCTAssertEqual(BudgetScale.step(for: 150_000), 5000)
        XCTAssertEqual(BudgetScale.step(for: 0.5), 1)
        XCTAssertEqual(BudgetScale.nice(7_833), 7_850)
        XCTAssertEqual(BudgetScale.nice(24_260), 24_500)
        XCTAssertEqual(BudgetScale.value(at: 0, min: 2000, max: 40000), 2000)
        XCTAssertEqual(BudgetScale.value(at: 1, min: 2000, max: 40000), 40000)
        XCTAssertEqual(BudgetScale.value(at: -3, min: 2000, max: 40000), 2000, "clamped")
        // Not linear: the middle of the track is the geometric middle (about 8.944), rounded.
        XCTAssertEqual(BudgetScale.value(at: 0.5, min: 2000, max: 40000), 8950)
        // Every stop is a round number, and the stops only go up.
        var last = 0.0
        for i in 0...200 {
            let v = BudgetScale.value(at: Double(i) / 200, min: 2000, max: 40000)
            XCTAssertEqual(v.truncatingRemainder(dividingBy: BudgetScale.step(for: v)), 0, "\(v) is round")
            XCTAssertGreaterThanOrEqual(v, last); last = v
        }
        // position(of:) is the inverse.
        for v in [2000.0, 5000, 10_000, 40_000] {
            XCTAssertEqual(BudgetScale.position(of: v, min: 2000, max: 40000), log(v / 2000) / log(20), accuracy: 1e-9)
        }
        XCTAssertEqual(BudgetScale.value(at: BudgetScale.position(of: 10_000, min: 2000, max: 40000), min: 2000, max: 40000), 10_000)
    }

    func testPlannerJobs() async throws {
        let (api, _) = mocked()
        MockURL.reply(202, #"{"job":"j_1","status":"running","progress":{"done":0,"total":4}}"#)
        let start = try await api.plannerStart(messages: [ChatMessage(role: "user", content: "Orlando")], draft: nil, brief: nil, answer: nil, edit: nil)
        XCTAssertEqual(MockURL.lastBody?["async"], .bool(true))
        XCTAssertEqual(MockURL.last?.httpMethod, "POST")
        XCTAssertEqual(start.job, "j_1"); XCTAssertTrue(start.running); XCTAssertEqual(start.progress?.total, 4)

        MockURL.reply(200, #"{"job":"j_1","status":"done","progress":{"done":4,"total":4},"result":{"reply":"Here's a draft","ask":"none","brief":{"v":1,"topics":{"when":{"value":{"start_date":"2027-05-10"}}},"items":[]},"draft":{"destination":"Orlando","days":[]}}}"#)
        let done = try await api.plannerJob("j_1")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/planner/jobs/j_1")
        XCTAssertEqual(MockURL.last?.httpMethod, "GET")
        XCTAssertTrue(done.done); XCTAssertNil(done.failure)
        XCTAssertEqual(done.result?.reply, "Here's a draft")
        XCTAssertEqual(done.result?.brief?.raw["topics"]?["when"]?["value"]?["start_date"]?.string, "2027-05-10", "the brief keeps the server's keys")

        MockURL.reply(200, #"{"job":"j_1","status":"failed","error":"The AI limit was reached.","http":429,"code":"ai_limit"}"#)
        let failed = try await api.plannerJob("j_1")
        XCTAssertEqual(failed.failure, APIError(status: 429, message: "The AI limit was reached.", reason: "ai_limit"))

        MockURL.reply(404, #"{"error":"Not found"}"#)
        do { _ = try await api.plannerJob("gone"); XCTFail("a job the server forgot throws") }
        catch let e as APIError { XCTAssertEqual(e.status, 404) }

        // A done job without its reply, or JSON this app can't read, counts as failed.
        XCTAssertNotNil(PlanJob(job: "x", status: "done").failure)
        XCTAssertEqual(LiveService.job(Data("nope".utf8)).status, "failed")
    }

    func testDemoPlannerRound2() async throws {
        let today = Fmt.date("2026-12-19")!
        var d = PlanDraft(destination: "Orlando", travelers: 3)
        guard case .who(let w)? = DemoPlanner.edit("who", draft: d, today: today).ui else { return XCTFail("who") }
        XCTAssertFalse(w.needOptions.isEmpty)
        guard case .when(let when)? = DemoPlanner.edit("when", draft: d, today: today).ui else { return XCTFail("when") }
        XCTAssertTrue(when.multi); XCTAssertEqual(when.max, 180)
        guard case .tiles(let tiles)? = DemoPlanner.edit("interests", draft: d, today: today).ui else { return XCTFail("tiles") }
        XCTAssertEqual(tiles.topic, "interests"); XCTAssertNotNil(tiles.choose)
        guard case .budget(let b)? = DemoPlanner.edit("budget", draft: d, today: today).ui else { return XCTFail("budget") }
        XCTAssertTrue(b.currencies.contains("USD")); XCTAssertTrue(b.canConvert(to: "EUR"))

        // Several months: compared first, then one confirmed.
        let picks = Array(when.months.prefix(3).map(\.value))
        let cmp = DemoPlanner.answer(.months(picks, nights: 5), line: "x", draft: d)
        XCTAssertEqual(cmp.ask, "confirm")
        guard case .compare(let c)? = cmp.ui else { return XCTFail("compare") }
        XCTAssertEqual(c.rows.map(\.value), picks); XCTAssertEqual(c.rows.filter(\.suggested).count, 1)
        d = cmp.draft ?? d
        let ok = DemoPlanner.answer(.month(picks[1], nights: 5), line: c.rows[1].label, draft: d)
        XCTAssertEqual(ok.draft?.month, picks[1])
        XCTAssertEqual(DemoPlanner.answer(.tiles("interests", ids: ["food", "shows"]), line: "Food, Shows", draft: d).draft?.interests, ["food", "shows"])
        // A budget in dollars is kept in reais in the demo draft.
        XCTAssertEqual(DemoPlanner.answer(.budget(amount: 2000, perPerson: false, currency: "USD"), line: "x", draft: d).draft?.budgetBrl, 11_000)

        // As a job: running first, then the reply.
        let demo = DemoService()
        let job = try await demo.plannerStart(messages: [ChatMessage(role: "user", content: "Orlando")], draft: nil, brief: nil, answer: nil, edit: "budget")
        XCTAssertTrue(job.running)
        try await Task.sleep(nanoseconds: 1_300_000_000)
        let finished = try await demo.plannerJob(job.job)
        XCTAssertTrue(finished.done)
        if case .budget? = finished.result?.ui {} else { XCTFail("the budget widget comes back") }
        do { _ = try await demo.plannerJob("nope"); XCTFail("unknown job") } catch let e as APIError { XCTAssertEqual(e.status, 404) }
    }

    func testPlannerPushRoute() {
        XCTAssertEqual(PushRoute(userInfo: ["type": "planner"]), .planner)
        XCTAssertEqual(PushRoute(userInfo: ["type": "invited", "trip_id": 3]), .invites)
    }

    // Review fixes (travel #121): one currency format, the running brief and the optimistic tick.
    func testPlannerCurrencyFormat() {
        defer { Fmt.locale = Locale(identifier: "en_GB") }
        Fmt.locale = Locale(identifier: "en_US")
        XCTAssertEqual(Fmt.wholeMoney(7800, "USD"), "$7,800")
        XCTAssertEqual(Fmt.currencySymbol("USD"), "$")
        XCTAssertEqual(Fmt.wholeNumber(7800.4), "7,800")
        Fmt.locale = Locale(identifier: "pt_BR")
        XCTAssertEqual(Fmt.wholeMoney(7800, "USD"), "US$ 7.800")
        XCTAssertEqual(Fmt.wholeMoney(7800, "BRL"), "R$ 7.800")
        XCTAssertEqual(Fmt.currencySymbol("BRL"), "R$")
        XCTAssertEqual(Fmt.currencySymbol("USD"), "US$")
        XCTAssertEqual(Fmt.wholeNumber(7800), "7.800")
        XCTAssertEqual(MoneyMask.format("780000"), "7.800,00", "typing still shows cents")
    }

    func testPlannerRunningBrief() throws {
        let running = LiveService.job(Data(#"""
        {"job":"j1","status":"running","progress":{"done":0,"total":0},
         "brief":{"v":1,"items":[{"topic":"interests","title":"Interests","state":"known","label":"Shopping +2"}],"extra_key":{"keep_me":1}}}
        """#.utf8))
        XCTAssertTrue(running.running)
        XCTAssertEqual(running.brief?.items.first?.label, "Shopping +2")
        XCTAssertNotNil(running.brief?.raw["extra_key"]?["keep_me"], "the brief stays raw, as the server sent it")
        XCTAssertNil(LiveService.job(Data(#"{"job":"j2","status":"running"}"#.utf8)).brief)

        XCTAssertEqual(PlanBrief.short(["Food", "Nature"]), "Food, Nature")
        XCTAssertEqual(PlanBrief.short(["Shopping", "Theme parks", "Nightlife"]), "Shopping +2")
        XCTAssertEqual(PlanBrief.short([]), "")
        let b = PlanBrief(raw: ["v": 1, "items": .array([["topic": "interests", "title": "Interests", "state": "unknown"]])])
        let m = b.marking("interests", label: "Food")
        XCTAssertEqual(m.items.first?.state, "known"); XCTAssertEqual(m.items.first?.label, "Food")
        XCTAssertEqual(m.raw, b.raw, "only what's drawn changes")
        XCTAssertEqual(b.marking("pace", label: "x").items, b.items)
    }

    func testDemoRunningBriefAndNeeds() async throws {
        let demo = DemoService()
        var d = PlanDraft(); d.travelers = 3; d.budgetBrl = 28000
        let start = try await demo.plannerStart(messages: [ChatMessage(role: "user", content: "Orlando")], draft: d, brief: nil, answer: nil, edit: nil)
        let j = try await demo.plannerJob(start.job)
        if j.running { XCTAssertEqual(j.brief?.items.first { $0.topic == "budget" }?.label, Fmt.wholeMoney(28000, "BRL")) }
        let r = try await demo.plannerChat(messages: [ChatMessage(role: "user", content: "3 people")], draft: d, brief: nil,
                                           answer: .who(adults: 2, kids: 1, babies: 0, ages: [3], needs: ["stroller", "naps"]), edit: nil)
        XCTAssertEqual(r.brief?.items.first { $0.topic == "who" }?.label, "3 people · Stroller, Nap time")
    }
}
