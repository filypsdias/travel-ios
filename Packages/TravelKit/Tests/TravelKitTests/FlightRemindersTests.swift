import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

final class FlightRemindersTests: XCTestCase {
    /// 2 May 2027, 21:40 in São Paulo.
    static let dep = 1_809_304_800_000.0
    static func reply(set: String = "null", airline: String = #"{"name":"TAP Air Portugal","url":"https://www.flytap.com/check-in","opens":24}"#, checkedIn: Bool = false) -> String {
        """
        {"reminders":{"item_id":5,"trip_id":2,"flight_number":"TP 82","from":{"code":"GRU","city":"São Paulo"},"to":{"code":"LIS","city":"Lisbon"},"terminal":"3","departs":\(Int(dep)),"timezone":"America/Sao_Paulo",
        "cancelled":false,"departed":false,"airline":\(airline),"checkin_open":false,"set":\(set),"checked_in":\(checkedIn),"usual_buffer":120,"alerts":[{"kind":"checkin","at":\(Int(dep - 86_400_000)),"passed":false}],"reachable":true}}
        """
    }
    func live() -> LiveService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return LiveService(server: URL(string: "https://travel.example.com")!, token: "demo-token", cache: OfflineCache(directory: dir), session: URLSession(configuration: config))
    }

    func testTimesAreTheAirports() async throws {
        MockURL.reply(200, Self.reply(set: #"{"checkin":true,"leave":true,"travel_min":50,"buffer_min":120}"#))
        let r = try await live().flightReminders(item: 5)
        let dep = try XCTUnwrap(r.takesOff), plan = try XCTUnwrap(r.plan)
        let at = r.clock(dep)
        XCTAssertEqual(r.route, "GRU → LIS"); XCTAssertEqual(r.city, "São Paulo"); XCTAssertEqual(r.airportSearch, "São Paulo GRU airport")
        XCTAssertEqual(dep.timeIntervalSince(plan.leave), 170 * 60); XCTAssertEqual(dep.timeIntervalSince(plan.there), 120 * 60)
        XCTAssertEqual(r.checkinOpens, dep.addingTimeInterval(-86_400)); XCTAssertEqual(r.alerts.first?.date, r.checkinOpens)
        XCTAssertEqual(r.when(dep, now: dep.addingTimeInterval(-60)), .today(at))
        XCTAssertEqual(r.when(dep, now: dep.addingTimeInterval(-86_400)), .tomorrow(at))
        XCTAssertEqual(r.when(dep, now: dep.addingTimeInterval(-5 * 86_400)), .day(r.day(dep), at))
    }

    func testUnknownAirlineClaimsNothing() throws {
        struct Box: Codable { var reminders: FlightReminders }
        var r = try Coders.decoder.decode(Box.self, from: Data(Self.reply(airline: #"{"name":null,"url":null,"opens":null}"#).utf8)).reminders
        XCTAssertNil(r.checkinOpens); XCTAssertNil(r.plan); XCTAssertNil(r.set)
        r.from = nil
        XCTAssertEqual(r.city, "Sao Paulo"); XCTAssertNil(r.route); XCTAssertEqual(r.airportSearch, "airport")
    }

    func testTheForm() throws {
        struct Box: Codable { var reminders: FlightReminders }
        var r = try Coders.decoder.decode(Box.self, from: Data(Self.reply().utf8)).reminders
        var d = ReminderDraft(r)
        XCTAssertEqual(d.buffer, 120); XCTAssertTrue(d.checkin && d.leave); XCTAssertTrue(d.wrong, "How long the way takes isn't guessed")
        d.travel = "4"; XCTAssertTrue(d.wrong)
        d.travel = "7 20 min"; XCTAssertEqual(d.travel, "720"); XCTAssertEqual(d.minutes, 720)
        d.travel = "721"; XCTAssertTrue(d.wrong)
        d.travel = "50"; XCTAssertFalse(d.wrong); XCTAssertEqual(d.total, 170)
        XCTAssertEqual(d.body, ["checkin": true, "leave": true, "travel_min": 50, "buffer_min": 120])
        d.travel = ""; d.leave = false
        XCTAssertFalse(d.wrong); XCTAssertEqual(d.body, ["checkin": true, "leave": false], "What was saved before stays")
        r.checkedIn = true
        XCTAssertFalse(ReminderDraft(r).checkin)
        r.set = .init(checkin: true, leave: false, travelMin: 35, bufferMin: 75)
        XCTAssertTrue(ReminderDraft(r).choices.contains(75)); XCTAssertEqual(ReminderDraft(r).travel, "35")
    }

    func testSaving() async throws {
        MockURL.reply(200, Self.reply(checkedIn: true))
        _ = try await live().saveFlightReminders(item: 5, ["checkin": true, "leave": false])
        XCTAssertEqual(MockURL.last?.httpMethod, "PUT"); XCTAssertEqual(MockURL.last?.url?.path, "/api/items/5/reminders"); XCTAssertEqual(MockURL.lastBody?["checkin"], true)
        let r = try await live().flightCheckedIn(item: 5, true)
        XCTAssertTrue(r.checkedIn); XCTAssertEqual(MockURL.last?.httpMethod, "POST"); XCTAssertEqual(MockURL.lastBody, ["done": true])
    }

    func testFlightsAhead() {
        let now = ISO8601DateFormatter().date(from: "2027-05-02T01:00:00Z")!  // still 1 May in São Paulo
        func f(_ id: Int, _ d: String?, _ s: ItemStatus = .booked, kind: ItemKind = .flight, tz: String? = "America/Sao_Paulo") -> Item { var i = Item(id: id, kind: kind, status: s, title: "F", startDate: d); i.startTz = tz; return i }
        let all = [f(1, "2027-05-20"), f(2, "2027-05-01"), f(3, "2027-04-30"), f(4, "2027-05-02", .cancelled), f(5, nil), f(6, "2027-05-02", kind: .hotel), f(7, "2027-05-01", tz: "Europe/Lisbon")]
        XCTAssertEqual(FlightReminders.ahead(all, now: now).map(\.id), [2, 1], "Yesterday in Lisbon is over there")
        XCTAssertEqual(FlightReminders.ahead(all, days: 3, now: now).map(\.id), [2])
    }

    func testDemo() async throws {
        let s = DemoService(today: ISO8601DateFormatter().date(from: "2027-03-01T12:00:00Z")!)
        var r = try await s.flightReminders(item: 1)
        XCTAssertEqual(r.takesOff.map(r.clock), "08:15"); XCTAssertEqual(r.alerts.map(\.kind), ["checkin", "leave"]); XCTAssertNil(r.set)
        r = try await s.saveFlightReminders(item: 1, ["checkin": true, "leave": true, "travel_min": 40, "buffer_min": 120])
        XCTAssertEqual(r.plan.map { r.clock($0.leave) }, "05:35"); XCTAssertEqual(r.alerts.last.map { r.clock($0.date) }, "05:35")
        r = try await s.flightCheckedIn(item: 1, true)
        XCTAssertEqual(r.alerts.map(\.kind), ["leave"])
        r = try await s.saveFlightReminders(item: 1, ["checkin": false, "leave": false])
        XCTAssertEqual(r.alerts, []); XCTAssertEqual(r.set?.travelMin, 40, "Kept for when it's turned on again")
    }
}
