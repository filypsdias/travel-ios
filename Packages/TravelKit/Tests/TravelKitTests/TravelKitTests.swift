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
}
