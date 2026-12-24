import XCTest
@testable import TravelKit

final class ConciergeSearchTests: XCTestCase {
    func testDecodesAReadRequestAndSendsItBack() throws {
        let json = #"{"request":{"kind":"flights","origin":"BSB","destination":"MCO","depart":"2027-04-10","return":"","adults":2,"children":[7],"cabin":"economy","bags":"carry_on","direct":true,"budget":3500,"currency":"BRL","budget_per":"person"},"missing":[]}"#
        let r = try Coders.decoder.decode(ConciergeReading.self, from: Data(json.utf8)).request
        XCTAssertEqual(r.budgetPer, "person")
        XCTAssertEqual(r.back, "")
        XCTAssertEqual(r.body["budget_per"], .string("person"))
        XCTAssertEqual(r.body["return"], .string(""))
        XCTAssertEqual(r.body["children"], .array([.number(7)]))
        XCTAssertTrue(r.complete)
    }

    func testDecodesTheAnswerWithoutPrices() throws {
        let json = #"{"request":{"kind":"hotels"},"offers":[],"source":null,"handoff":{"site":"Booking.com","host":"www.booking.com","url":"https://www.booking.com/searchresults.html?ss=Orlando","left_out":["budget"]}}"#
        let r = try Coders.decoder.decode(ConciergeResult.self, from: Data(json.utf8))
        XCTAssertTrue(r.offers.isEmpty)
        XCTAssertEqual(r.handoff.leftOut, ["budget"])
        XCTAssertNotNil(r.handoff.link)
        XCTAssertNil(ConciergeHandoff(site: "x", host: "x", url: "http://x.example.com", leftOut: []).link)
    }

    func testDecodesPricesAndAProviderThatDidNotAnswer() throws {
        let json = #"{"offers":[{"id":"gf-0","title":"XX · BSB 08:00 → MCO 16:30","seller":"Google Flights","total":3210,"currency":"BRL","url":"https://www.google.com/travel/flights","checked_at":"2026-12-24T15:04:05.123Z"}],"source":"Google Flights","prices_unavailable":false,"handoff":{"site":"Google Flights","host":"www.google.com","url":"https://www.google.com/travel/flights","left_out":[]}}"#
        let r = try Coders.decoder.decode(ConciergeResult.self, from: Data(json.utf8))
        XCTAssertEqual(r.offers.first?.total, 3210)
        XCTAssertNotNil(r.offers.first?.checkedDate)
        XCTAssertEqual(r.pricesUnavailable, false)
        let down = #"{"offers":[],"source":null,"prices_unavailable":true,"handoff":{"site":"Google Flights","host":"www.google.com","url":"https://www.google.com/travel/flights","left_out":[]}}"#
        XCTAssertEqual(try Coders.decoder.decode(ConciergeResult.self, from: Data(down.utf8)).pricesUnavailable, true)
    }

    func testWhatIsStillMissing() {
        var r = ConciergeRequest(kind: .hotels)
        r.place = "Orlando"; r.checkin = "2027-04-10"; r.checkout = "2027-04-10"
        XCTAssertFalse(r.complete)
        r.checkout = "2027-04-12"
        XCTAssertTrue(r.complete)
        r.budget = 900
        XCTAssertFalse(r.complete)
        r.budgetPer = "night"
        XCTAssertTrue(r.complete)
        XCTAssertEqual(ConciergeRequest.ages("7, 10 and 30"), [7, 10, 30])
        r.children = [7, 19]
        XCTAssertTrue(r.hasAdultAge)
        XCTAssertFalse(r.complete)
    }

    func testReturnAndCheckOutNeverStartBeforeTheStart() {
        var r = ConciergeRequest(kind: .hotels)
        r.checkin = "2027-04-10"
        XCTAssertEqual(r.firstDay(checkout: true, today: "2026-12-24"), "2027-04-11")
        r.checkout = "2027-04-02"
        r.keepDatesInOrder(today: "2026-12-24")
        XCTAssertEqual(r.checkout, "2027-04-11")
        r.depart = "2027-04-10"; r.back = "2027-04-01"
        r.keepDatesInOrder(today: "2026-12-24")
        XCTAssertEqual(r.back, "2027-04-10")
        XCTAssertEqual(r.firstDay(return: true, today: "2026-12-24"), "2027-04-10")
    }

    /// A server from before the switch leaves it off.
    func testSwitchFromAnOldServer() throws {
        let json = #"{"user":{"id":1,"name":"A","email":"a@example.com"}}"#
        XCTAssertNil(try Coders.decoder.decode(Me.self, from: Data(json.utf8)).conciergeSearch)
    }
}
