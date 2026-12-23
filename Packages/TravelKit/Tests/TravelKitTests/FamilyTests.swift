import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

final class FamilyTests: XCTestCase {
    func live() -> LiveService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        return LiveService(server: URL(string: "https://travel.example.com")!, token: "demo-token",
                           cache: OfflineCache(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)), session: URLSession(configuration: config))
    }

    static let family = #"{"rests":[{"id":3,"traveller_id":13,"from":"13:00","to":"15:00","protect":true},{"id":4,"traveller_id":null,"from":"18:00","to":"19:00","protect":false}],"conflicts":[{"date":"2027-04-23","item_id":5,"title":"Lunch","rest_ids":[3],"from":"12:30","to":null,"booked":false,"new_from":"15:00","new_to":null},{"date":"2027-04-24","item_id":7,"title":"Zoo","rest_ids":[3],"from":"14:00","to":"16:00","booked":true,"new_from":null,"new_to":null}]}"#

    func testRestTimesAndMoves() async throws {
        MockURL.reply(200, #"{"family":\#(Self.family)}"#)
        let f = try await live().setRest(trip: 3, ["traveller_id": 13, "from": "13:00", "to": "15:00", "protect": true])
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/family/rests"); XCTAssertEqual(MockURL.last?.httpMethod, "PUT")
        XCTAssertNil(f.rests[1].travellerId); XCTAssertFalse(f.rests[1].protect)
        XCTAssertNil(f.conflicts[1].move, "a booking has nothing to move")
        _ = try await live().removeRest(trip: 3, id: 4)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/family/rests/4"); XCTAssertEqual(MockURL.last?.httpMethod, "DELETE")

        MockURL.reply(200, #"{"undo":[{"item_id":5,"from":"12:30","to":null,"was":{"from":"15:00","to":null}}]}"#)
        let undo = try await live().movePlans(trip: 3, [f.conflicts[0].move!])
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/family/moves")
        XCTAssertEqual(MockURL.lastBody, ["moves": .array([["item_id": 5, "from": "15:00", "to": nil, "was": ["from": "12:30", "to": nil]]])])
        XCTAssertEqual(undo, [PlanMove(itemId: 5, from: "12:30", to: nil, was: .init(from: "15:00", to: nil))])
    }

    func testPlacesSayOnlyWhatTheMapSays() async throws {
        func place(_ n: Int, _ facts: String, _ confirmed: Bool, _ km: Double, _ until: String) -> String {
            #"{"osm":"n\#(n)","name":"P\#(n)","category":"cafe","address":"","website":"","hours":"","lat":1,"lng":2,"distance_km":\#(km),"walk_min":5,"facts":\#(facts),"confirmed":\#(confirmed),"closed":null,"open_until":\#(until),"at":"15:30","at_end":"16:30"}"#
        }
        let known = #"{"stroller":"yes","changing":"limited","kids_menu":"no"}"#, odd = #"{"stroller":"unknown","changing":"maybe","kids_menu":"unknown"}"#
        MockURL.reply(200, #"{"near":"Stay","date":"2027-04-23","kind":"food","needs":["stroller"],"places":[\#(place(1, known, true, 0.9, #""22:00""#)),\#(place(2, known, true, 0.3, #""01:00""#)),\#(place(3, odd, false, 0.1, "null"))],"unconfirmed":1,"ruled_out":2}"#)
        let r = try await live().familyPlaces(trip: 3, kind: .food, needs: [.stroller, .kidsMenu], date: "2027-04-23", near: 5)
        XCTAssertEqual(MockURL.last?.url?.absoluteString, "https://travel.example.com/api/trips/3/family/places?kind=food&needs=stroller,kids_menu&date=2027-04-23&item=5")
        XCTAssertEqual(r.places[0].facts[.kidsMenu], .no)
        XCTAssertEqual(r.places[2].facts[.changing], .unknown, "a value this version doesn't know isn't a yes")
        XCTAssertEqual(r.list(unsure: false, by: .best).map(\.osm), ["n1", "n2"])
        XCTAssertEqual(r.list(unsure: true, by: .near).map(\.osm), ["n3", "n2", "n1"])
        XCTAssertEqual(r.list(unsure: true, by: .late).map(\.osm), ["n2", "n1", "n3"], "open until 1:00 is later than 22:00")
        let body = r.places[0].plan(on: "2027-04-23")
        XCTAssertEqual(body["kind"], "food"); XCTAssertEqual(body["from"], "15:30"); XCTAssertEqual(body["date"], "2027-04-23")
    }

    func testDemoKeepsTheNapFreeAndUndoes() async throws {
        let demo = DemoService()
        var trip = try await demo.trip(1)
        XCTAssertEqual(trip.family, FamilyTimes())
        _ = try await demo.setRest(trip: 1, ["traveller_id": 13, "from": "13:00", "to": "15:00", "protect": true])
        trip = try await demo.trip(1)
        let day = "2027-04-23", c = trip.conflicts(on: day)
        XCTAssertEqual(c.map(\.title), ["Lunch at Bayside"]); XCTAssertEqual(c[0].newFrom, "15:00")
        XCTAssertEqual(trip.timeline(on: day).map(\.id), ["plan-2", "plan-3", "plan-4", "plan-5", "rest-\(c[0].restIds[0])", "plan-6"])
        XCTAssertEqual(trip.timeline(on: day, moving: c).map(\.id), ["plan-2", "plan-3", "plan-4", "rest-\(c[0].restIds[0])", "plan-5", "plan-6"])
        XCTAssertEqual(trip.items(on: day).suffix(3).map(\.startTime), ["10:00", "12:30", "16:30"], "looking changes nothing")

        let undo = try await demo.movePlans(trip: 1, c.compactMap(\.move))
        trip = try await demo.trip(1)
        XCTAssertTrue(trip.conflicts(on: day).isEmpty)
        do { _ = try await demo.movePlans(trip: 1, c.compactMap(\.move)); XCTFail("The day changed") } catch let e as APIError { XCTAssertEqual(e.reason, "changed") }
        _ = try await demo.movePlans(trip: 1, undo)
        trip = try await demo.trip(1)
        XCTAssertEqual(trip.items.first { $0.id == 5 }?.startTime, "12:30")
        do { _ = try await demo.movePlans(trip: 1, [PlanMove(itemId: 7, from: "16:00", to: nil, was: .init(from: "09:30", to: nil))]); XCTFail("Booked") } catch let e as APIError { XCTAssertEqual(e.reason, "booking_fixed") }

        let found = try await demo.familyPlaces(trip: 1, kind: .food, needs: [.stroller, .changing], date: day, near: nil)
        XCTAssertEqual(found.list(unsure: false, by: .best).count, 2); XCTAssertEqual(found.unconfirmed, 1)
    }

    func testATripWithoutFamilyStillReads() throws {
        let old = TripFull(trip: DemoData.trip().trip, members: [], items: [], photos: [], travellers: [], tasks: [])
        let back = try JSONDecoder().decode(TripFull.self, from: JSONEncoder().encode(old))
        XCTAssertNil(back.family); XCTAssertTrue(back.conflicts(on: "2027-04-23").isEmpty)
    }

    func testFindsAStopNearAPlan() async throws {
        MockURL.reply(200, #"{"near":"Zoo","date":"2027-04-23","kind":"cafe","needs":[],"wide":true,"radius_km":3,"places":[],"unconfirmed":0,"ruled_out":0}"#)
        let r = try await live().findPlaces(trip: 3, PlaceSearch(kind: .cafe, name: "Café & Co+", date: "2027-04-23", near: 5, open: true, wide: true))
        XCTAssertEqual(r.near, "Zoo")
        XCTAssertEqual(MockURL.last?.url?.absoluteString, "https://travel.example.com/api/trips/3/family/places?kind=cafe&date=2027-04-23&name=Caf%C3%A9%20%26%20Co%2B&item=5&open=1&wide=1")
        let info = try Coders.decoder.decode(PlaceInfo.self, from: Data(#"{"name":"A","rating":4.6,"rating_source":"google","reviews":320}"#.utf8))
        XCTAssertEqual(info.ratingSource, "google")
        XCTAssertNil(try Coders.decoder.decode(PlaceInfo.self, from: Data(#"{"name":"A","rating":null,"rating_source":"google"}"#.utf8)).ratingSource, "no score, nobody to credit")
    }

    func testDemoFindsFiltersAndAdds() async throws {
        let demo = DemoService(), day = "2027-04-23"
        var q = PlaceSearch(kind: .cafe, date: day)
        let cafes = try await demo.findPlaces(trip: 1, q).places
        XCTAssertEqual(cafes.map(\.name).sorted(), ["Corner Bakery House", "Palm Court Cafe"])
        q.name = "bakery"
        let one = try await demo.findPlaces(trip: 1, q).places
        XCTAssertEqual(one.map(\.name), ["Corner Bakery House"])
        q.open = true
        let none = try await demo.findPlaces(trip: 1, q).places
        XCTAssertTrue(none.isEmpty, "unknown hours aren't called open")
        let info = try await demo.placesInfo(destination: "Miami", places: [PlaceQuery(name: "Corner Bakery House"), PlaceQuery(name: "Palm Court Cafe")])
        XCTAssertNil(info.places[0]?.rating); XCTAssertEqual(info.places[1]?.ratingSource, "demo")

        var trip = try await demo.trip(1)
        let lunch = trip.timed(on: day).first { $0.startTime == "12:30" }!
        XCTAssertEqual(trip.around("13:00", "14:00", on: day).over?.id, lunch.id, "a plan without an end counts as an hour")
        XCTAssertNil(trip.around("11:45", "12:30", on: day).over); XCTAssertEqual(trip.around("11:45", "12:30", on: day).next?.id, lunch.id)
        let new = try await demo.addFamilyPlace(trip: 1, one[0].plan(on: day))
        trip = try await demo.trip(1)
        XCTAssertEqual(trip.items.first { $0.id == new.id }?.status, .idea)
        try await demo.deleteItem(new.id)
        trip = try await demo.trip(1)
        XCTAssertNil(trip.items.first { $0.id == new.id })
    }

    func testMapHoursInWords() {
        let w = OSMHours.Words(always: "Open 24 hours", closed: "Closed", holidays: "Holidays"), names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        func t(_ s: String) -> String { OSMHours.text(s, w, weekday: { names[$0] }, time: { $0 }) }
        XCTAssertEqual(t("24/7"), "Open 24 hours")
        XCTAssertEqual(t("Mo-Fr 10:00-26:00; Sa,Su 11:00-14:00, 18:00-22:00; PH off"), "Mon–Fri 10:00–02:00 · Sat, Sun 11:00–14:00, 18:00–22:00 · Holidays Closed")
        XCTAssertEqual(t("09:00-18:00"), "09:00–18:00")
        for odd in ["Mo-Fr sunrise-sunset", "\"by appointment\"", "Apr-Oct Mo-Su 09:00-18:00", "Mo 9-5"] { XCTAssertEqual(t(odd), odd, "what it can't read stays as written") }
    }
}
