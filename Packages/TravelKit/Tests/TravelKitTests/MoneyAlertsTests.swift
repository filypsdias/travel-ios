import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

final class MoneyAlertsTests: XCTestCase {
    static func reply(state: String = "during", over: Double = 80, prefs: String = #"{"pace":true,"rate":true,"settle":true,"threshold":2,"hour":18}"#, mine: String = "[]") -> String {
        """
        {"money":{"currency":"BRL","today":"2027-05-02","timezone":"America/Sao_Paulo","state":"\(state)","days":4,"target":250,"over":\(over),"used_up":false,"budget":5000,"spent":3330,"spent_today":330,
        "by_category":[{"id":"food","spent":180},{"id":"transport","spent":150}],"expenses_today":2,"dollars":true,"debts":{"on":true,"mine":\(mine),"transfers":[{"from":"Maria","to":"Alex","amount":120}]},"prefs":\(prefs),"reachable":true}}
        """
    }
    func live() -> LiveService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return LiveService(server: URL(string: "https://travel.example.com")!, token: "demo-token", cache: OfflineCache(directory: dir), session: URLSession(configuration: config))
    }

    func testReadingIt() async throws {
        MockURL.reply(200, Self.reply(mine: #"[{"name":"Maria","amount":120,"owe":false}]"#))
        let m = try await live().moneyAlerts(trip: 3)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/money-alerts")
        XCTAssertEqual(m.byCategory.map(\.id), ["food", "transport"]); XCTAssertEqual(m.spentToday, 330); XCTAssertEqual(m.leftToday, 0)
        XCTAssertEqual(m.debts.mine.first, .init(name: "Maria", amount: 120, owe: false)); XCTAssertEqual(m.prefs, .init())
        MockURL.reply(200, #"{"rate":{"state":"fresh","rate":5.42,"quoted":"2027-05-02","previous":5.28,"previous_quoted":"2027-04-30","change":2.65}}"#)
        let r = try await live().moneyRate(trip: 3)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/money-alerts/rate"); XCTAssertEqual(r.previousQuoted, "2027-04-30")
        MockURL.reply(200, #"{"rate":{"state":"unavailable","rate":null,"quoted":null,"previous":null,"previous_quoted":null,"change":null}}"#)
        let none = try await live().moneyRate(trip: 3)
        XCTAssertFalse(none.moved(1)); XCTAssertNil(none.rate)
    }

    func testOnlyWhatNeedsALook() async throws {
        let up = MoneyRate(state: "fresh", rate: 5.42, change: 2.65)
        func read(_ json: String) async throws -> MoneyAlerts { MockURL.reply(200, json); return try await live().moneyAlerts(trip: 3) }
        var m = try await read(Self.reply())
        XCTAssertEqual(m.now(up), [.pace, .rate]); XCTAssertEqual(m.now(nil), [.pace])
        XCTAssertEqual(m.now(MoneyRate(state: "fresh", change: -2)), [.pace, .rate], "A fall counts too")
        XCTAssertEqual(m.now(MoneyRate(state: "fresh", change: 1.9)), [.pace]); XCTAssertEqual(m.now(MoneyRate(state: "stale", change: 8)), [.pace], "An old quote says nothing")
        m.prefs.pace = false; m.prefs.rate = false
        XCTAssertEqual(m.now(up), [])
        m = try await read(Self.reply(over: 0))
        XCTAssertEqual(m.now(nil), [])
        m = try await read(Self.reply(state: "ended", over: 0, mine: #"[{"name":"Alex","amount":120,"owe":true}]"#))
        XCTAssertEqual(m.now(up), [.settle], "The dollar no longer matters")
        m.debts.mine = []
        XCTAssertEqual(m.now(up), [], "Somebody else's balance isn't this person's")
    }

    func testNearTheTrip() {
        func near(_ today: String) -> Bool { MoneyAlerts.near(start: "2027-05-01", end: "2027-05-10", today: today) }
        XCTAssertTrue(near("2027-01-31")); XCTAssertFalse(near("2027-01-30")); XCTAssertTrue(near("2027-05-24")); XCTAssertFalse(near("2027-05-25"))
        XCTAssertFalse(MoneyAlerts.near(start: nil, end: "2027-05-10"))
    }

    func testSaving() async throws {
        MockURL.reply(200, #"{"prefs":{"pace":true,"rate":false,"settle":true,"threshold":5,"hour":9}}"#)
        var p = MoneyAlerts.Prefs()
        p[.rate].toggle(); p.threshold = 5; p.hour = 9
        XCTAssertEqual(p.clock, "09:00"); XCTAssertTrue(p[.pace] && p[.settle])
        let saved = try await live().saveMoneyAlerts(p.body)
        XCTAssertEqual(saved, p); XCTAssertEqual(MockURL.last?.httpMethod, "PUT"); XCTAssertEqual(MockURL.last?.url?.path, "/api/me/money-alerts")
        XCTAssertEqual(MockURL.lastBody, ["pace": true, "rate": false, "settle": true, "threshold": 5, "hour": 9])
    }

    func testDemo() async throws {
        let s = DemoService(today: ISO8601DateFormatter().date(from: "2027-03-01T12:00:00Z")!)
        var m = try await s.moneyAlerts(trip: 1)
        XCTAssertEqual(m.state, "before"); XCTAssertEqual(m.budget, 54_000); XCTAssertTrue(m.dollars); XCTAssertEqual(m.over, 0)
        XCTAssertEqual(try XCTUnwrap(m.target) * Double(try XCTUnwrap(m.days)), 11_495, accuracy: 0.1)
        let r = try await s.moneyRate(trip: 1)
        XCTAssertEqual(m.now(r), [], "Nothing to say on an ordinary day")
        let over = DemoService(moneyAlerts: true)
        _ = try await over.saveMoneyAlerts(["rate": false])
        m = try await over.moneyAlerts(trip: 1)
        XCTAssertEqual(m.spentToday - (m.target ?? 0), m.over); XCTAssertEqual(m.byCategory.reduce(0) { $0 + $1.spent }, m.spentToday)
        let jump = try await over.moneyRate(trip: 1)
        XCTAssertTrue(jump.moved(2)); XCTAssertEqual(m.now(jump), [.pace], "The dollar was muted")
    }
}
