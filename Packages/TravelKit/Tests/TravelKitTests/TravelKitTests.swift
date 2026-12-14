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

    // MARK: account export, delete and password reset

    func testDecodesDeleteAccountResult() throws {
        let r = try Coders.decoder.decode(DeleteAccountResult.self, from: Data(#"{"ok":true,"deleted_trips":2,"transferred_trips":1}"#.utf8))
        XCTAssertEqual(r, DeleteAccountResult(ok: true, deletedTrips: 2, transferredTrips: 1))
        let pair = try Coders.decoder.decode(PairResult.self, from: Data(#"{"token":"t0k","user":{"id":7,"email":"sam@example.com","name":"Sam","has_password":false}}"#.utf8))
        XCTAssertEqual(pair.user.hasPassword, false)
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
        try await LiveService.forgotPassword(server: api.server, email: "sam@example.com", session: session)
        req = try XCTUnwrap(MockURL.last)
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.url?.path, "/auth/forgot")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Trips-CSRF"), "1")
        XCTAssertNil(req.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(MockURL.lastBody, ["email": "sam@example.com"])

        MockURL.reply(200, #"{"token":"new-token","user":{"id":7,"email":"sam@example.com","name":"Sam"}}"#)
        let signedIn = try await api.resetPassword(token: "reset-123", password: "a-new-long-password", deviceName: "Test iPhone")
        XCTAssertEqual(signedIn.token, "new-token")
        req = try XCTUnwrap(MockURL.last)
        XCTAssertEqual(req.url?.path, "/auth/reset")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Trips-CSRF"), "1")
        XCTAssertEqual(MockURL.lastBody, ["token": "reset-123", "password": "a-new-long-password", "device": true, "device_name": "Test iPhone"])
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

    func mocked() -> (LiveService, URLSession) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        let session = URLSession(configuration: config)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return (LiveService(server: URL(string: "https://travel.example.com")!, token: "demo-token", cache: OfflineCache(directory: dir), session: session), session)
    }

    func testPercentRoundsTheSameEverywhere() {
        XCTAssertEqual(Fmt.percent(42_505.0 / 54_000), "79%")
        XCTAssertEqual(Fmt.percent(0), "0%")
        XCTAssertEqual(Fmt.percent(1.234), "123%")
    }
}

/// Answers every request with the canned reply and remembers the last request (no network).
final class MockURL: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var status = 200
    nonisolated(unsafe) private static var body = Data()
    nonisolated(unsafe) private static var _last: URLRequest?
    nonisolated(unsafe) private static var _lastBody: Data?

    static func reply(_ code: Int, _ json: String) { lock.lock(); status = code; body = Data(json.utf8); lock.unlock() }
    static var last: URLRequest? { lock.lock(); defer { lock.unlock() }; return _last }
    static var lastBody: JSON? { lock.lock(); defer { lock.unlock() }; return _lastBody.flatMap { try? JSONDecoder().decode(JSON.self, from: $0) } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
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
        let (code, data) = (Self.status, Self.body)
        Self.lock.unlock()
        let res = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: res, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}

}
