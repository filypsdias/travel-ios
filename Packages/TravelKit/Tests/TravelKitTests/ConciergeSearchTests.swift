import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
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

    /// The report's families: children were counted as adults and their searches had no prices.
    func testChildrenGoInWithTheirAges() {
        let trip = Trip(id: 1, title: "Lisbon", destinations: "Lisbon", startDate: "2027-04-22", endDate: "2027-04-28", travelers: 4, currency: "EUR")
        let r = ConciergeRequest(kind: .flights, trip: trip, travellers: [Traveller(id: 1, name: "A", age: 38, documents: []), Traveller(id: 2, name: "B", documents: []), Traveller(id: 3, name: "C", age: 9, documents: []), Traveller(id: 4, name: "D", age: 2, documents: [])], today: "2026-12-25")
        XCTAssertEqual(r.adults, 2); XCTAssertEqual(r.children, [9, 2])
        XCTAssertEqual(r.body["notes"], JSON.bool(true)); XCTAssertEqual(r.body["all_prices"], JSON.bool(true))
        XCTAssertEqual(ConciergeRequest(kind: .flights, trip: trip, today: "2026-12-25").adults, 4)
    }

    func testWhyThereAreNoPrices() throws {
        func read(_ more: String) throws -> ConciergeResult {
            try Coders.decoder.decode(ConciergeResult.self, from: Data((#"{"offers":[],"handoff":{"site":"Google Flights","host":"www.google.com","url":"https://www.google.com/travel/flights","left_out":[]}"# + more + "}").utf8))
        }
        XCTAssertEqual(try read(#","source":null,"no_price_reason":"too_many_seats""#).noPrices, .tooMany)
        XCTAssertEqual(try read(#","source":null,"prices_unavailable":true"#).noPrices, .unavailable)
        XCTAssertEqual(try read(#","source":"Google Flights","prices_unavailable":false"#).noPrices, .noneFound)
        XCTAssertEqual(try read("").noPrices, .notCovered, "A server from before these fields")
        let r = try read(#","price_notes":["children_as_adults"],"request":{"kind":"flights","origin":"BSB","destination":"MUC"}"#)
        XCTAssertEqual(r.priceNotes, ["children_as_adults"]); XCTAssertEqual(r.request?.destination, "MUC")
    }

    func testEveryChildNeedsAnAge() {
        XCTAssertEqual(ChildAges.resized([], to: 2), [nil, nil])
        XCTAssertEqual(ChildAges.resized([5, nil, 9], to: 1), [5]); XCTAssertEqual(ChildAges.resized([5], to: 2), [5, nil])
        XCTAssertNil(ChildAges.chosen([5, nil])); XCTAssertEqual(ChildAges.chosen([5, 0]), [5, 0]); XCTAssertEqual(ChildAges.chosen([]), [])
        XCTAssertEqual(ChildAges.asked([7, 19]), [7, nil], "Someone of 19 is asked for again, never sent as a child")
    }

    func testDecodesAStaysPrices() throws {
        let json = #"{"request":{"kind":"hotels","place":"Lisbon","checkin":"2027-04-10","checkout":"2027-04-13"},"offers":[{"id":"gh-0","title":"Hotel A","seller":"Google Hotels","total":1440,"currency":"EUR","url":"https://www.google.com/travel/hotels/entity/x","checked_at":"2026-12-26T15:04:05.123Z","per_night":480,"nights":3,"stars":4,"rating":4.5,"reviews":2310},{"id":"gh-1","title":"House B","seller":"Google Hotels","total":900,"currency":"EUR","url":"http://insecure.example.com","checked_at":"2026-12-26T15:04:05.123Z","per_night":300,"nights":3,"stars":null,"rating":null,"reviews":null}],"source":"Google Hotels","prices_unavailable":false,"price_notes":["taxes_extra","one_room"],"no_price_reason":null,"handoff":{"site":"Booking.com","host":"www.booking.com","url":"https://www.booking.com/","left_out":[]}}"#
        let r = try Coders.decoder.decode(ConciergeResult.self, from: Data(json.utf8))
        XCTAssertEqual(r.offers[0].perNight, 480); XCTAssertEqual(r.offers[0].nights, 3); XCTAssertEqual(r.offers[0].stars, 4)
        XCTAssertEqual(r.offers[0].rating, 4.5); XCTAssertEqual(r.offers[0].reviews, 2310); XCTAssertNotNil(r.offers[0].link)
        XCTAssertNil(r.offers[1].stars); XCTAssertNil(r.offers[1].rating); XCTAssertNil(r.offers[1].link, "Only a secure page opens")
        XCTAssertEqual(r.priceNotes, ["taxes_extra", "one_room"])
    }

    func testDecodesTicketPrices() throws {
        let json = #"{"request":{"kind":"attractions","place":"Oceanário"},"offers":[{"id":"gt-0","title":"Oceanário","seller":"","total":25,"currency":"EUR","url":"https://www.example.com/a","checked_at":"2026-12-26T15:04:05.123Z","from":true,"official":true,"tour":false,"rating":4.6},{"id":"gt-1","title":"Oceanário","seller":"Seller","total":29,"currency":"EUR","url":"https://www.example.com/b","checked_at":"2026-12-26T15:04:05.123Z","from":true,"official":false,"tour":true,"rating":null}],"source":"Google","prices_unavailable":false,"price_notes":["from_price"],"no_price_reason":null,"handoff":{"site":"GetYourGuide","host":"www.getyourguide.com","url":"https://www.getyourguide.com/s/","left_out":[]}}"#
        let r = try Coders.decoder.decode(ConciergeResult.self, from: Data(json.utf8))
        XCTAssertEqual(r.offers.map(\.official), [true, false]); XCTAssertEqual(r.offers.map(\.tour), [false, true]); XCTAssertEqual(r.offers[0].from, true)
        XCTAssertNil(r.offers[0].perNight)
    }

    func testRefusalsSayWhatToCorrect() throws {
        func words(_ body: String, _ status: Int = 400) -> String? {
            do { try LiveService.check(Data(body.utf8), HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: status, httpVersion: nil, headerFields: nil)!); return nil } catch { return (error as? APIError)?.message }
        }
        XCTAssertEqual(words(#"{"error":"x","code":"concierge_field","field":"checkin"}"#), Fmt.text("That date has passed."))
        XCTAssertEqual(words(#"{"error":"x","code":"concierge_field","field":"checkout"}"#), Fmt.text("Check-out has to be after check-in."))
        XCTAssertEqual(words(#"{"error":"x","code":"concierge_field","field":"new"}"#), Fmt.text("Some details are still missing."))
        XCTAssertEqual(words(#"{"error":"x","code":"concierge_unclear"}"#, 422), Fmt.text("I can search flights, hotels and attractions. Say which one you want."))
    }

    func testDemoHasExamplePricesForEveryKind() async throws {
        let demo = DemoService(concierge: true, flightPrices: true)
        var stay = ConciergeRequest(kind: .hotels)
        stay.place = "Miami"; stay.checkin = "2027-04-10"; stay.checkout = "2027-04-13"
        let hotels = try await demo.conciergeSearch(trip: 1, request: stay), tickets = try await demo.conciergeSearch(trip: 1, request: ConciergeRequest(kind: .attractions))
        XCTAssertEqual(hotels.offers.first?.nights, 3); XCTAssertEqual(hotels.offers.first.map { $0.total / 3 }, hotels.offers.first?.perNight)
        XCTAssertEqual(tickets.offers.first?.official, true)
        let none = try await DemoService(concierge: true).conciergeSearch(trip: 1, request: stay)
        XCTAssertTrue(none.offers.isEmpty)
    }
}
