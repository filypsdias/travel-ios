import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

final class TravelKitTests: XCTestCase {
    func fixture() throws -> TripFull {
        let url = Bundle.module.url(forResource: "trip", withExtension: "json", subdirectory: "Fixtures")!
        return try Coders.decoder.decode(TripFull.self, from: Data(contentsOf: url))
    }

    func testDecodesServerTrip() throws {
        let t = try fixture()
        XCTAssertEqual(t.trip.title, "Sample trip")
        XCTAssertEqual(t.items.count, 3)
        XCTAssertEqual(t.items[1].price, 4629)
        XCTAssertEqual(t.items[1].details?["company"]?.string, "X")
        XCTAssertEqual(t.travellers[0].documents[0].file?.url, "/documents/9/file")
        XCTAssertEqual(t.travellers[0].documents[0].title, "Travel insurance")
        XCTAssertEqual(t.passes?.first?.barcodeFormat, .pdf417)
        XCTAssertEqual(t.photos.first?.urls?.thumb, "/photos/5/thumb")
        XCTAssertEqual(t.warningCount, 1)
    }

    func testDecodesServerReview() throws {
        let url = Bundle.module.url(forResource: "review", withExtension: "json", subdirectory: "Fixtures")!
        let r = try Coders.decoder.decode(TripReview.self, from: Data(contentsOf: url))
        XCTAssertEqual(r.status, "ready")
        XCTAssertEqual(r.regenerationsLeft, 3)
        XCTAssertEqual(r.stats?.kmEst, 13980)
        XCTAssertEqual(r.flightRoute, ["GRU–MCO", "MIA–GRU"])
        XCTAssertEqual(r.days?[1].photoId, 1)
        XCTAssertEqual(r.money?.byCategory.first?.id, "hotels")
        XCTAssertEqual(r.money?.topPayer?.name, "Filipe Dias")
        XCTAssertEqual(r.money?.settled, true)
        XCTAssertEqual(r.people?.last?.child, true)
        XCTAssertEqual(r.ai?.kids.first?.moments.count, 3)
        let none = try Coders.decoder.decode(TripReview.self, from: Data(#"{"status":"none","ended":false,"regenerations_left":3}"#.utf8))
        XCTAssertNil(none.stats)
    }

    func testDemoReview() async throws {
        let demo = DemoService()
        let r = try await demo.review(trip: 7)
        XCTAssertEqual(r.trip?.title, "Lisbon & Porto")
        XCTAssertNotNil(r.available)
        let again = try await demo.makeReview(trip: 7, notes: false, family: false)
        XCTAssertEqual(again.regenerationsLeft, 2)
        XCTAssertEqual(again.ai?.kids, [], "The children only when asked for")
        let family = try await demo.makeReview(trip: 7, notes: false, family: true)
        XCTAssertFalse(family.ai?.kids.isEmpty ?? true)
        let none = try await demo.review(trip: 1)
        XCTAssertEqual(none.status, "none")
        XCTAssertEqual(demo.reviewPhoto(3), "asset:cover-lisbon")
        let live = LiveService(server: URL(string: "https://travel.example.com")!, token: "t", cache: OfflineCache(directory: FileManager.default.temporaryDirectory))
        XCTAssertEqual(live.reviewPhoto(3), "/photos/3/thumb")
    }

    func testDemoSuggestsDestinations() async throws {
        let demo = DemoService()
        let found = try await demo.searchDestinations(" brasi")
        XCTAssertEqual(found, ["Brasília"], "Typed without the accent")
        let short = try await demo.searchDestinations("b")
        XCTAssertEqual(short, [], "One letter says too little")
    }

    func testDaysAndSpans() throws {
        let t = try fixture()
        XCTAssertEqual(t.days.count, 11)
        XCTAssertEqual(t.days.first, "2027-04-22")
        // the car spans every day of the rental, the cancelled plan shows nowhere
        XCTAssertTrue(t.items(on: "2027-04-25").contains { $0.kind == .car })
        XCTAssertFalse(t.items(on: "2027-04-23").contains { $0.status == .cancelled })
        XCTAssertEqual(t.bookings.map(\.id), [20, 21])
    }

    func testMoneyAndDates() {
        Fmt.locale = Locale(identifier: "pt_BR")
        XCTAssertEqual(Fmt.money(4629.64, "BRL"), "R$ 4.629,64")
        Fmt.currency = "EUR"
        XCTAssertEqual(Fmt.money(12), "€ 12,00")
        Fmt.currency = "USD"
        XCTAssertEqual(Fmt.percent(0.787), "79%")
        Fmt.locale = Locale(identifier: "en_GB")
        XCTAssertEqual(Fmt.money(12, "USD"), "US$12.00")
        XCTAssertEqual(Fmt.range("2027-04-22", "2027-05-02"), "22 Apr – 2 May")
        XCTAssertEqual(Fmt.range(nil, nil), "Dates to choose")
        let now = Fmt.date("2027-04-12")!
        XCTAssertEqual(Fmt.daysUntil("2027-04-22", now: now), 10)
    }

    func testDemoAppliesAIProposal() async throws {
        let demo = DemoService()
        let before = try await demo.trip(1).tasks.count
        let reply = try await demo.ask(trip: 1, messages: [ChatMessage(role: "user", content: "add a to-do for car seats")])
        let action = try XCTUnwrap(reply.actions?.first)
        XCTAssertEqual(action.type, "add_task")
        try await demo.apply(action, trip: 1)
        let after = try await demo.trip(1).tasks
        XCTAssertEqual(after.count, before + 1)
        XCTAssertTrue(after.contains { $0.title.contains("car seats") })
    }

    func testOfflineCacheRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let cache = OfflineCache(directory: dir)
        cache.save(Data("hi".utf8), key: "trip-1")
        XCTAssertEqual(cache.load(key: "trip-1"), Data("hi".utf8))
        XCTAssertNotNil(cache.savedAt(key: "trip-1"))
        cache.clear()
        XCTAssertNil(cache.load(key: "trip-1"))
    }

    /// Opt-in: decode the live server with a device token (TRAVEL_SERVER + TRAVEL_TOKEN). Never runs in CI.
    func testLiveServerDecodes() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let server = env["TRAVEL_SERVER"].flatMap(URL.init(string:)), let token = env["TRAVEL_TOKEN"] else { throw XCTSkip("no live server configured") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let api = LiveService(server: server, token: token, cache: OfflineCache(directory: dir))
        _ = try await api.me()
        for t in try await api.trips() {
            let full = try await api.trip(t.id)
            _ = try await api.budget(trip: t.id)
            print("live trip \(t.id): \(full.items.count) plans, \(full.travellers.count) travellers, \(full.tasks.count) tasks")
        }
        _ = try await api.aiSettings()
    }

    func testPlannerDraftRoundTrip() throws {
        let json = #"{"reply":"Here you go","chips":["Looks good"],"draft":{"title":"NYC","destination":"New York","start_date":"2027-05-10","end_date":"2027-05-13","travelers":3,"kids":"a toddler","budget_brl":8000,"pace":"relaxed","interests":["parks"],"days":[{"date":"2027-05-10","title":"Park day","places":[{"name":"Central Park Zoo","kind":"activity","area":"Central Park","time":"09:30","duration_min":120.0,"why":"Easy","est_cost_brl":290}]}],"currency":"EUR"},"provider":"builtin"}"#
        let r = try Coders.decoder.decode(PlanReply.self, from: Data(json.utf8))
        let d = try XCTUnwrap(r.draft)
        XCTAssertEqual(d.travelers, 3)
        XCTAssertEqual(d.budgetBrl, 8000)
        XCTAssertEqual(d.days[0].places[0].durationMin, 120)
        XCTAssertEqual(d.estimatedTotal, 290)
        // The costs' currency comes from the server and goes back with the draft (the trip is made in it).
        XCTAssertEqual(d.currency, "EUR")
        XCTAssertEqual(d.json["currency"]?.string, "EUR")
        // sent back to the server in snake_case
        XCTAssertEqual(d.json["start_date"]?.string, "2027-05-10")
        XCTAssertEqual(d.json["days"].flatMap { if case .array(let a) = $0 { a.first } else { nil } }?["places"].flatMap { if case .array(let a) = $0 { a.first } else { nil } }?["est_cost_brl"]?.number, 290)
        // missing fields don't break decoding
        let thin = try Coders.decoder.decode(PlanDraft.self, from: Data(#"{"destination":"Lisbon","days":[{"places":[{"name":"Belém"}]}]}"#.utf8))
        XCTAssertEqual(thin.placeCount, 1)
        XCTAssertNil(thin.travelers)
        XCTAssertNil(thin.currency, "older servers: no currency, shown as R$")
    }

    func testDemoPlannerAsksThenDrafts() async throws {
        let demo = DemoService(today: Fmt.date("2027-01-01")!)
        var draft: PlanDraft? = nil
        var msgs: [ChatMessage] = []
        for say in ["New York", "In May, 4 days", "Two adults and a toddler", "R$ 8.000", "Relaxed", "Parks and playgrounds"] {
            msgs.append(ChatMessage(role: "user", content: say))
            let r = try await demo.plannerChat(messages: msgs, draft: draft)
            draft = r.draft
            msgs.append(ChatMessage(role: "assistant", content: r.reply))
        }
        let d = try XCTUnwrap(draft)
        XCTAssertEqual(d.destination, "New York")
        XCTAssertEqual(d.travelers, 3)
        XCTAssertEqual(d.budgetBrl, 8000)
        XCTAssertEqual(d.pace, "relaxed")
        XCTAssertEqual(d.days.count, 4)
        XCTAssertTrue(d.days.allSatisfy { $0.places.allSatisfy { $0.lat != nil } })
        let swapped = DemoPlanner.turn("Swap Riverside Park on day 2 for something else", draft: d, today: Date())
        XCTAssertFalse(swapped.draft!.days[1].places.contains { $0.name == "Riverside Park" })
        let id = try await demo.plannerCreate(draft: d)
        let trips = try await demo.trips()
        XCTAssertEqual(trips.first?.id, id)
        let made = try await demo.trip(id)
        XCTAssertEqual(made.items.count, d.placeCount)
        XCTAssertTrue(made.items.allSatisfy { $0.status == .idea })
    }

    func testPlannerGoalsAndTickBoxesDecode() throws {
        let json = #"{"reply":"What do you enjoy?","chips":["Shopping","Attractions"],"multi":true,"off_topic":false,"draft":{"destination":"New York","goals":[{"kind":"shopping","title":"Shopping","prompt":"Kids' clothes, outlets","types":["kids","outlet"]},{"kind":"custom","title":"Broadway"}]}}"#
        let r = try Coders.decoder.decode(PlanReply.self, from: Data(json.utf8))
        XCTAssertEqual(r.multi, true)
        XCTAssertEqual(r.offTopic, false)
        let d = try XCTUnwrap(r.draft)
        XCTAssertEqual(d.goals.count, 2)
        XCTAssertEqual(d.goals[0].types, ["kids", "outlet"])
        XCTAssertEqual(d.goals[1].prompt, "")
        // goals go back to the server with the draft
        guard case .array(let gs)? = d.json["goals"] else { return XCTFail("goals in the draft json") }
        XCTAssertEqual(gs.first?["kind"]?.string, "shopping")
        // older replies without the new fields still decode
        let old = try Coders.decoder.decode(PlanReply.self, from: Data(#"{"reply":"Hi","draft":{"destination":"Lisbon"}}"#.utf8))
        XCTAssertNil(old.multi)
        XCTAssertEqual(old.draft?.goals, [])
    }

    func testDemoDeleteTripRemovesIt() async throws {
        let demo = DemoService(today: Fmt.date("2027-01-01")!)
        let before = try await demo.trips().map(\.id)
        XCTAssertTrue(before.contains(1))
        try await demo.deleteTrip(1)
        let after = try await demo.trips().map(\.id)
        XCTAssertFalse(after.contains(1))
        XCTAssertEqual(after.count, before.count - 1)
    }

    func testDemoPlannerTickBoxesMakeConciergeGoals() async throws {
        let demo = DemoService(today: Fmt.date("2027-01-01")!)
        var draft: PlanDraft? = nil
        var msgs: [ChatMessage] = []
        var last: PlanReply?
        func say(_ text: String) async throws {
            msgs.append(ChatMessage(role: "user", content: text))
            let r = try await demo.plannerChat(messages: msgs, draft: draft)
            draft = r.draft; last = r
            msgs.append(ChatMessage(role: "assistant", content: r.reply))
        }
        for s in ["New York with a toddler", "In May, 4 days", "Two adults and a toddler", "R$ 10.000"] { try await say(s) }
        XCTAssertNotEqual(last?.multi, true, "Pace is one answer, not tick boxes")
        try await say("Relaxed")
        XCTAssertEqual(last?.multi, true, "Interests are tick boxes")
        XCTAssertEqual(last?.chips, DemoPlanner.interestChips)
        XCTAssertFalse(last?.chips?.contains("Other") ?? true, "Other is the app's own box, not a chip")

        // Off topic in the middle: the fixed answer, nothing changes.
        let before = draft
        try await say("Tell me a joke about politics")
        XCTAssertEqual(last?.offTopic, true)
        XCTAssertEqual(last?.reply, DemoPlanner.offTopic.en)
        XCTAssertEqual(draft, before)
        let pt = DemoPlanner.turn("me conta uma piada", draft: before!, today: Date())
        XCTAssertEqual(pt.reply, DemoPlanner.offTopic.pt)
        msgs.removeLast(2)

        try await say("Shopping, Attractions, Other: Broadway show for kids")
        XCTAssertEqual(last?.multi, true, "Shopping asks a follow-up")
        XCTAssertEqual(last?.chips, DemoPlanner.shoppingChips)
        XCTAssertEqual(draft?.goals.map(\.kind), ["shopping", "sights", "custom"])
        XCTAssertEqual(draft?.goals[2].types, ["shows"])
        XCTAssertTrue(draft?.days.isEmpty ?? false)

        try await say("Kids' clothes, Outlets")
        let d = try XCTUnwrap(draft)
        XCTAssertEqual(d.goals[0].prompt, "Kids' clothes, Outlets")
        XCTAssertEqual(d.goals[0].types, ["kids", "clothes", "outlet"])
        XCTAssertEqual(d.days.count, 4)
        XCTAssertTrue(last?.reply.contains("AI Concierge") ?? false)

        // Create trip: each goal starts searching on the new trip, from New York.
        let id = try await demo.plannerCreate(draft: d)
        let made = try await demo.trip(id)
        let goals = try XCTUnwrap(made.goals)
        XCTAssertEqual(goals.map(\.title), ["Shopping", "Attractions", "Broadway show for kids"])
        XCTAssertTrue(goals.allSatisfy { $0.status == .working && $0.prefs.kidFriendly && $0.origin?.label == "New York" })
        XCTAssertEqual(goals[2].prefs.types, ["shows"])
        // The demo's search finishes after a few seconds; skip the wait.
        for g in goals { await demo.finishSearchNow(g.id) }
        let shows = try await demo.goal(goals[2].id)
        XCTAssertEqual(shows.status, .ready)
        XCTAssertEqual(shows.places?.first?.name, "New Victory Theater")
        let shop = try await demo.goal(goals[0].id)
        XCTAssertTrue(shop.places?.contains { $0.name == "Woodbury Common Premium Outlets" } ?? false)
        // The family's Miami trip is untouched.
        let miami = try await demo.trip(1)
        XCTAssertEqual(miami.goals?.count, 1)
    }

    // MARK: account export, delete and password reset

    func testDecodesDeleteAccountResult() throws {
        let r = try Coders.decoder.decode(DeleteAccountResult.self, from: Data(#"{"ok":true,"deleted_trips":2,"transferred_trips":1}"#.utf8))
        XCTAssertEqual(r, DeleteAccountResult(ok: true, deletedTrips: 2, transferredTrips: 1))
        let pair = try Coders.decoder.decode(PairResult.self, from: Data(#"{"token":"t0k","user":{"id":7,"email":"sam@example.com","name":"Sam","has_password":false}}"#.utf8))
        XCTAssertEqual(pair.user.hasPassword, false)
    }

    func testPlannerBriefAndWidgetsDecode() throws {
        let json = #"""
        {"reply":"Who's coming along?","chips":["2 adults","I don't know"],"multi":false,"ask":"who",
         "ui":{"type":"who","props":{"adults":2,"kids":1,"babies":0,"ages":[4]}},
         "brief":{"v":1,"topics":{"when":{"state":"known","value":{"start_date":"2027-05-10","nights":5}}},"pending":null,
                  "items":[{"topic":"who","title":"Who","state":"known","label":"2 adults · 1 kid (4)"},{"topic":"budget","title":"Budget","state":"unknown","label":""}]},
         "assumed":["when"],"draft":{"destination":"Orlando","month":"2027-05","nights":5,"days":[{"date":null,"title":"Parks","places":[]}]}}
        """#
        let r = try Coders.decoder.decode(PlanReply.self, from: Data(json.utf8))
        XCTAssertEqual(r.ask, "who")
        XCTAssertEqual(r.ui, .who(.init(adults: 2, kids: 1, babies: 0, ages: [4])))
        XCTAssertEqual(r.assumed, ["when"])
        XCTAssertEqual(r.brief?.items.map(\.topic), ["who", "budget"])
        XCTAssertEqual(r.brief?.items.first?.label, "2 adults · 1 kid (4)")
        XCTAssertEqual(r.draft?.month, "2027-05")
        XCTAssertEqual(r.draft?.nights, 5)
        XCTAssertNil(r.draft?.days.first?.date)
        // A widget this app doesn't know: no ui, the chips stay.
        let odd = try Coders.decoder.decode(PlanReply.self, from: Data(#"{"reply":"Where?","chips":["Lisbon"],"ui":{"type":"carousel","props":{}}}"#.utf8))
        XCTAssertNil(odd.ui)
        XCTAssertEqual(odd.chips, ["Lisbon"])
        // A broken budget (no range) falls back too.
        let broken = try Coders.decoder.decode(PlanReply.self, from: Data(#"{"reply":"Budget?","ui":{"type":"budget","props":{"currency":"BRL"}}}"#.utf8))
        XCTAssertNil(broken.ui)
        // Old servers: no brief, no ui.
        let old = try Coders.decoder.decode(PlanReply.self, from: Data(#"{"reply":"Hi"}"#.utf8))
        XCTAssertNil(old.brief); XCTAssertNil(old.ui)

        let when = try Coders.decoder.decode(PlanUI.self, from: Data(#"{"type":"when","props":{"months":[{"value":"2027-01","label":"Jan 2027"}],"month":null,"nights":40,"min":1,"max":30,"mode":"flexible","suggested":"2027-03"}}"#.utf8))
        guard case .when(let w) = when else { return XCTFail("when widget") }
        XCTAssertEqual(w.nights, 30, "nights stay inside min…max")
        XCTAssertEqual(w.mode, "flexible")
        let budget = try Coders.decoder.decode(PlanUI.self, from: Data(#"{"type":"budget","props":{"currency":"BRL","scope":"trip","amount":28000,"min":8000,"max":60000,"step":500,"travellers":3,"nights":5,"levels":{"budget":18000,"comfortable":28000,"premium":42000},"typical":null}}"#.utf8))
        guard case .budget(let b) = budget else { return XCTFail("budget widget") }
        XCTAssertEqual(b.amount, 28000); XCTAssertEqual(b.levels?.premium, 42000); XCTAssertNil(b.typical)
        // Kept on the phone and decoded again: the same widget.
        XCTAssertEqual(try JSONDecoder().decode(PlanUI.self, from: JSONEncoder().encode(budget)), budget)
    }

    func testPlannerSendsBriefBackExactly() async throws {
        let (api, _) = mocked()
        let reply = #"{"reply":"Budget?","chips":[],"ask":"budget","brief":{"v":1,"topics":{"when":{"state":"known","value":{"start_date":"2027-05-10","end_date":"2027-05-15"}}},"items":[{"topic":"when","title":"When","state":"known","label":"May"}]}}"#
        MockURL.reply(200, reply)
        let r = try await api.plannerChat(messages: [ChatMessage(role: "user", content: "May")], draft: nil, brief: nil, answer: nil, edit: nil)
        XCTAssertEqual(try XCTUnwrap(MockURL.lastBody)["brief"], .null, "the first turn sends brief: null, so the server answers with the brief")
        let brief = try XCTUnwrap(r.brief)
        XCTAssertEqual(brief.raw["topics"]?["when"]?["value"]?["start_date"]?.string, "2027-05-10", "snake_case keys inside the brief stay as the server wrote them")
        // Kept with the chat on the phone, then sent back.
        let kept = try JSONDecoder().decode(PlanBrief.self, from: JSONEncoder().encode(brief))
        XCTAssertEqual(kept, brief)
        _ = try await api.plannerChat(messages: [ChatMessage(role: "user", content: "Around R$ 28.000")], draft: nil, brief: kept,
                                      answer: .budget(amount: 28000, perPerson: false), edit: nil)
        let body = try XCTUnwrap(MockURL.lastBody)
        XCTAssertEqual(body["brief"], brief.raw)
        XCTAssertEqual(body["answer"]?["topic"]?.string, "budget")
        XCTAssertEqual(body["answer"]?["amount"]?.number, 28000)
        XCTAssertEqual(body["answer"]?["scope"]?.string, "trip")
        XCTAssertNil(body["edit"])
        _ = try await api.plannerChat(messages: [ChatMessage(role: "user", content: "Change: Budget")], draft: nil, brief: kept, answer: nil, edit: "budget")
        XCTAssertEqual(MockURL.lastBody?["edit"]?.string, "budget")
        XCTAssertNil(MockURL.lastBody?["answer"])
        XCTAssertEqual(PlanAnswer.dontKnow("who").json["dontknow"], .bool(true))
        XCTAssertEqual(PlanAnswer.who(adults: 2, kids: 1, babies: 1, ages: [5, 9]).json["ages"], .array([.number(5)]), "one age per kid")
    }

    func testDemoPlannerBriefEditAndAnswer() async throws {
        let demo = DemoService(today: Fmt.date("2027-01-01")!)
        let first = try await demo.plannerChat(messages: [ChatMessage(role: "user", content: "New York")], draft: nil)
        XCTAssertEqual(first.brief?.items.first { $0.topic == "where" }?.state, "known")
        let edit = try await demo.plannerChat(messages: [ChatMessage(role: "user", content: "Change: When")], draft: first.draft, brief: first.brief, answer: nil, edit: "when")
        guard case .when(let w)? = edit.ui else { return XCTFail("when widget") }
        XCTAssertEqual(w.months.count, 12)
        let answered = try await demo.plannerChat(messages: [ChatMessage(role: "user", content: "May 2027 · 5 nights")], draft: edit.draft, brief: edit.brief,
                                                  answer: .month("2027-05", nights: 5), edit: nil)
        XCTAssertEqual(answered.draft?.month, "2027-05")
        XCTAssertEqual(answered.draft?.nights, 5)
        XCTAssertEqual(answered.brief?.items.first { $0.topic == "when" }?.state, "known")
    }

    func testTripMonthDatesToSet() throws {
        let t = try Coders.decoder.decode(Trip.self, from: Data(#"{"id":3,"title":"Orlando","start_date":null,"month":"2027-05"}"#.utf8))
        XCTAssertEqual(t.month, "2027-05")
        XCTAssertTrue(Fmt.tripDates(t.startDate, t.endDate, month: t.month).contains("dates to set"))
        XCTAssertTrue(Fmt.tripDates(t.startDate, t.endDate, month: t.month).contains("2027"))
        XCTAssertEqual(Fmt.tripDates("2027-04-22", "2027-05-02", month: "2027-04"), Fmt.range("2027-04-22", "2027-05-02"))
        XCTAssertEqual(Fmt.tripDates(nil, nil, month: nil), Fmt.range(nil, nil))
        let old = try Coders.decoder.decode(Trip.self, from: Data(#"{"id":3,"title":"Orlando"}"#.utf8))
        XCTAssertNil(old.month)
    }

    func testProactiveCardsDecodeAndRequests() async throws {
        let json = #"""
        {"cards":[{"id":"c_1","kind":"weather","day":"2027-04-25","title":"Rain likely","body":"Swap?","created_at":"2027-04-18T10:00:00Z","status":"new",
          "weather":{"condition":"rain","high_c":27,"low_c":22,"precip_pct":80,"attribution":{"name":"Apple Weather","url":"https://developer.apple.com/weatherkit/data-source-attribution/"}},
          "morning":null,"gaps":null,"action":{"type":"swap","label":"Swap to indoor plan","remove":[8],"add":[{"title":"Museum","notes":null}]}},
         {"id":"c_2","kind":"gaps","day":null,"title":"No stay","body":"1 night","created_at":"2027-04-18T10:00:00Z","status":"new","weather":null,
          "morning":null,"gaps":{"nights":["2027-05-01","2027-05-02"],"missing":"hotel","days_to_go":98},"action":null},
         {"id":"c_3","kind":"morning","day":"2027-04-23","title":"Good morning","body":"Today","status":"new",
          "morning":{"sunset":"19:48","leave_at":"09:15","items":[{"title":"Frost Museum","time":"10:00"}]},"weather":{"condition":"clear","high_c":29}}]}
        """#
        let (api, _) = mocked()
        MockURL.reply(200, json)
        let feed = try await api.cards(trip: 1), cards = feed.cards
        XCTAssertNil(feed.on, "An older server can't turn them off per trip")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/1/cards")
        XCTAssertEqual(cards.count, 3)
        XCTAssertEqual(cards[0].weather?.precipPct, 80)
        XCTAssertEqual(cards[0].weather?.attribution?.url, "https://developer.apple.com/weatherkit/data-source-attribution/")
        XCTAssertEqual(cards[0].action?.remove, [8])
        XCTAssertTrue(cards[0].canApply)
        XCTAssertFalse(cards[1].canApply)
        XCTAssertEqual(cards[1].gaps?.daysToGo, 98)
        XCTAssertEqual(cards[2].morning?.leaveAt, "09:15")
        XCTAssertNil(cards[2].weather?.attribution)

        MockURL.reply(200, #"{"card":{"id":"c_1","kind":"weather","title":"Rain likely","body":"Swap?","status":"applied"}}"#)
        let applied = try await api.applyCard(trip: 1, card: "c_1", stamp: nil)
        XCTAssertEqual(applied.status, "applied")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/1/cards/c_1/apply")
        XCTAssertEqual(MockURL.last?.httpMethod, "POST")
        MockURL.reply(200, #"{"ok":true}"#)
        try await api.dismissCard(trip: 1, card: "c_1")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/1/cards/c_1/dismiss")
        MockURL.reply(200, #"{"weather":false,"gaps":true,"morning":true}"#)
        let prefs = try await api.saveProactive(ProactivePrefs(weather: false))
        XCTAssertEqual(MockURL.last?.httpMethod, "PUT")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/me/proactive")
        XCTAssertEqual(MockURL.lastBody?["weather"], .bool(false))
        XCTAssertFalse(prefs.weather)
        XCTAssertEqual(try Coders.decoder.decode(ProactivePrefs.self, from: Data("{}".utf8)), ProactivePrefs())

        // Pushes for cards open the trip, like the other trip pushes.
        XCTAssertEqual(PushRoute(userInfo: ["type": "weather", "trip_id": 7, "card_id": "c_1"]), .trip(7))
        XCTAssertEqual(PushRoute(userInfo: ["type": "morning", "trip_id": "7"]), .trip(7))
    }

    func testDemoCardsApplySwapsThePlans() async throws {
        let demo = DemoService(today: Fmt.date("2027-01-01")!)
        let cards = try await demo.cards(trip: 1).cards
        let rain = try XCTUnwrap(cards.first { $0.kind == "weather" })
        XCTAssertNotNil(rain.weather?.attribution)
        let before = try await demo.trip(1).items
        let applied = try await demo.applyCard(trip: 1, card: rain.id, stamp: rain.stamp)
        XCTAssertEqual(applied.status, "applied")
        let after = try await demo.trip(1).items
        // The outdoor plans stay, as ideas without a day.
        let out = after.filter { rain.action!.remove.contains($0.id) }
        XCTAssertEqual(out.map(\.status), [.idea])
        XCTAssertNil(out.first?.startDate)
        XCTAssertEqual(after.count, before.count + rain.action!.add.count)
        do { _ = try await demo.applyCard(trip: 1, card: rain.id, stamp: nil); XCTFail("applies once") } catch {}
        let undone = try await demo.undoCard(trip: 1, card: rain.id)
        XCTAssertTrue(undone.canApply)
        let back = try await demo.trip(1).items
        XCTAssertEqual(back, before)
        try await demo.dismissCard(trip: 1, card: rain.id)
        let left = try await demo.cards(trip: 1).cards
        XCTAssertFalse(left.contains { $0.id == rain.id })
    }

    func testAccountRequests() async throws {
        let (api, session) = mocked()
        MockURL.reply(200, #"{"version":1,"trips":[]}"#)
        let export = try await api.exportAccount()
        XCTAssertEqual(export, Data(#"{"version":1,"trips":[]}"#.utf8))
        var req = try XCTUnwrap(MockURL.last)
        XCTAssertEqual(req.httpMethod, "GET")
        XCTAssertEqual(req.url?.path, "/api/me/export")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer demo-token")

        MockURL.reply(200, #"{"ok":true,"deleted_trips":3,"transferred_trips":1}"#)
        let gone = try await api.deleteAccount(password: "correct horse")
        XCTAssertEqual(gone.deletedTrips, 3)
        XCTAssertEqual(gone.transferredTrips, 1)
        req = try XCTUnwrap(MockURL.last)
        XCTAssertEqual(req.httpMethod, "DELETE")
        XCTAssertEqual(req.url?.path, "/api/me")
        XCTAssertEqual(MockURL.lastBody, ["password": "correct horse"])

        MockURL.reply(200, #"{"ok":true,"deleted_trips":0,"transferred_trips":0}"#)
        _ = try await api.deleteAccount(password: nil)
        XCTAssertEqual(MockURL.lastBody, ["confirm": "DELETE"])

        MockURL.reply(401, #"{"error":"Wrong password."}"#)
        do { _ = try await api.deleteAccount(password: "nope"); XCTFail("wrong password should throw") }
        catch let e as APIError { XCTAssertEqual(e, APIError(status: 401, message: "Wrong password.")) }

        MockURL.reply(409, #"{"error":"You are the only admin."}"#)
        do { _ = try await api.deleteAccount(password: "correct horse"); XCTFail("refused delete should throw") }
        catch let e as APIError { XCTAssertEqual(e.status, 409); XCTAssertEqual(e.message, "You are the only admin.") }

        MockURL.reply(200, #"{"ok":true}"#)
        try await LiveService.forgotPassword(server: api.server, email: "sam@example.com", tz: "America/Sao_Paulo", lang: "pt-BR", session: session)
        req = try XCTUnwrap(MockURL.last)
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.url?.path, "/auth/forgot")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Trips-CSRF"), "1")
        XCTAssertNil(req.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(MockURL.lastBody, ["email": "sam@example.com", "tz": "America/Sao_Paulo", "lang": "pt-BR"])

        MockURL.reply(200, #"{"token":"new-token","user":{"id":7,"email":"sam@example.com","name":"Sam"}}"#)
        let signedIn = try await api.resetPassword(token: "reset-123", password: "a-new-long-password", deviceName: "Test iPhone")
        XCTAssertEqual(signedIn.token, "new-token")
        req = try XCTUnwrap(MockURL.last)
        XCTAssertEqual(req.url?.path, "/auth/reset")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Trips-CSRF"), "1")
        XCTAssertEqual(MockURL.lastBody, ["token": "reset-123", "password": "a-new-long-password", "device": true, "device_name": "Test iPhone"])
    }

    func testAppLinks() {
        XCTAssertEqual(AppLink(url: URL(string: "https://console.tripola.app/verify?token=abc123")!), .verify(token: "abc123"))
        XCTAssertEqual(AppLink(url: URL(string: "https://tripola.app/reset/?token=r-9&lang=pt-BR")!), .reset(token: "r-9"))
        XCTAssertEqual(AppLink(url: URL(string: "https://Console.Tripola.app/Verify?token=x")!)?.token, "x")
        XCTAssertNil(AppLink(url: URL(string: "https://console.tripola.app/verify")!), "no token")
        XCTAssertNil(AppLink(url: URL(string: "https://console.tripola.app/verify?token=")!), "empty token")
        XCTAssertNil(AppLink(url: URL(string: "https://evil.example.com/verify?token=abc")!), "another host")
        XCTAssertNil(AppLink(url: URL(string: "http://console.tripola.app/verify?token=abc")!), "not https")
        XCTAssertNil(AppLink(url: URL(string: "https://console.tripola.app/trips?token=abc")!), "another page")
    }

    func testGoogleSignIn() async throws {
        let g = GoogleSignIn()
        XCTAssertEqual(g.callbackScheme, "com.googleusercontent.apps.704512523269-n9gljil5gcmg70bigvktlgne7o2bt10e")
        XCTAssertEqual(g.redirectURI, "com.googleusercontent.apps.704512523269-n9gljil5gcmg70bigvktlgne7o2bt10e:/oauth2redirect")

        let url = g.authorizationURL(state: "st-1", codeChallenge: "ch_A-1", hashedNonce: "abc123")
        XCTAssertEqual(url.host, "accounts.google.com")
        let items = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["client_id"], GoogleSignIn.tripolaClientID)
        XCTAssertEqual(items["redirect_uri"], g.redirectURI)
        XCTAssertEqual(items["response_type"], "code")
        XCTAssertEqual(items["scope"], "openid email profile")
        XCTAssertEqual(items["state"], "st-1")
        XCTAssertEqual(items["nonce"], "abc123")
        XCTAssertEqual(items["code_challenge"], "ch_A-1")
        XCTAssertEqual(items["code_challenge_method"], "S256")
        XCTAssertNil(items["client_secret"])

        let base = g.redirectURI
        XCTAssertEqual(g.callback(URL(string: "\(base)?state=st-1&code=4/abc")!, state: "st-1"), .code("4/abc"))
        XCTAssertEqual(g.callback(URL(string: "\(base)?state=other&code=4/abc")!, state: "st-1"), .failed, "a different state doesn't count")
        XCTAssertEqual(g.callback(URL(string: "\(base)?error=access_denied&state=st-1")!, state: "st-1"), .cancelled)
        XCTAssertEqual(g.callback(URL(string: "\(base)?error=server_error&state=st-1")!, state: "st-1"), .failed)
        XCTAssertEqual(g.callback(URL(string: "https://evil.example/?state=st-1&code=x")!, state: "st-1"), .failed, "only our scheme")

        let req = g.tokenRequest(code: "4/a b+c", verifier: "v~1")
        XCTAssertEqual(req.url, GoogleSignIn.tokenURL)
        XCTAssertEqual(req.httpMethod, "POST")
        let form = String(decoding: req.httpBody ?? Data(), as: UTF8.self)
        XCTAssertTrue(form.contains("code=4%2Fa%20b%2Bc"), form)
        XCTAssertTrue(form.contains("code_verifier=v~1"), form)
        XCTAssertTrue(form.contains("grant_type=authorization_code"), form)
        XCTAssertFalse(form.contains("client_secret"), "an iPhone client has no secret")
        XCTAssertEqual(GoogleSignIn.idToken(in: Data(#"{"access_token":"a","id_token":"h.p.s"}"#.utf8)), "h.p.s")
        XCTAssertNil(GoogleSignIn.idToken(in: Data(#"{"error":"invalid_grant"}"#.utf8)))

        let (api, session) = mocked()
        MockURL.reply(200, #"{"token":"tr_google","user":{"id":9,"email":"sam@example.com","name":"Sam","has_password":false,"google":true,"email_verified":true},"created":true}"#)
        let r = try await LiveService.signInWithGoogle(server: api.server, idToken: "h.p.s", nonce: "raw-nonce", deviceName: "Test iPhone", lang: "pt-BR", session: session)
        XCTAssertEqual(r.token, "tr_google")
        XCTAssertEqual(r.user.google, true)
        let sent = try XCTUnwrap(MockURL.last)
        XCTAssertEqual(sent.httpMethod, "POST")
        XCTAssertEqual(sent.url?.path, "/auth/google")
        XCTAssertEqual(sent.value(forHTTPHeaderField: "X-Trips-CSRF"), "1")
        XCTAssertNil(sent.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(MockURL.lastBody, ["id_token": "h.p.s", "nonce": "raw-nonce", "device_name": "Test iPhone", "lang": "pt-BR"])

        MockURL.reply(400, #"{"error":"No confirmed email.","reason":"no_email"}"#)
        do { _ = try await LiveService.signInWithGoogle(server: api.server, idToken: "t", nonce: "n", deviceName: "d", session: session); XCTFail("should throw") }
        catch let e as APIError { XCTAssertEqual(e.status, 400); XCTAssertEqual(e.reason, "no_email") }
    }

    func testAppleSignInAndEmailLinks() async throws {
        let (api, session) = mocked()
        MockURL.reply(200, #"{"token":"tr_apple","user":{"id":9,"email":"x@privaterelay.appleid.com","name":"Sam","has_password":false,"apple":true,"email_verified":true},"created":true}"#)
        let r = try await LiveService.signInWithApple(server: api.server, identityToken: "id.tok.en", authorizationCode: "code-1", nonce: "raw-nonce", name: " Sam ", deviceName: "Test iPhone", lang: "pt-BR", session: session)
        XCTAssertEqual(r.token, "tr_apple")
        XCTAssertEqual(r.user.apple, true)
        XCTAssertEqual(r.user.hasPassword, false)
        var req = try XCTUnwrap(MockURL.last)
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.url?.path, "/auth/apple")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Trips-CSRF"), "1")
        XCTAssertNil(req.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(MockURL.lastBody, ["identity_token": "id.tok.en", "nonce": "raw-nonce", "authorization_code": "code-1", "name": "Sam", "device_name": "Test iPhone", "lang": "pt-BR"])

        MockURL.reply(200, #"{"token":"tr_apple","user":{"id":9,"email":"x@privaterelay.appleid.com","name":"Sam"},"created":false}"#)
        _ = try await LiveService.signInWithApple(server: api.server, identityToken: "t", authorizationCode: nil, nonce: "n", name: nil, deviceName: "Test iPhone", lang: "en", session: session)
        XCTAssertEqual(MockURL.lastBody, ["identity_token": "t", "nonce": "n", "device_name": "Test iPhone", "lang": "en"], "no name or code the second time")

        MockURL.reply(401, #"{"error":"Sign in with Apple didn't work. Try again."}"#)
        do { _ = try await LiveService.signInWithApple(server: api.server, identityToken: "bad", authorizationCode: nil, nonce: "n", name: nil, deviceName: "d", session: session); XCTFail("a bad token should throw") }
        catch let e as APIError { XCTAssertEqual(e.status, 401) }

        MockURL.reply(200, #"{"ok":true,"email":"sam@example.com"}"#)
        let confirmed = try await LiveService.confirmEmail(server: api.server, token: "v-1", session: session)
        XCTAssertEqual(confirmed, .confirmed(email: "sam@example.com"))
        req = try XCTUnwrap(MockURL.last)
        XCTAssertEqual(req.url?.path, "/auth/verify")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Trips-CSRF"), "1")
        XCTAssertEqual(MockURL.lastBody, ["token": "v-1"])

        MockURL.reply(200, #"{"ok":true,"already":true,"email":"sam@example.com"}"#)
        let again = try await LiveService.confirmEmail(server: api.server, token: "v-1", session: session)
        XCTAssertEqual(again, .alreadyConfirmed(email: "sam@example.com"))

        MockURL.reply(400, #"{"error":"This link has expired.","reason":"expired"}"#)
        do { _ = try await LiveService.confirmEmail(server: api.server, token: "old", session: session); XCTFail("an expired link should throw") }
        catch let e as LinkError { XCTAssertEqual(e, LinkError(reason: "expired", message: "This link has expired.")) }

        MockURL.reply(200, #"{"ok":true}"#)
        try await LiveService.resendConfirmation(server: api.server, token: "old", lang: "de", session: session)
        XCTAssertEqual(MockURL.last?.url?.path, "/auth/verify-resend")
        XCTAssertEqual(MockURL.lastBody, ["token": "old", "lang": "de"])

        MockURL.reply(200, #"{"email":"sam@example.com","name":"Sam"}"#)
        let email = try await LiveService.resetLinkEmail(server: api.server, token: "r 1", session: session)
        XCTAssertEqual(email, "sam@example.com")
        req = try XCTUnwrap(MockURL.last)
        XCTAssertEqual(req.httpMethod, "GET")
        XCTAssertEqual(req.url?.path, "/auth/reset")
        XCTAssertEqual(URLComponents(url: req.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, "r 1")

        MockURL.reply(400, #"{"error":"This link was already used.","reason":"used"}"#)
        do { _ = try await LiveService.resetLinkEmail(server: api.server, token: "used", session: session); XCTFail("a used link should throw") }
        catch let e as LinkError { XCTAssertEqual(e.reason, "used") }
    }

    func testEmailConfirmation() async throws {
        let (api, _) = mocked()
        let user = try Coders.decoder.decode(User.self, from: Data(#"{"id":7,"email":"sam@example.com","name":"Sam","email_verified":false}"#.utf8))
        XCTAssertEqual(user.emailVerified, false)
        XCTAssertNil(try Coders.decoder.decode(User.self, from: Data(#"{"id":7,"email":"sam@example.com","name":"Sam"}"#.utf8)).emailVerified)

        MockURL.reply(200, #"{"ok":true}"#)
        let sent = try await api.sendVerifyEmail()
        XCTAssertEqual(sent, .sent)
        let req = try XCTUnwrap(MockURL.last)
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.url?.path, "/api/me/verify-email")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer demo-token")
        if case .object(let body)? = MockURL.lastBody { XCTAssertNotNil(body["lang"]) } else { XCTFail("the language goes along") }

        MockURL.reply(200, #"{"ok":true,"verified":true}"#)
        let already = try await api.sendVerifyEmail()
        XCTAssertEqual(already, .verified)

        MockURL.reply(429, #"{"error":"A confirmation email was sent a moment ago. Try again later.","code":"verify_wait","retry_after":42}"#)
        let wait = try await api.sendVerifyEmail()
        XCTAssertEqual(wait, .wait(seconds: 42))

        MockURL.reply(500, #"{"error":"Mail is not set up."}"#)
        do { _ = try await api.sendVerifyEmail(); XCTFail("a server error should throw") }
        catch let e as APIError { XCTAssertEqual(e, APIError(status: 500, message: "Mail is not set up.")) }

        let demoSent = try await DemoService().sendVerifyEmail()
        XCTAssertEqual(demoSent, .sent)
    }

    func testAIConsent() async throws {
        let (api, _) = mocked()
        let user = try Coders.decoder.decode(User.self, from: Data(#"{"id":7,"email":"sam@example.com","name":"Sam","ai_consent":true,"ai_consent_at":"2026-12-18 00:00:00"}"#.utf8))
        XCTAssertEqual(user.aiConsent, true)
        XCTAssertNil(try Coders.decoder.decode(User.self, from: Data(#"{"id":7,"email":"sam@example.com","name":"Sam"}"#.utf8)).aiConsent)

        MockURL.reply(200, #"{"user":{"id":7,"email":"sam@example.com","name":"Sam","ai_consent":false}}"#)
        let off = try await api.setAIConsent(false)
        XCTAssertEqual(off.aiConsent, false)
        XCTAssertEqual(MockURL.last?.httpMethod, "DELETE")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/me/ai-consent")

        // Nobody to ask: the refusal comes through and says why.
        AIConsentGate.shared.ask = nil
        let refused = #"{"error":"Allow AI features first.","code":"ai_consent_required"}"#
        MockURL.reply(403, refused)
        do { _ = try await api.ask(trip: 3, messages: []); XCTFail("AI needs consent first") }
        catch let e as APIError { XCTAssertTrue(e.needsAIConsent); XCTAssertEqual(e.status, 403) }

        // Saying no keeps it off; saying yes saves it and does what was asked.
        AIConsentGate.shared.ask = { false }
        do { _ = try await api.ask(trip: 3, messages: []); XCTFail("declined stays off") }
        catch let e as APIError { XCTAssertTrue(e.needsAIConsent) }

        AIConsentGate.shared.ask = { true }
        defer { AIConsentGate.shared.ask = nil }
        MockURL.reply(200, #"{"reply":"Here you go"}"#)
        MockURL.queue(403, refused)
        MockURL.queue(200, #"{"user":{"id":7,"email":"sam@example.com","name":"Sam","ai_consent":true}}"#)
        let r = try await api.ask(trip: 3, messages: [])
        XCTAssertEqual(r.reply, "Here you go")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/ask")

        let demo = try await DemoService().setAIConsent(true)
        XCTAssertEqual(demo.aiConsent, true)
    }

    func testDemoExportAndDelete() async throws {
        let demo = DemoService()
        let export = try await demo.exportAccount()
        let doc = try Coders.decoder.decode(JSON.self, from: export)
        XCTAssertEqual(doc["user"]?["email"]?.string, "alex@example.com")
        do { _ = try await demo.deleteAccount(password: ""); XCTFail("empty password should throw") }
        catch let e as APIError { XCTAssertEqual(e.status, 401) }
        let r = try await demo.deleteAccount(password: "anything")
        XCTAssertEqual(r.deletedTrips, 1)
        do { _ = try await demo.trips(); XCTFail("a deleted account is signed out") }
        catch let e as APIError { XCTAssertTrue(e.isSignedOut) }
    }

    func testShareCodes() {
        XCTAssertEqual(ShareCodes.clean(" lx7k-4p9q "), "LX7K4P9Q")
        XCTAssertEqual(ShareCodes.clean("https://travel.example.com/j/LX7K4P9Q"), "LX7K4P9Q")
        XCTAssertEqual(ShareCodes.clean("https://travel.example.com/#join=lx7k4p9q"), "LX7K4P9Q")
        XCTAssertEqual(ShareCodes.display("lx7k4p9q"), "LX7K-4P9Q")
        XCTAssertTrue(ShareCodes.looksValid("LX7K 4P9Q"))
        XCTAssertFalse(ShareCodes.looksValid("LX7K4P9"), "too short")
        XCTAssertFalse(ShareCodes.looksValid("LX7K4P90"), "0 is never in a code")
        XCTAssertEqual(ShareCodes.label(.viewer), "View only")
        XCTAssertEqual(ShareCodes.label(.editor), "Can edit")
    }

    func testDecodesSharing() throws {
        let json = #"""
        {"trip":{"id":3,"title":"Rio","role":"viewer"},"members":[],"items":[],"photos":[],"travellers":[],
         "tasks":[{"id":1,"list":"packing","title":"Towels","done":true,"private":false},{"id":2,"list":"todo","title":"Mine","done":false,"private":true}],
         "shopping":[{"id":5,"title":"Gift","bought":false,"private":true}],
         "invites":[{"id":9,"user_id":4,"email":"bruno@example.com","name":"Bruno","role":"editor","created_at":"2026-12-14T10:00:00Z"}]}
        """#
        let f = try Coders.decoder.decode(TripFull.self, from: Data(json.utf8))
        XCTAssertEqual(f.tasks.map(\.isPrivate), [false, true])
        XCTAssertEqual(f.shopping?.first?.isPrivate, true)
        XCTAssertEqual(f.invites?.first?.name, "Bruno")
        let p = try Coders.decoder.decode([PendingInvite].self, from: Data(#"[{"id":1,"role":"editor","invited_by":"Alex","trip":{"id":3,"title":"Rio","owner_name":"Alex"}}]"#.utf8))
        XCTAssertEqual(p.first?.trip.ownerName, "Alex")
        let j = try Coders.decoder.decode(JoinPreview.self, from: Data(#"{"trip":{"id":3,"title":"Rio"},"role":"viewer","member_role":null,"expires_at":"2026-12-21T10:00:00Z"}"#.utf8))
        XCTAssertNil(j.memberRole)
    }

    func testMonthTripKeepsPlansByDayNumber() throws {
        let json = #"""
        {"trip":{"id":13,"title":"Pirenópolis","month":"2027-10"},"members":[],"photos":[],"travellers":[],"tasks":[],
         "items":[{"id":1,"kind":"activity","status":"idea","title":"Rua do Lazer","start_time":"19:00","day":2},
                  {"id":2,"kind":"activity","status":"idea","title":"Igreja Matriz","start_time":"16:00","day":2},
                  {"id":3,"kind":"activity","status":"idea","title":"Véu de Noiva","start_time":"09:30","day":1},
                  {"id":4,"kind":"activity","status":"idea","title":"Someday"}]}
        """#
        let f = try Coders.decoder.decode(TripFull.self, from: Data(json.utf8))
        XCTAssertEqual(f.days, [])
        XCTAssertEqual(f.planDays, ["#1", "#2"])
        XCTAssertEqual(f.items(on: "#1").map(\.title), ["Véu de Noiva"])
        XCTAssertEqual(f.items(on: "#2").map(\.title), ["Igreja Matriz", "Rua do Lazer"], "by time")
    }

    func testDecodesWalletPass() throws {
        let json = #"""
        {"trips":[{"id":4,"title":"Lisbon & Porto","destinations":"Lisbon, Porto","role":"owner","members":["Ana","Rui"],"booked_count":3,"todo_open":2,
                   "route":{"from":"GRU","to":"OPO","from_city":"São Paulo","to_city":"Porto"}},
                  {"id":5,"title":"Rio","destinations":"Rio de Janeiro","route":{"from":"BSB","to":null,"from_city":"Brasília","to_city":"Rio de Janeiro"}}]}
        """#
        struct Trips: Decodable { var trips: [TripSummary] }
        let t = try Coders.decoder.decode(Trips.self, from: Data(json.utf8)).trips
        XCTAssertEqual(t[0].members, ["Ana", "Rui"])
        XCTAssertEqual(t[0].bookedCount, 3)
        XCTAssertEqual(t[0].todoOpen, 2)
        XCTAssertEqual(t[0].route, TripRoute(from: "GRU", to: "OPO", fromCity: "São Paulo", toCity: "Porto"))
        XCTAssertEqual(t[0].passRoute.to, "OPO", "the server's route wins")
        XCTAssertNil(t[1].route?.to)
        XCTAssertEqual(t[1].passRoute.to, "GIG", "a missing airport comes from the destination")
        XCTAssertEqual(t[1].passRoute.toCity, "Rio de Janeiro")
    }

    func testOldServerTripsDecodeWithoutWalletFields() throws {
        let json = #"[{"id":2,"title":"Miami","destinations":"Miami, Orlando","start_date":"2027-04-22","member_count":2}]"#
        let t = try Coders.decoder.decode([TripSummary].self, from: Data(json.utf8))
        XCTAssertNil(t[0].members)
        XCTAssertNil(t[0].bookedCount)
        XCTAssertNil(t[0].todoOpen)
        XCTAssertNil(t[0].route)
        XCTAssertEqual(t[0].passRoute, TripRoute(from: "BSB", to: "MIA", fromCity: "Brasília", toCity: "Miami"), "home to the first destination")
        XCTAssertEqual(TripRoute.guess(destinations: "São Paulo").to, "GRU")
        XCTAssertEqual(TripRoute.guess(destinations: "Gramado").to, "GRA", "unknown places use their first letters")
        XCTAssertNil(TripRoute.guess(destinations: nil).to)
    }

    func testDemoTripsCarryWalletFields() async throws {
        let trips = try await DemoService().trips()
        let miami = try XCTUnwrap(trips.first { $0.id == 1 })
        XCTAssertEqual(miami.route?.from, "BSB")
        XCTAssertEqual(miami.route?.to, "MIA", "the first flight's airports")
        XCTAssertNotNil(miami.bookedCount)
        XCTAssertNotNil(miami.todoOpen)
        XCTAssertFalse(miami.members?.isEmpty ?? true)
        let rio = try XCTUnwrap(trips.first { $0.id == 8 })
        XCTAssertEqual(rio.members?.first, "Maria", "owner first")
        XCTAssertEqual(rio.passRoute.to, "GIG")
    }

    func testSharingRequests() async throws {
        let (api, _) = mocked()
        let code = #"{"code":{"code":"LX7K4P9Q","link":"https://travel.example.com/j/LX7K4P9Q","role":"editor","created_at":"x","expires_at":"2026-12-21T10:00:00Z"}}"#
        MockURL.reply(201, code)
        let c = try await api.newShareCode(trip: 3, role: .editor)
        XCTAssertEqual(c.role, .editor)
        XCTAssertEqual(MockURL.last?.httpMethod, "POST")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/share")
        XCTAssertEqual(MockURL.lastBody, ["role": "editor"])

        MockURL.reply(200, #"{"code":null}"#)
        let none = try await api.shareCode(trip: 3)
        XCTAssertNil(none)

        MockURL.reply(201, #"{"invite":{"id":9,"email":"bruno@example.com","name":"Bruno","role":"viewer"},"invites":[{"id":9,"email":"bruno@example.com","name":"Bruno","role":"viewer"}]}"#)
        let sent = try await api.inviteMember(trip: 3, email: "bruno@example.com", role: .viewer)
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/members")

        MockURL.reply(200, #"{"trip_id":3,"role":"viewer","joined":true}"#)
        let joined = try await api.join(code: "lx7k-4p9q")
        XCTAssertEqual(joined.tripId, 3)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/join")
        XCTAssertEqual(MockURL.lastBody, ["code": "LX7K4P9Q"])

        MockURL.reply(404, #"{"error":"That code is wrong or has expired. Ask for a new one."}"#)
        do { _ = try await api.joinPreview(code: "AAAA-BBBB"); XCTFail("wrong code should throw") }
        catch let e as APIError { XCTAssertEqual(e.status, 404) }
        XCTAssertEqual(MockURL.last?.url?.path, "/api/join/AAAABBBB")
    }

    func testTripPhotoRequests() async throws {
        let (api, _) = mocked()
        MockURL.reply(200, #"{"query":"South Beach","options":[{"file":"File:South Beach.jpg","title":"South Beach","artist":"Jane Doe","license":"CC BY-SA 4.0","page":"https://commons.wikimedia.org/wiki/File:South_Beach.jpg","preview":"https://upload.wikimedia.org/x/500px-South_Beach.jpg","width":4000,"height":2600}]}"#)
        let o = try await api.headerOptions(trip: 3, query: "South Beach")
        XCTAssertEqual(o.query, "South Beach")
        XCTAssertEqual(o.options.first?.id, "File:South Beach.jpg")
        XCTAssertEqual(o.options.first?.width, 4000)
        XCTAssertEqual(MockURL.last?.httpMethod, "GET")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/header")
        XCTAssertEqual(MockURL.last?.url?.query, "q=South%20Beach")

        _ = try await api.headerOptions(trip: 3, query: "  ")
        XCTAssertNil(MockURL.last?.url?.query, "no words: the server searches the trip's place")

        let trip = #"{"trip":{"id":3,"title":"Miami","header_mode":"picked","cover":{"display":"/headers/3?v=2"},"header_credit":{"file":"File:South Beach.jpg","artist":"Jane Doe","license":"CC BY-SA 4.0","page":"https://commons.wikimedia.org/wiki/File:South_Beach.jpg","source":"Wikimedia Commons"}},"members":[],"items":[],"photos":[],"travellers":[],"tasks":[]}"#
        MockURL.reply(200, trip)
        try await api.setHeader(trip: 3, file: "File:South Beach.jpg")
        XCTAssertEqual(MockURL.last?.httpMethod, "PUT")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/header")
        XCTAssertEqual(MockURL.lastBody, ["file": "File:South Beach.jpg"])

        MockURL.reply(200, trip)
        try await api.autoHeader(trip: 3)
        XCTAssertEqual(MockURL.lastBody, ["auto": true])

        let full = try Coders.decoder.decode(TripFull.self, from: Data(trip.utf8))
        XCTAssertEqual(full.trip.headerMode, "picked")
        XCTAssertFalse(full.trip.headerIsAutomatic)
        XCTAssertEqual(full.trip.headerCredit?.line, "Photo: Jane Doe · CC BY-SA 4.0 · Wikimedia Commons")
        // Older servers send neither: the cover is automatic.
        XCTAssertTrue(try fixture().trip.headerIsAutomatic)
    }

    func testDemoTripPhoto() async throws {
        let demo = DemoService()
        var t = try await demo.trip(1).trip
        XCTAssertEqual(t.headerMode, "auto")
        XCTAssertEqual(t.headerCredit?.artist, "Katie Rommel-Esham")

        let all = try await demo.headerOptions(trip: 1, query: "")
        XCTAssertEqual(all.query, "Miami & Orlando")
        XCTAssertEqual(all.options.count, 3)
        let lisbon = try await demo.headerOptions(trip: 1, query: "tram")
        XCTAssertEqual(lisbon.options.map(\.title), ["Le tram 28, Lisbon"])

        try await demo.setHeader(trip: 1, file: lisbon.options[0].file)
        t = try await demo.trip(1).trip
        XCTAssertEqual(t.headerMode, "picked")
        XCTAssertEqual(t.cover?.display, "asset:cover-lisbon")
        XCTAssertEqual(t.headerCredit?.line, "Photo: Yvesdebxl · CC BY-SA 4.0 · Wikimedia Commons")
        let summary = try await demo.trips().first { $0.id == 1 }
        XCTAssertEqual(summary?.cover?.display, "asset:cover-lisbon")

        try await demo.updateTrip(1, ["cover_photo_id": 801])
        t = try await demo.trip(1).trip
        XCTAssertEqual(t.headerMode, "photo")
        XCTAssertEqual(t.coverPhotoId, 801)
        XCTAssertNil(t.headerCredit, "the family's own photo needs no credit")

        try await demo.autoHeader(trip: 1)
        t = try await demo.trip(1).trip
        XCTAssertTrue(t.headerIsAutomatic)
        XCTAssertNil(t.coverPhotoId)
        XCTAssertEqual(t.cover?.display, "asset:cover-orlando")
    }

    func testDemoViewerRules() async throws {
        let demo = DemoService()
        let rio = try await demo.trip(8)
        XCTAssertEqual(rio.trip.role, .viewer)
        // A viewer's new item is private; ticking a shared item works, editing it doesn't.
        let tasks = try await demo.addTask(trip: 8, ["title": "Snorkel", "list": "packing"])
        XCTAssertEqual(tasks.last?.isPrivate, true)
        _ = try await demo.updateTask(91, ["done": true])
        do { _ = try await demo.updateTask(91, ["title": "Renamed"]); XCTFail("viewer can't rename a shared item") }
        catch let e as APIError { XCTAssertEqual(e.status, 403) }
        do { _ = try await demo.deleteShopping(96); XCTFail("viewer can't delete a shared item") }
        catch let e as APIError { XCTAssertEqual(e.status, 403) }
        let shop = try await demo.deleteShopping(98)
        XCTAssertFalse(shop.contains { $0.id == 98 })
        // On the family trip Alex is the owner: the invite code and email invites.
        let code = try await demo.newShareCode(trip: 1, role: .editor)
        XCTAssertEqual(code.role, .editor)
        let preview = try await demo.joinPreview(code: ShareCodes.display(code.code))
        XCTAssertEqual(preview.memberRole, .owner)
        do { _ = try await demo.inviteMember(trip: 1, email: "someone@example.org", role: .viewer); XCTFail("no account") }
        catch let e as APIError { XCTAssertEqual(e.status, 404) }
        let pending = try await demo.pendingInvites()
        let r = try await demo.acceptInvite(pending[0].id)
        let all = try await demo.trips()
        XCTAssertTrue(all.contains { $0.id == r.tripId && $0.role == .editor })
    }

    func mocked() -> (LiveService, URLSession) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        let session = URLSession(configuration: config)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return (LiveService(server: URL(string: "https://travel.example.com")!, token: "demo-token", cache: OfflineCache(directory: dir), session: session), session)
    }

    // MARK: Trip notifications (pushed)

    func testPushRequests() async throws {
        let (api, _) = mocked()
        MockURL.reply(200, #"{"prefs":{"countdown":true,"joins":false,"changes":true,"travelDay":true},"devices":[],"enabled":true}"#)
        let s = try await api.pushSettings()
        XCTAssertEqual(MockURL.last?.url?.path, "/api/notifications/push")
        XCTAssertEqual(s.prefs, PushPrefs(joins: false))
        XCTAssertEqual(s.enabled, true)

        _ = try await api.savePush(PushPrefs(travelDay: false))
        XCTAssertEqual(MockURL.last?.httpMethod, "PUT")
        XCTAssertEqual(MockURL.lastBody, ["prefs": ["countdown": true, "joins": true, "changes": true, "travelDay": false]])

        MockURL.reply(201, #"{"registered":true}"#)
        try await api.registerPush(token: "ab12", sandbox: true, timeZone: "America/Sao_Paulo")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/notifications/apns")
        XCTAssertEqual(MockURL.lastBody?.object?["env"], "sandbox")
        XCTAssertEqual(MockURL.lastBody?.object?["tz"], "America/Sao_Paulo")
        XCTAssertEqual(MockURL.lastBody?.object?["token"], "ab12")
    }

    func testPushTapOpensTheTrip() {
        XCTAssertEqual(PushRoute(userInfo: ["type": "changes", "trip_id": 7]), .trip(7))
        XCTAssertEqual(PushRoute(userInfo: ["type": "countdown", "trip_id": NSNumber(value: 3)]), .trip(3))
        XCTAssertEqual(PushRoute(userInfo: ["tripId": 5, "itemId": 9]), .trip(5))
        XCTAssertEqual(PushRoute(userInfo: ["type": "invited", "trip_id": 4]), .invites)
        XCTAssertNil(PushRoute(userInfo: ["type": "test"]))
        // Pushes the server kept in the inbox open their details; invites still go to the invites.
        XCTAssertEqual(PushRoute(userInfo: ["type": "changes", "trip_id": 7, "inbox_id": 41]), .inbox(41))
        XCTAssertEqual(PushRoute(userInfo: ["type": "test", "inbox_id": "9"]), .inbox(9))
        XCTAssertEqual(PushRoute(userInfo: ["type": "invited", "trip_id": 4, "inbox_id": 3]), .invites)
        XCTAssertEqual(PushToken.hex(Data([0x00, 0xab, 0x10])), "00ab10")
    }

    func testInboxDecodesTheServersList() throws {
        let json = #"""
        {"items":[{"id":5,"type":"proactive","title":"Rain on Saturday","body":"Swap the park","trip_id":2,"trip_title":"NY","section":"days","arg":"2027-03-13",
          "data":{"card_id":"c_1","kind":"weather"},"created_at":"2026-12-18T20:41:00.123Z","expires_at":"2026-12-25T20:41:00.123Z","read":false},
         {"id":4,"type":"joined","title":"Ana joined","body":"","trip_id":null,"trip_title":null,"section":null,"arg":null,"data":{},
          "created_at":"2026-12-17T10:00:00.000Z","expires_at":"2026-12-24T10:00:00.000Z","read":true}],"unread":1,"keep_days":7}
        """#
        let list = try Coders.decoder.decode(InboxList.self, from: Data(json.utf8))
        XCTAssertEqual(list.unread, 1); XCTAssertEqual(list.keepDays, 7)
        XCTAssertEqual(list.items[0].kind, "weather"); XCTAssertEqual(list.items[0].tripId, 2); XCTAssertEqual(list.items[0].section, "days")
        XCTAssertNotNil(list.items[0].created); XCTAssertNil(list.items[1].tripId)
        XCTAssertEqual(list.items[0].expires!.timeIntervalSince(list.items[0].created!), 7 * 86400, accuracy: 1)
    }

    func testDemoInboxReadsAndDeletes() async throws {
        let demo = DemoService()
        let list = try await demo.inbox()
        XCTAssertEqual(list.unread, 2)
        let first = try XCTUnwrap(list.items.first)
        let left = try await demo.readInbox(first.id)
        XCTAssertEqual(left, 1)
        let item = try await demo.inboxItem(first.id)
        XCTAssertTrue(item.read)
        _ = try await demo.deleteInbox(first.id)
        do { _ = try await demo.inboxItem(first.id); XCTFail("deleted") } catch let e as APIError { XCTAssertEqual(e.status, 404) }
        let all = try await demo.readAllInbox()
        XCTAssertEqual(all.unread, 0); XCTAssertEqual(all.items.count, 2)
    }

    func testDemoKeepsPushSwitches() async throws {
        let demo = DemoService()
        let before = try await demo.pushSettings().prefs
        XCTAssertEqual(before, PushPrefs())
        _ = try await demo.savePush(PushPrefs(changes: false))
        let after = try await demo.pushSettings().prefs
        XCTAssertFalse(after.changes)
    }

    func testPercentRoundsTheSameEverywhere() {
        XCTAssertEqual(Fmt.percent(42_505.0 / 54_000), "79%")
        XCTAssertEqual(Fmt.percent(0), "0%")
        XCTAssertEqual(Fmt.percent(1.234), "123%")
    }

    // MARK: AI Concierge

    func testDecodesConciergeGoal() throws {
        struct Fixture: Decodable { let goal: Goal; let shopping: [ShopItem]; let tasks: [TripTask]; let shopLists: [ShopList] }
        let url = Bundle.module.url(forResource: "Fixtures/goal", withExtension: "json")!
        let f = try Coders.decoder.decode(Fixture.self, from: Data(contentsOf: url))
        XCTAssertEqual(f.goal.kind, .shopping)
        XCTAssertEqual(f.goal.status, .ready)
        XCTAssertTrue(f.goal.byAI)
        XCTAssertEqual(f.goal.prefs.bags, 1)
        XCTAssertEqual(f.goal.totals.bagKg, 23)
        XCTAssertEqual(f.goal.places?.first?.name, "Dolphin Mall")
        XCTAssertEqual(f.goal.places?.first?.reasons.count, 3)
        XCTAssertNotNil(f.goal.guidance?.links.first)
        XCTAssertTrue(f.shopping.allSatisfy { $0.goalId == f.goal.id && $0.isSuggestion && !$0.counts })
        XCTAssertEqual(f.shopping.first?.weightKg, 0.8)
        XCTAssertTrue(f.tasks.allSatisfy { $0.ai == .pending })
    }

    func testConciergeRequests() async throws {
        let (api, _) = mocked()
        let goal = try String(contentsOf: Bundle.module.url(forResource: "Fixtures/goal", withExtension: "json")!, encoding: .utf8)
        // The fixture's goal on its own, as the server sends it.
        let data = try JSONSerialization.jsonObject(with: Data(goal.utf8)) as! [String: Any]
        let body = String(data: try JSONSerialization.data(withJSONObject: ["goal": data["goal"]!]), encoding: .utf8)!

        MockURL.reply(201, body)
        let g = try await api.addGoal(trip: 2, ["kind": "shopping", "prompt": "Outlets", "prefs": ["bags": 1]])
        XCTAssertEqual(g.id, 2)
        XCTAssertEqual(MockURL.last?.httpMethod, "POST")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/2/goals")

        MockURL.reply(202, body)
        _ = try await api.searchGoal(2, widen: true)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/goals/2/search")
        XCTAssertEqual(MockURL.lastBody, ["widen": true])

        let change = String(data: try JSONSerialization.data(withJSONObject: ["goal": data["goal"]!, "shopping": data["shopping"]!, "tasks": data["tasks"]!]), encoding: .utf8)!
        MockURL.reply(200, change)
        let c = try await api.setGoalPlace(goal: 2, place: 20, dismissed: true)
        XCTAssertEqual(c.shopping?.count, 3)
        XCTAssertEqual(MockURL.last?.httpMethod, "PATCH")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/goals/2/places/20")
        XCTAssertEqual(MockURL.lastBody, ["dismissed": true])

        MockURL.reply(201, #"{"shop_lists":[{"id":1,"trip_id":2,"name":"Lista dos avós","sort":1}]}"#)
        let lists = try await api.addShopList(trip: 2, name: "Lista dos avós")
        XCTAssertEqual(lists.first?.name, "Lista dos avós")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/2/lists")

        MockURL.reply(200, #"{"shop_lists":[],"shopping":[]}"#)
        let left = try await api.deleteShopList(1)
        XCTAssertTrue(left.shopLists.isEmpty)
        XCTAssertEqual(MockURL.last?.httpMethod, "DELETE")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/lists/1")
    }

    func testDemoConcierge() async throws {
        let demo = DemoService()
        var trip = try await demo.trip(1)
        let shopping = try XCTUnwrap(trip.goals?.first)
        XCTAssertEqual(shopping.status, .ready)
        XCTAssertEqual(shopping.totals.acceptedItems, 1)
        XCTAssertEqual(shopping.totals.pendingItems, 4)
        XCTAssertEqual(shopping.totals.weightKg, 1.6)
        XCTAssertEqual(trip.shopLists?.first?.name, "Grandma's list")

        // Accepting counts it; dismissing hides it; undo brings it back.
        let pending = try XCTUnwrap(trip.shopping?.first { $0.isSuggestion })
        do { _ = try await demo.updateShopping(pending.id, ["bought": true]); XCTFail("a suggestion can't be bought before it's accepted") } catch {}
        var list = try await demo.updateShopping(pending.id, ["ai": "accepted"])
        XCTAssertTrue(list.first { $0.id == pending.id }!.counts)
        let t = try XCTUnwrap(trip.tasks.first { $0.isSuggestion })
        let tasks = try await demo.updateTask(t.id, ["ai": "dismissed"])
        XCTAssertFalse(tasks.contains { $0.id == t.id })
        _ = try await demo.updateTask(t.id, ["ai": "pending"])
        trip = try await demo.trip(1)
        XCTAssertTrue(trip.tasks.contains { $0.id == t.id })
        XCTAssertEqual(trip.goals?.first?.totals.acceptedItems, 2)
        list = trip.shopping ?? []
        XCTAssertEqual(list.filter { $0.goalId == shopping.id && $0.ai == .accepted }.count, 2)

        // A new goal works for a moment, then shows ranked places and a to-do.
        let food = try await demo.addGoal(trip: 1, ["kind": "food", "prompt": "Kid-friendly restaurants near the hotel", "prefs": ["budget_brl": 300]])
        XCTAssertEqual(food.status, .working)
        try await Task.sleep(nanoseconds: 3_600_000_000)
        let ready = try await demo.goal(food.id)
        XCTAssertEqual(ready.status, .ready)
        XCTAssertEqual(ready.livePlaces.first?.name, "La Sandwicherie Brickell")
        XCTAssertEqual(ready.livePlaces.map(\.fit), ready.livePlaces.map(\.fit).sorted(by: >))
        XCTAssertEqual(ready.totals.pendingTasks, 1)

        // Add to day makes an idea on that day, with the place's map position.
        let place = ready.livePlaces[1]
        let done = try await demo.scheduleGoalPlace(goal: food.id, place: place.id, date: "2027-04-24", time: "12:30")
        XCTAssertEqual(done.item.kind, .food)
        XCTAssertEqual(done.item.startDate, "2027-04-24")
        XCTAssertEqual(done.item.lat, place.lat)
        XCTAssertEqual(done.goal.places?.first { $0.id == place.id }?.itemId, done.item.id)

        let gone = try await demo.deleteGoal(food.id)
        XCTAssertEqual(gone.goals.count, 1)
        XCTAssertFalse(gone.tasks?.contains { $0.goalId == food.id } ?? true)
    }


    func testFlightAlertFeedDecodes() throws {
        let json = """
        {"prefs":{"checkin":{"on":true,"hours":24},"leave":{"on":false,"hours":1.5},"changes":true,"live":true,"delay":false},
         "upcoming":[{"id":"7-checkin","item_id":7,"trip_id":2,"kind":"checkin","at":1797341400000,"title":"Your flight is near: check in","body":"LA 3540 to São Paulo takes off tomorrow at 09:30."}],
         "recent":[],"checked":1797300000000}
        """
        let feed = try Coders.decoder.decode(AlertFeed.self, from: Data(json.utf8))
        XCTAssertEqual(feed.prefs.leave, .init(on: false, hours: 1.5))
        XCTAssertFalse(feed.prefs.delay)
        XCTAssertEqual(feed.upcoming.first?.itemId, 7)
        XCTAssertEqual(feed.upcoming.first?.date, Date(timeIntervalSince1970: 1_797_341_400))
    }

    func testFlightAlertPlanShowsEachOnceAndNothingStale() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func alert(_ id: String, _ kind: String, _ offset: TimeInterval) -> FlightAlert {
            FlightAlert(id: id, itemId: 7, tripId: 2, kind: kind, at: now.addingTimeInterval(offset), title: kind, body: "")
        }
        let checkin = alert("7-checkin", "checkin", 3600), leave = alert("7-leave", "leave", -60)
        let takeoff = alert("7-takeoff", "takeoff", -600), oldChange = alert("7-change-1", "change", -3 * 3600)
        var p = AlertPlanner.plan(AlertFeed(upcoming: [checkin, leave], recent: [oldChange, takeoff]), ledger: AlertLedger(), now: now)
        XCTAssertEqual(p.schedule.map(\.id), ["7-checkin"], "a reminder still to come is scheduled on the phone")
        XCTAssertEqual(p.show.map(\.id), ["7-leave", "7-takeoff"], "due now and fresh alerts show; one 3 hours old doesn't")

        // Next check, same list: nothing shows twice, the reminder is scheduled again (its time may have moved).
        p = AlertPlanner.plan(AlertFeed(upcoming: [checkin, leave], recent: [takeoff]), ledger: p.ledger, now: now.addingTimeInterval(60))
        XCTAssertEqual(p.show, [])
        XCTAssertEqual(p.schedule.map(\.id), ["7-checkin"])

        // After its time the phone already showed the scheduled reminder, so a late server list doesn't repeat it.
        let later = now.addingTimeInterval(2 * 3600)
        p = AlertPlanner.plan(AlertFeed(upcoming: [FlightAlert(id: "7-checkin", itemId: 7, tripId: 2, kind: "checkin", at: later, title: "", body: "")]), ledger: p.ledger, now: later)
        XCTAssertEqual(p.show, [])
        XCTAssertEqual(p.schedule, [])
    }
}

/// Answers every request with the canned reply and remembers the last request (no network).
final class MockURL: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var status = 200
    nonisolated(unsafe) private static var body = Data()
    nonisolated(unsafe) private static var _last: URLRequest?
    nonisolated(unsafe) private static var _lastBody: Data?
    nonisolated(unsafe) private static var queued: [(Int, Data)] = []
    /// No connection: every request fails.
    nonisolated(unsafe) private static var _fail = false
    static var fail: Bool { get { lock.lock(); defer { lock.unlock() }; return _fail } set { lock.lock(); _fail = newValue; lock.unlock() } }

    static func reply(_ code: Int, _ json: String) { lock.lock(); status = code; body = Data(json.utf8); queued = []; lock.unlock() }
    /// Answers the next request with this one, before the canned reply (call after `reply`).
    static func queue(_ code: Int, _ json: String) { lock.lock(); queued.append((code, Data(json.utf8))); lock.unlock() }
    static var last: URLRequest? { lock.lock(); defer { lock.unlock() }; return _last }
    static var lastBody: JSON? { lock.lock(); defer { lock.unlock() }; return _lastBody.flatMap { try? JSONDecoder().decode(JSON.self, from: $0) } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        if Self.fail { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return }
        // URLSession hands the body over as a stream.
        var sent = request.httpBody
        if sent == nil, let stream = request.httpBodyStream {
            var d = Data(); var buf = [UInt8](repeating: 0, count: 4096)
            stream.open(); defer { stream.close() }
            while stream.hasBytesAvailable { let n = stream.read(&buf, maxLength: buf.count); if n <= 0 { break }; d.append(buf, count: n) }
            sent = d
        }
        Self.lock.lock()
        Self._last = request; Self._lastBody = sent
        let (code, data) = Self.queued.isEmpty ? (Self.status, Self.body) : Self.queued.removeFirst()
        Self.lock.unlock()
        let res = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: res, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}


}
