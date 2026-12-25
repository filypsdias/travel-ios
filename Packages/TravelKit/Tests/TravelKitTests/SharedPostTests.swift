import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

/// Sharing a post to Tripola: what's sent and read, and every step of the screen's flow.
@MainActor
final class SharedPostTests: XCTestCase {
    static let link = "https://www.instagram.com/p/abc/"
    static let answer = #"""
    {"status":"ok","post":{"url":"https://www.instagram.com/p/abc/","network":"instagram","author":"Mia","text":"Statue of Liberty at sunrise"},
     "places":[{"title":"Statue of Liberty","kind":"activity","location":"New York, USA","note":"Go early"},{"title":"Joe's Pizza","kind":"food","location":"","note":""}],
     "trip_id":3,"new_trip":{"title":"New York","destinations":"New York, USA"},
     "trips":[{"id":3,"title":"NYC","destinations":"New York","start_date":"2027-04-22","end_date":"2027-05-02","month":null,"past":false},
              {"id":5,"title":"Rio","destinations":"Rio de Janeiro","start_date":null,"end_date":null,"month":"2027-06","past":false}]}
    """#
    static let empty = #"{"status":"unreadable","post":{"url":"https://www.instagram.com/p/abc/","network":"instagram","author":"","text":""},"places":[{"title":"Instagram","kind":"note","location":"","note":""}],"trip_id":null,"new_trip":{"title":"","destinations":""},"trips":[{"id":5,"title":"Rio"}]}"#
    static let saved = #"{"trip_id":3,"title":"NYC","created":false,"added":2,"already":0,"items":[]}"#

    func live() -> LiveService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return LiveService(server: URL(string: "https://travel.example.com")!, token: "demo-token", cache: OfflineCache(directory: dir), session: URLSession(configuration: config))
    }

    override func setUp() async throws { AIConsentGate.shared.ask = nil }

    func testFindsTheLinkInWhatWasShared() {
        XCTAssertEqual(SharedPost.link(in: [nil, "Look at this https://vm.tiktok.com/ZMabc/ wow"]), "https://vm.tiktok.com/ZMabc/")
        XCTAssertNil(SharedPost.link(in: [nil, "no link here"]))
        XCTAssertTrue(SharedPost.isPost("https://www.tiktok.com/@a/video/1"))
        XCTAssertFalse(SharedPost.isPost("https://www.booking.com/hotel/x"))
        XCTAssertFalse(SharedPost.isPost("https://netflix.com/x"))
        XCTAssertFalse(SharedPost.isPost(nil))
        XCTAssertEqual(SharedPost(url: "https://www.example.com/a", network: "web").source, "example.com")
    }

    func testDecodesWordsItDoesNotKnow() throws {
        let r = try Coders.decoder.decode(PostReading.self, from: Data(#"{"status":"later","post":{"url":"u","network":"web"},"places":[{"title":"A","kind":"museum"}],"trips":[]}"#.utf8))
        XCTAssertEqual(r.status, .aiUnavailable)
        XCTAssertEqual(r.places.first?.kind, .activity)
        XCTAssertNil(r.tripId)
    }

    func testSuggestedTripAndSave() async throws {
        MockURL.reply(200, Self.answer)
        let flow = SharePostFlow(service: live(), shared: [Self.link, "Statue"])
        await flow.start()
        XCTAssertEqual(MockURL.last?.url?.path, "/api/shared-posts/read")
        XCTAssertEqual(MockURL.lastBody?["url"]?.string, Self.link)
        XCTAssertEqual(MockURL.lastBody?["text"]?.string, "Statue")
        XCTAssertNil(MockURL.lastBody?["ai"])
        XCTAssertEqual(flow.phase, .choose)
        XCTAssertEqual(flow.trip?.title, "NYC")
        XCTAssertEqual(flow.trips[1].when, Fmt.monthYear("2027-06"))
        XCTAssertEqual(flow.picked.count, 2)

        flow.toggle(flow.places[1])
        MockURL.reply(200, Self.saved)
        await flow.save()
        XCTAssertEqual(MockURL.last?.url?.path, "/api/shared-posts")
        XCTAssertEqual(MockURL.lastBody?["trip_id"]?.number, 3)
        XCTAssertNil(MockURL.lastBody?["new_trip"])
        XCTAssertEqual(MockURL.lastBody?["places"]?.array?.count, 1)
        XCTAssertEqual(MockURL.lastBody?["places"]?.array?.first?["note"]?.string, "Go early")
        guard case .done(let s) = flow.phase else { return XCTFail("not done") }
        XCTAssertEqual(s.title, "NYC")
    }

    func testAnotherTripOrANewOne() async throws {
        MockURL.reply(200, Self.answer)
        let flow = SharePostFlow(service: live(), shared: [Self.link])
        await flow.start()
        flow.choose(trip: nil)
        XCTAssertEqual(flow.newTitle, "New York")
        flow.newTitle = "  "
        XCTAssertFalse(flow.canSave)
        flow.newTitle = "Big Apple"

        // A failed save keeps everything; the same choice goes again with the same key, another choice with a new one.
        MockURL.reply(500, #"{"error":"Oops"}"#)
        await flow.save()
        XCTAssertEqual(flow.phase, .choose)
        XCTAssertEqual(flow.error, "Oops")
        XCTAssertEqual(MockURL.lastBody?["new_trip"]?["title"]?.string, "Big Apple")
        let key = MockURL.lastBody?["key"]?.string
        XCTAssertNotNil(key)
        await flow.save()
        XCTAssertEqual(MockURL.lastBody?["key"]?.string, key)
        flow.choose(trip: 5)
        await flow.save()
        XCTAssertEqual(MockURL.lastBody?["trip_id"]?.number, 5)
        XCTAssertNotEqual(MockURL.lastBody?["key"]?.string, key)
    }

    func testUnreadablePostAsksWhatItIs() async throws {
        MockURL.reply(200, Self.empty)
        let flow = SharePostFlow(service: live(), shared: [Self.link])
        await flow.start()
        XCTAssertTrue(flow.asksWhatItIs)
        XCTAssertNil(flow.tripId)
        XCTAssertFalse(flow.canSave, "no trip yet")
        XCTAssertTrue(flow.noPlaceYet)
        XCTAssertEqual(flow.places.map(\.title), ["Instagram"], "the post itself can be kept")
        MockURL.reply(200, Self.answer)
        await flow.add(" Statue of Liberty ")
        XCTAssertEqual(MockURL.lastBody?["note"]?.string, "Statue of Liberty")
        XCTAssertEqual(flow.places.count, 2)
        XCTAssertEqual(flow.tripId, 3)
        XCTAssertFalse(flow.asksWhatItIs)
        XCTAssertFalse(flow.noPlaceYet)
        // Once there are places, another one is just added.
        await flow.add("Brooklyn Bridge")
        await flow.add("brooklyn bridge")
        XCTAssertEqual(flow.places.map(\.title), ["Statue of Liberty", "Joe's Pizza", "Brooklyn Bridge"])
        XCTAssertNotEqual(MockURL.lastBody?["note"]?.string, "Brooklyn Bridge")
    }

    func testTypedPlaceIsKeptWhenTheLookupFindsNothing() async throws {
        MockURL.reply(200, Self.empty)
        let flow = SharePostFlow(service: live(), shared: [Self.link])
        await flow.start()
        await flow.add("Grandma's favourite bench")
        XCTAssertEqual(flow.places.map(\.title), ["Grandma's favourite bench"])
        flow.choose(trip: 5)
        XCTAssertTrue(flow.canSave)
    }

    func testThePostItselfIsSavedWhenNoPlaceIsKnown() async throws {
        MockURL.reply(200, Self.empty)
        let flow = SharePostFlow(service: live(), shared: [Self.link])
        await flow.start()
        flow.choose(trip: 5)
        XCTAssertTrue(flow.canSave)
        MockURL.reply(200, Self.saved)
        await flow.save()
        XCTAssertEqual(MockURL.lastBody?["places"]?.array?.first?["title"]?.string, "Instagram")
        XCTAssertEqual(MockURL.lastBody?["places"]?.array?.first?["kind"]?.string, "note")
        guard case .done = flow.phase else { return XCTFail("not done") }
    }

    func testSwitchedOffOnTheServer() async throws {
        let off = #"{"error":"Sharing posts to Tripola isn't available yet.","code":"feature_off"}"#
        MockURL.reply(403, off)
        let flow = SharePostFlow(service: live(), shared: [Self.link])
        await flow.start()
        XCTAssertEqual(flow.phase, .notAvailable)

        MockURL.reply(200, Self.answer)
        let later = SharePostFlow(service: live(), shared: [Self.link])
        await later.start()
        MockURL.reply(403, off)
        await later.save()
        XCTAssertEqual(later.phase, .notAvailable)
    }

    func testAIConsentAgreeAndNotNow() async throws {
        let refused = #"{"error":"Turn on AI features first.","code":"ai_consent_required"}"#
        MockURL.reply(403, refused)
        let no = SharePostFlow(service: live(), shared: [Self.link])
        await no.start()
        XCTAssertEqual(no.phase, .consent)
        MockURL.reply(200, Self.empty)
        await no.skipAI()
        XCTAssertEqual(MockURL.lastBody?["ai"], .bool(false))
        XCTAssertEqual(no.phase, .choose)
        XCTAssertFalse(no.asksWhatItIs, "nothing typed goes to the AI after Not now")
        await no.add("Statue of Liberty")
        XCTAssertEqual(no.places.count, 1)

        MockURL.reply(403, refused)
        let yes = SharePostFlow(service: live(), shared: [Self.link])
        await yes.start()
        MockURL.reply(200, Self.answer)
        MockURL.queue(200, #"{"user":{"id":1,"email":"a@example.com","name":"A","ai_consent":true}}"#)
        await yes.agreeToAI()
        XCTAssertEqual(yes.phase, .choose)
        XCTAssertEqual(yes.places.count, 2)
    }

    func testSignedOutNoLinkAndLock() async throws {
        let out = SharePostFlow(service: nil, shared: [Self.link])
        await out.start()
        XCTAssertEqual(out.phase, .signedOut)
        MockURL.reply(401, #"{"error":"Sign in"}"#)
        let expired = SharePostFlow(service: live(), shared: [Self.link])
        await expired.start()
        XCTAssertEqual(expired.phase, .signedOut)
        let none = SharePostFlow(service: live(), shared: ["just words"])
        await none.start()
        XCTAssertEqual(none.phase, .noLink)

        MockURL.reply(200, Self.answer)
        let locked = SharePostFlow(service: live(), shared: [Self.link], unlock: { false })
        await locked.start()
        XCTAssertEqual(locked.phase, .locked)
        XCTAssertTrue(locked.trips.isEmpty)
        let open = SharePostFlow(service: live(), shared: [Self.link], unlock: { true })
        await open.start()
        XCTAssertEqual(open.phase, .choose)
    }

    func testDemoMakesANewTrip() async throws {
        let demo = DemoService()
        let flow = SharePostFlow(service: demo, shared: [Self.link])
        await flow.start()
        XCTAssertNil(flow.tripId)
        XCTAssertEqual(flow.newTitle, "New York")
        await flow.save()
        guard case .done(let s) = flow.phase else { return XCTFail("not done") }
        XCTAssertEqual(s.created, true)
        XCTAssertEqual(s.title, "New York")
        XCTAssertEqual(s.added, 3)
        let saved = try await demo.trip(s.tripId)
        XCTAssertEqual(saved.trip.title, "New York")
        XCTAssertEqual(saved.items.map(\.title), ["Statue of Liberty", "Oculus", "Juliana's Pizza"])
    }

    // MARK: Something to buy

    static let shop = "https://shop.example.com/p/travel-pillow"
    static func shopAnswer(product: Bool, places: String = #"{"title":"shop.example.com","kind":"note"}"#, trip: String = "null") -> String {
        #"{"status":"no_places","post":{"url":"\#(shop)","network":"web"},"places":[\#(places)],"trip_id":\#(trip),"trips":[{"id":2,"title":"Old","past":true},{"id":5,"title":"Rio","past":false},{"id":9,"title":"Rome"}]"#
            + (product ? #","product":{"url":"\#(shop)","title":"Travel pillow","store":"Example Shop","price":24.95,"currency":"USD"}}"# : "}")
    }

    func testAShopsPageGoesOnTheShoppingListOfTheNextTrip() async {
        MockURL.reply(200, Self.shopAnswer(product: true))
        let flow = SharePostFlow(service: live(), shared: [Self.shop])
        await flow.start()
        XCTAssertEqual(flow.purpose, .shopping)
        XCTAssertEqual(flow.trip?.title, "Rio", "The next trip, not a past one")
        XCTAssertEqual(flow.buyTitle, "Travel pillow")
        XCTAssertEqual(Amount.parse(flow.buyPrice), 24.95)
        XCTAssertEqual(flow.buyCurrency, "USD")
        flow.buyPrice = "abc"
        XCTAssertFalse(flow.canSave, "Not a price")
        flow.buyPrice = ""
        XCTAssertTrue(flow.canSave, "The price can stay out")
        flow.buyPrice = Amount.input(20); flow.buyQuantity = 2

        MockURL.reply(200, #"{"shopping":[]}"#)
        await flow.save()
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/5/shopping")
        XCTAssertEqual(MockURL.lastBody?["title"]?.string, "Travel pillow")
        XCTAssertEqual(MockURL.lastBody?["url"]?.string, Self.shop)
        XCTAssertEqual(MockURL.lastBody?["price"]?.number, 20)
        XCTAssertEqual(MockURL.lastBody?["qty"]?.number, 2)
        guard case .done(let s) = flow.phase else { return XCTFail("\(flow.phase)") }
        XCTAssertEqual(s.title, "Rio")
    }

    func testAPlaceSoldLikeAProductStaysAPlace() async {
        MockURL.reply(200, Self.shopAnswer(product: true, places: #"{"title":"Boat tour","kind":"activity"},{"title":"Harbour","kind":"activity"}"#, trip: "9").replacingOccurrences(of: "no_places", with: "ok"))
        let flow = SharePostFlow(service: live(), shared: [Self.shop])
        await flow.start()
        XCTAssertEqual(flow.purpose, .places)
        XCTAssertEqual(flow.tripId, 9)
        flow.choose(.shopping)
        XCTAssertEqual(flow.tripId, 9, "The trip that goes there")
        XCTAssertEqual(flow.buyTitle, "Travel pillow", "Ready when they switch")
    }

    /// Some shops refuse to be read, and older servers name no product: the person can still switch and type it.
    func testAPageWithoutAProductCanStillBeBought() async {
        MockURL.reply(200, Self.shopAnswer(product: false))
        let flow = SharePostFlow(service: live(), shared: [Self.shop])
        await flow.start()
        XCTAssertEqual(flow.purpose, .places)
        XCTAssertNil(flow.tripId)
        XCTAssertTrue(flow.canBuy)
        flow.choose(.shopping)
        XCTAssertEqual(flow.tripId, 5)
        XCTAssertFalse(flow.canSave, "What is it?")
        flow.buyTitle = "Pillow"
        XCTAssertTrue(flow.canSave)
        flow.choose(trip: 9); flow.choose(.places)
        XCTAssertEqual(flow.tripId, 9, "A trip picked by hand stays")

        MockURL.reply(200, Self.answer)
        let post = SharePostFlow(service: live(), shared: [Self.link])
        await post.start()
        XCTAssertFalse(post.canBuy, "A social post is never a shop")
    }

    /// The answer to the first try got lost, but the thing was saved: trying again finds it instead of adding a second.
    func testALostAnswerDoesNotAddTheThingTwice() async {
        MockURL.reply(200, Self.shopAnswer(product: true))
        let flow = SharePostFlow(service: live(), shared: [Self.shop])
        await flow.start()
        MockURL.reply(502, #"{"error":"Bad gateway"}"#)
        await flow.save()
        XCTAssertEqual(flow.phase, .choose)
        XCTAssertNotNil(flow.error)
        MockURL.reply(200, #"{"trip":{"id":5,"title":"Rio"},"members":[],"items":[],"photos":[],"travellers":[],"tasks":[],"shopping":[{"id":1,"title":"Travel pillow","bought":false}]}"#)
        await flow.save()
        XCTAssertEqual(MockURL.last?.httpMethod, "GET", "Looked, and added nothing")
        guard case .done = flow.phase else { return XCTFail("\(flow.phase)") }
    }

    func testWhatIsStillToBuy() async throws {
        let items = try Coders.decoder.decode([ShopItem].self, from: Data(#"""
        [{"id":1,"title":"A","price":10,"currency":"USD","qty":2,"bought":false},{"id":2,"title":"B","price":50,"currency":"BRL","bought":false},
         {"id":3,"title":"C","price":5,"currency":"EUR","bought":false},{"id":4,"title":"D","bought":false},{"id":5,"title":"E","price":9,"currency":"USD","bought":true},
         {"id":6,"title":"F","price":9,"currency":"USD","bought":false,"private":true},{"id":7,"title":"G","price":9,"currency":"USD","bought":false,"ai":"pending"}]
        """#.utf8))
        let t = ToBuy(items, rates: TripRates(to: "BRL", rates: ["USD": 5]))
        XCTAssertEqual(t.count, 4)
        XCTAssertEqual(t.unpriced, 1)
        XCTAssertEqual(t.total, 153.5, "R$50 and US$20 at 5 with IOF")
        XCTAssertEqual(t.unconverted, [.init(currency: "EUR", amount: 5)], "No rate: named, not counted")

        XCTAssertEqual(ShopLink.address(" https://www.amazon.com/dp/B0 "), "https://www.amazon.com/dp/B0")
        for no in ["", "pillow", "https://", "https://www", "https://www.", "see https://a.com/x"] { XCTAssertNil(ShopLink.address(no), no) }

        MockURL.reply(200, #"{"url":"https://a.com/x","title":"Pillow","store":"A","price":3.5,"currency":"EUR"}"#)
        let p = try await live().previewLink("https://a.com/x")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/shopping/preview")
        XCTAssertEqual(p.price, 3.5)
        let demo = try await DemoService().previewLink(Self.shop)
        XCTAssertEqual(demo.title, "Travel pillow")
    }

    /// A restaurant in Tokyo shared to a trip to Portugal.
    func testSaysWhenAPlaceIsInAnotherCountry() throws {
        let json = #"{"status":"ready","post":{"url":"u","network":"instagram"},"places":[{"title":"A","kind":"restaurant","countries":["JP"]},{"title":"B","countries":["ES","PT"]},{"title":"C"}],"trips":[{"id":1,"title":"Lisbon","countries":["PT"]},{"id":2,"title":"Somewhere"}]}"#
        let r = try Coders.decoder.decode(PostReading.self, from: Data(json.utf8))
        let en = Locale(identifier: "en")
        XCTAssertEqual(r.places[0].otherCountry(than: r.trips[0], en), "Japan")
        XCTAssertNil(r.places[1].otherCountry(than: r.trips[0], en), "It could be the trip's")
        XCTAssertNil(r.places[2].otherCountry(than: r.trips[0], en), "Nobody knows where it is")
        XCTAssertNil(r.places[0].otherCountry(than: r.trips[1], en), "The trip names no country")
        XCTAssertNil(r.places[0].otherCountry(than: nil, en), "A new trip")
    }
}
