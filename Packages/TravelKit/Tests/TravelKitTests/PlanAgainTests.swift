import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

final class PlanAgainTests: XCTestCase {
    static let choices = #"{"ended":true,"trip":{"title":"Orlando 2026","destinations":"Orlando","start_date":"2026-04-10","end_date":"2026-04-20"},"briefed":true,"adults":2,"child_ages":[3,null],"interests":["Beaches"],"pace":"relaxed","budget":12000.5,"currency":"BRL","ideas":["Beaches","Food"]}"#

    func live() -> LiveService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return LiveService(server: URL(string: "https://travel.example.com")!, token: "demo-token", cache: OfflineCache(directory: dir), session: URLSession(configuration: config))
    }
    func old() throws -> AgainChoices { try Coders.decoder.decode(AgainChoices.self, from: Data(Self.choices.utf8)) }

    func testWhatCarriesOver() throws {
        let us = Locale(identifier: "en_US"), br = Locale(identifier: "pt_BR")
        var d = AgainDraft(try old(), today: "2027-01-01")
        XCTAssertEqual([d.start, d.end], ["2027-01-31", "2027-02-10"], "A month from now, as long as last time")
        XCTAssertTrue(d.group && d.keepPace); XCTAssertFalse(d.same || d.money); XCTAssertEqual(d.liked, ["Beaches"]); XCTAssertEqual(d.others, ["Food"])

        d.carry(locale: br)
        XCTAssertEqual(d.adults, 2); XCTAssertEqual(d.ages, [nil, nil], "Ages are asked again"); XCTAssertEqual(d.ageBefore(0), 3); XCTAssertNil(d.ageBefore(1))
        XCTAssertEqual(d.destination, ""); XCTAssertEqual(d.budget, "")

        d.adults = 3; d.same = true; d.money = true
        d.carry(locale: br)
        XCTAssertEqual(d.adults, 3, "What was changed since stays"); XCTAssertEqual(d.destination, "Orlando"); XCTAssertEqual(Amount.parse(d.budget, locale: br), 12000.5)
        d.group = false; d.same = false
        d.carry(locale: us)
        XCTAssertEqual(d.adults, 1); XCTAssertEqual(d.ages, []); XCTAssertEqual(d.destination, ""); XCTAssertNil(d.ageBefore(0))
    }

    func testWhatIsMissing() throws {
        let us = Locale(identifier: "en_US")
        var d = AgainDraft(try old(), today: "2027-01-01")
        d.carry(locale: us)
        d.start = "2027-05-10"; d.end = "2027-05-07"
        XCTAssertEqual(d.wrong(locale: us), .returnFirst); XCTAssertEqual(d.laterReturn, "2027-05-20")
        d.end = d.laterReturn
        XCTAssertEqual(d.wrong(locale: us), .destination)
        d.destination = " Lisbon "
        XCTAssertEqual(d.wrong(locale: us), .ages)
        d.ages[0] = 4; d.setChildren(1); XCTAssertEqual(d.ages, [4]); d.setChildren(2); XCTAssertEqual(d.ages, [4, nil]); d.ages[1] = 0
        XCTAssertNil(d.wrong(locale: us))
        d.budget = "a lot"; XCTAssertEqual(d.wrong(locale: us), .budget)
        d.budget = "8,000"; XCTAssertNil(d.wrong(locale: us))
        d.toggle("Food"); d.toggle("Beaches"); d.keepPace = false
        let b = d.body(locale: us)
        XCTAssertEqual(b["destination"], .string("Lisbon")); XCTAssertEqual(b["child_ages"], .array([.number(4), .number(0)])); XCTAssertEqual(b["budget"], .number(8000))
        XCTAssertEqual(b["interests"], .array([.string("Food")])); XCTAssertEqual(b["pace"], .null)
        d.end = "2028-05-10"; XCTAssertEqual(d.wrong(locale: us), .dates)
        d.end = "2028-05-09"; XCTAssertNil(d.wrong(locale: us))
    }

    func testAgainstTheServer() async throws {
        MockURL.reply(200, Self.choices)
        let c = try await live().again(trip: 3)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/again"); XCTAssertEqual(c.childAges, [3, nil]); XCTAssertEqual(c.place, "Orlando")
        var d = AgainDraft(c, today: "2027-01-01"); d.carry(); d.destination = "Lisbon"; d.ages = [4]
        MockURL.reply(201, #"{"trip":{"id":9,"title":"Lisbon","travelers":3,"role":"owner"}}"#)
        let t = try await live().planAgain(trip: 3, d)
        XCTAssertEqual(t.id, 9); XCTAssertEqual(MockURL.last?.httpMethod, "POST"); XCTAssertEqual(MockURL.lastBody?["pace"], .string("relaxed")); XCTAssertEqual(MockURL.lastBody?["adults"], .number(2))
        MockURL.reply(400, #"{"error":"The return must follow the departure.","code":"return_first"}"#)
        do { _ = try await live().planAgain(trip: 3, d); XCTFail("refused") } catch { XCTAssertEqual((error as? APIError)?.reason, "return_first") }
    }

    func testTheDemo() async throws {
        let demo = DemoService()
        do { _ = try await demo.again(trip: 1); XCTFail("still going") } catch { XCTAssertEqual((error as? APIError)?.status, 409) }
        var d = AgainDraft(try await demo.again(trip: DemoData.pastTrip.id)); d.carry(); d.destination = "Madrid"; d.ages = [6, 1]
        let t = try await demo.planAgain(trip: DemoData.pastTrip.id, d)
        let all = try await demo.trips()
        XCTAssertEqual(all.first { $0.id == t.id }?.title, "Madrid"); XCTAssertEqual(all.first { $0.id == t.id }?.travelers, 4)
        XCTAssertEqual(all.first { $0.id == DemoData.pastTrip.id }?.title, "Lisbon & Porto")
    }
}
