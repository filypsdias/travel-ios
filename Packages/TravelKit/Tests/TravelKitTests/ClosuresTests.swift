import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

final class ClosuresTests: XCTestCase {
    static let read = """
    {"closures":{"state":"ok","today":"2027-04-01","plans":3,"with_hours":1,"warnings":[
      {"item_id":4,"title":"Museum","date":"2027-04-23","from":"10:00","to":"12:00","reason":"closed","hours":[],"holiday":null,"website":"https://museum.example","checked_at":"2027-04-01T08:00:00.000Z","booked":false,"suggestions":[{"date":"2027-04-24","from":"10:00","to":"12:00"}],"dismissed":false},
      {"item_id":7,"title":"Zoo","date":"2027-04-25","from":null,"to":null,"reason":"holiday","holiday":"Liberation Day","website":null,"checked_at":"2027-04-01T08:00:00.000Z","booked":true,"suggestions":[],"dismissed":true}],
     "holidays":[{"date":"2027-04-25","name":"Liberation Day"}],"no_list":["AE"],"unknown_days":2,"checked_at":"2027-04-01T08:00:00.000Z","checking":true}}
    """

    func live() -> LiveService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return LiveService(server: URL(string: "https://travel.example.com")!, token: "demo-token", cache: OfflineCache(directory: dir), session: URLSession(configuration: config))
    }

    func testReadingIt() async throws {
        MockURL.reply(200, Self.read)
        let c = try await live().closures(trip: 3)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/closures")
        XCTAssertEqual(c.open.map(\.itemId), [4]); XCTAssertEqual(c.hidden.map(\.itemId), [7])
        XCTAssertEqual(c.open[0].suggestions, [PlanTime(date: "2027-04-24", from: "10:00", to: "12:00")]); XCTAssertFalse(c.open[0].maybe); XCTAssertTrue(c.hidden[0].maybe)
        XCTAssertEqual(c.noList, ["AE"]); XCTAssertEqual(c.unknownDays, 2); XCTAssertEqual(c.checking, true); XCTAssertTrue(c.speaks)
        XCTAssertEqual(c.days(start: "2027-03-30", end: "2027-04-03"), ["2027-04-01", "2027-04-02", "2027-04-03"], "Only days still to come")
        MockURL.reply(200, #"{"closures":{"state":"over"}}"#)
        let over = try await live().closures(trip: 3)
        XCTAssertFalse(over.speaks); XCTAssertEqual(over.open, [])
    }

    func testWhenItShows() {
        XCTAssertTrue(Closures.near(start: "2027-04-22", end: "2027-05-02", today: "2026-12-23"))
        XCTAssertFalse(Closures.near(start: "2027-04-22", end: "2027-05-02", today: "2026-04-01"), "More than a year ahead")
        XCTAssertTrue(Closures.near(start: "2027-04-22", end: "2027-05-02", today: "2027-05-03")); XCTAssertFalse(Closures.near(start: "2027-04-22", end: "2027-05-02", today: "2027-05-04"))
        XCTAssertFalse(Closures.near(start: nil, end: nil))
        XCTAssertFalse(Closures(state: "ok").speaks)
    }

    func testMovingIt() async throws {
        let w = PlanTime(date: "2027-04-23", from: "10:00", to: "12:00")
        MockURL.reply(200, #"{"moved":true,"undo":{"item_id":4,"date":"2027-04-23","from":"10:00","to":"12:00","was":{"date":"2027-04-24","from":"14:00","to":null}}}"#)
        let r = try await live().moveForClosure(trip: 3, ClosureMove(itemId: 4, to: PlanTime(date: "2027-04-24", from: "14:00"), was: w), undo: false)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/closures/move"); XCTAssertEqual(MockURL.last?.httpMethod, "POST")
        var sent = try XCTUnwrap(MockURL.lastBody)
        XCTAssertEqual(sent["item_id"]?.number, 4); XCTAssertEqual(sent["to"], .null); XCTAssertEqual(sent["was"]?["from"]?.string, "10:00"); XCTAssertNil(sent["undo"])
        let undo = try XCTUnwrap(r.undo)
        MockURL.reply(200, #"{"moved":false,"reason":"clash","hours":null,"clash":{"title":"Lunch","from":"12:30","booked":false},"options":[{"date":"2027-04-25","from":null,"to":null}]}"#)
        let no = try await live().moveForClosure(trip: 3, undo, undo: true)
        sent = try XCTUnwrap(MockURL.lastBody)
        XCTAssertEqual(sent["undo"], .bool(true)); XCTAssertEqual(sent["was"]?["date"]?.string, "2027-04-24"); XCTAssertEqual(sent["was"]?["to"], .null)
        XCTAssertFalse(no.moved); XCTAssertEqual(no.clash?.title, "Lunch"); XCTAssertEqual(no.options, [PlanTime(date: "2027-04-25")])
        MockURL.reply(409, #"{"error":"Someone changed it","code":"changed"}"#)
        do { _ = try await live().moveForClosure(trip: 3, undo, undo: true); XCTFail("Refused") } catch { XCTAssertEqual((error as? APIError)?.reason, "changed") }
        MockURL.reply(200, #"{"ok":true}"#)
        try await live().hideClosure(trip: 3, ClosureWarning(itemId: 4, title: "Museum", date: "2027-04-23", reason: "closed", checkedAt: ""), true)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/closures/dismiss")
    }

    func testTheLengthStays() {
        let p = PlanTime(date: "2027-04-23", from: "10:00", to: "12:30")
        XCTAssertEqual(p.starting("14:15").to, "16:45"); XCTAssertEqual(p.starting("23:00").to, "23:59", "Not past midnight")
        XCTAssertNil(PlanTime(date: "2027-04-23").starting("09:00").to)
    }

    func testDemo() async throws {
        let quiet = try await DemoService().closures(trip: 1)
        XCTAssertFalse(quiet.speaks, "Nothing made up in the ordinary demo")
        let s = DemoService(closures: true)
        var c = try await s.closures(trip: 1)
        XCTAssertEqual(c.open.map(\.itemId), [4, 7]); XCTAssertTrue(c.open[1].booked); XCTAssertEqual(c.open[1].suggestions, [])
        let w = c.open[0]
        let taken = try await s.moveForClosure(trip: 1, ClosureMove(itemId: 4, to: PlanTime(date: "2027-04-26", from: "10:30"), was: w.time), undo: false)
        XCTAssertFalse(taken.moved); XCTAssertEqual(taken.reason, "clash")
        let r = try await s.moveForClosure(trip: 1, ClosureMove(itemId: 4, to: w.suggestions[0], was: w.time), undo: false)
        c = try await s.closures(trip: 1)
        XCTAssertTrue(r.moved); XCTAssertEqual(c.open.map(\.itemId), [7])
        _ = try await s.moveForClosure(trip: 1, try XCTUnwrap(r.undo), undo: true)
        c = try await s.closures(trip: 1)
        XCTAssertEqual(c.open.map(\.itemId), [4, 7], "Back where it was")
        try await s.hideClosure(trip: 1, c.open[1], true)
        c = try await s.closures(trip: 1)
        XCTAssertEqual(c.hidden.map(\.itemId), [7])
    }
}
