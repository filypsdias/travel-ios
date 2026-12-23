import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

final class GuestsTests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        AIConsentGate.shared.ask = nil; PlanGate.shared.ask = nil
    }

    func live() -> LiveService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        return LiveService(server: URL(string: "https://travel.example.com")!, token: "demo-token", cache: OfflineCache(directory: dir), session: URLSession(configuration: config))
    }
    var saved: [String] { (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] }

    static let guest = #"{"id":7,"email":"rosa@example.com","name":"Rosa","show_plans":true,"show_bookings":false,"show_pickup":true,"pickup":"Door 4","expires_on":"2027-04-30","expired":false,"created_at":"2026-12-23T10:00:00Z"}"#
    static let view = #"""
    {"view":{"title":"Orlando","start_date":"2027-04-20","end_date":"2027-04-29","shared_by":"Ana","expires_on":"2027-04-30","pickup":"Door 4","events":[
      {"what":"depart","kind":"flight","date":"2027-04-20","day":null,"time":"08:40","until":null,"title":"LA8180","place":"São Paulo","airport":"GRU"},
      {"what":"check_in","kind":"hotel","date":"2027-04-20","day":null,"time":null,"until":null,"title":"Hotel","place":"Orlando","airport":""},
      {"what":"something_new","kind":"activity","date":"2027-04-21","day":null,"time":"09:00","until":"12:00","title":"Park","place":"","airport":""},
      {"what":"plan","kind":"food","date":null,"day":3,"time":null,"until":null,"title":"Dinner","place":"","airport":""}]}}
    """#

    func testTheOwnersCalls() async throws {
        MockURL.reply(200, #"{"guests":[\#(Self.guest)],"default_until":"2027-04-30"}"#)
        let l = try await live().guests(trip: 3)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/guests")
        XCTAssertEqual(l.defaultUntil, "2027-04-30"); XCTAssertEqual(l.guests[0].who, "Rosa"); XCTAssertFalse(l.guests[0].showBookings)

        var a = GuestAccess(until: "2027-04-30")
        a.email = " rosa@example.com "; a.name = "Rosa "
        MockURL.reply(200, Self.view)
        let v = try await live().previewGuest(trip: 3, a)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/guests/preview")
        XCTAssertEqual(MockURL.lastBody?["email"], .string("rosa@example.com")); XCTAssertEqual(MockURL.lastBody?["name"], .string("Rosa"))
        XCTAssertEqual(MockURL.lastBody?["show_pickup"], .bool(false)); XCTAssertEqual(MockURL.lastBody?["expires_on"], .string("2027-04-30"))
        XCTAssertEqual(v.sharedBy, "Ana")

        MockURL.reply(201, #"{"guest":\#(Self.guest),"guests":[\#(Self.guest)]}"#)
        let after = try await live().addGuest(trip: 3, a)
        XCTAssertEqual(after.count, 1); XCTAssertEqual(MockURL.last?.httpMethod, "POST")
        _ = try await live().updateGuest(trip: 3, guest: 7, GuestAccess(after[0], until: "2027-05-30"))
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/guests/7"); XCTAssertEqual(MockURL.last?.httpMethod, "PATCH")
        XCTAssertNil(MockURL.lastBody?["email"], "the address can't change")
        XCTAssertEqual(MockURL.lastBody?["pickup"], .string("Door 4"))
        MockURL.reply(200, #"{"guests":[]}"#)
        let left = try await live().removeGuest(trip: 3, guest: 7)
        XCTAssertTrue(left.isEmpty); XCTAssertEqual(MockURL.last?.httpMethod, "DELETE")
        XCTAssertTrue(saved.isEmpty, "the list of guests isn't kept on the phone")

        MockURL.reply(409, #"{"error":"They're already on this trip.","code":"guest_member"}"#)
        do { _ = try await live().addGuest(trip: 3, a); XCTFail("refused") } catch let e as APIError { XCTAssertEqual(e.reason, "guest_member") }
    }

    func testATripIFollow() async throws {
        let s = live()
        let before = await s.sharedTrips()
        XCTAssertTrue(before.isEmpty)
        MockURL.reply(200, #"{"trips":[],"shared":[{"id":3,"title":"Orlando","start_date":"2027-04-20","end_date":"2027-04-29","shared_by":"Ana","expires_on":"2027-04-30"}]}"#)
        _ = try await s.trips()
        let shared = await s.sharedTrips()
        XCTAssertEqual(shared.map(\.sharedBy), ["Ana"])
        let kept = saved
        MockURL.reply(200, Self.view)
        let v = try await s.sharedTrip(3)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/shared/3")
        XCTAssertEqual(saved, kept, "what a guest sees isn't kept on the phone")
        XCTAssertEqual(v.days.map(\.events.count), [2, 1, 1]); XCTAssertEqual(v.days[2].day, 3); XCTAssertNil(v.days[0].day)
        XCTAssertEqual(v.events[0].spot, "São Paulo (GRU)"); XCTAssertEqual(v.events[1].spot, "Orlando")
        XCTAssertEqual(v.events[2].what, .plan, "a kind this version doesn't know is a plan")
        MockURL.fail = true
        defer { MockURL.fail = false }
        do { _ = try await s.sharedTrip(3); XCTFail("nothing old is shown offline") } catch {}
        MockURL.fail = false
        MockURL.reply(404, #"{"error":"Access expired or was removed.","code":"guest_ended"}"#)
        do { _ = try await s.sharedTrip(3); XCTFail("ended") } catch let e as APIError { XCTAssertEqual(e.reason, "guest_ended") }
        MockURL.reply(200, #"{"ok":true}"#)
        try await s.leaveSharedTrip(3)
        XCTAssertEqual(MockURL.last?.httpMethod, "DELETE")
        // A server without guests.
        MockURL.reply(200, #"{"trips":[]}"#)
        _ = try await s.trips()
        let none = await s.sharedTrips()
        XCTAssertTrue(none.isEmpty)
    }

    func testWhatsMissing() {
        var a = GuestAccess(until: "2027-04-30")
        XCTAssertEqual(a.problem, .email)
        a.email = "rosa@example.com"; XCTAssertNil(a.problem); XCTAssertEqual(a.who, "rosa@example.com")
        a.showPickup = true; a.pickup = "  "; XCTAssertEqual(a.problem, .pickup)
        a.showPickup = false; a.showPlans = false; a.showBookings = false; XCTAssertEqual(a.problem, .nothing)
        let old = Guest(id: 1, email: "a@b.co", name: "", showPlans: true, showBookings: true, showPickup: false, pickup: "", expiresOn: "2026-01-01", expired: true)
        XCTAssertEqual(GuestAccess(old, until: "2027-04-30").expiresOn, "2027-04-30")
    }

    func testDemo() async throws {
        let d = DemoService(today: Fmt.date("2027-04-01")!, guestTrips: true)
        let list = try await d.guests(trip: 1), trip = try await d.trip(1)
        XCTAssertTrue(list.guests.isEmpty)
        XCTAssertGreaterThan(list.defaultUntil, trip.trip.endDate ?? "")
        var a = GuestAccess(until: list.defaultUntil); a.email = "rosa@example.com"
        let all = try await d.previewGuest(trip: 1, a)
        XCTAssertFalse(all.events.isEmpty)
        let shown = String(decoding: try JSONEncoder().encode(all), as: UTF8.self)
        for code in trip.items.compactMap(\.confirmation) where !code.isEmpty { XCTAssertFalse(shown.contains(code), "no booking codes") }
        a.showBookings = false
        let plans = try await d.previewGuest(trip: 1, a)
        XCTAssertFalse(plans.events.contains { $0.kind == .flight || $0.kind == .hotel })
        let added = try await d.addGuest(trip: 1, a)
        XCTAssertEqual(added.count, 1)
        do { _ = try await d.addGuest(trip: 1, a); XCTFail("twice") } catch let e as APIError { XCTAssertEqual(e.reason, "guest_exists") }
        let left = try await d.removeGuest(trip: 1, guest: added[0].id)
        XCTAssertTrue(left.isEmpty)
        let followed = await d.sharedTrips()
        XCTAssertEqual(followed.count, 2)
        do { _ = try await d.sharedTrip(602); XCTFail("ended") } catch let e as APIError { XCTAssertEqual(e.reason, "guest_ended") }
        let plain = await DemoService().sharedTrips()
        XCTAssertTrue(plain.isEmpty, "the demo's trips page stays as it was")
    }
}
