import XCTest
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
        XCTAssertEqual(Fmt.money(4629.64), "R$ 4.629,64")
        XCTAssertEqual(Fmt.money(12, "USD"), "US$12.00")
        XCTAssertEqual(Fmt.range("2027-04-22", "2027-05-02"), "22 Apr – 2 May")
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
        let json = #"{"reply":"Here you go","chips":["Looks good"],"draft":{"title":"NYC","destination":"New York","start_date":"2027-05-10","end_date":"2027-05-13","travelers":3,"kids":"a toddler","budget_brl":8000,"pace":"relaxed","interests":["parks"],"days":[{"date":"2027-05-10","title":"Park day","places":[{"name":"Central Park Zoo","kind":"activity","area":"Central Park","time":"09:30","duration_min":120.0,"why":"Easy","est_cost_brl":290}]}]},"provider":"builtin"}"#
        let r = try Coders.decoder.decode(PlanReply.self, from: Data(json.utf8))
        let d = try XCTUnwrap(r.draft)
        XCTAssertEqual(d.travelers, 3)
        XCTAssertEqual(d.budgetBrl, 8000)
        XCTAssertEqual(d.days[0].places[0].durationMin, 120)
        XCTAssertEqual(d.estimatedTotal, 290)
        // sent back to the server in snake_case
        XCTAssertEqual(d.json["start_date"]?.string, "2027-05-10")
        XCTAssertEqual(d.json["days"].flatMap { if case .array(let a) = $0 { a.first } else { nil } }?["places"].flatMap { if case .array(let a) = $0 { a.first } else { nil } }?["est_cost_brl"]?.number, 290)
        // missing fields don't break decoding
        let thin = try Coders.decoder.decode(PlanDraft.self, from: Data(#"{"destination":"Lisbon","days":[{"places":[{"name":"Belém"}]}]}"#.utf8))
        XCTAssertEqual(thin.placeCount, 1)
        XCTAssertNil(thin.travelers)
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
}
