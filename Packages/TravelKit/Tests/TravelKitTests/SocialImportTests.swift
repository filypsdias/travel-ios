import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

/// Import from social media inside a trip: the link check and every step of the flow.
@MainActor
final class SocialImportTests: XCTestCase {
    static let link = "https://www.instagram.com/p/abc/"
    static let trips = #"{"trips":[{"id":3,"title":"Miami","role":"owner"},{"id":5,"title":"Rio","role":"editor"},{"id":7,"title":"Theirs","role":"viewer"}]}"#

    func live() -> LiveService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return LiveService(server: URL(string: "https://travel.example.com")!, token: "demo-token", cache: OfflineCache(directory: dir), session: URLSession(configuration: config))
    }

    /// A flow with the link pasted and the trips loaded, started from a trip that isn't the one the server suggests.
    func flow(_ source: Int = 5) async -> SocialImportFlow {
        let f = SocialImportFlow(service: live(), trip: source)
        MockURL.reply(200, Self.trips)
        await f.loadTrips()
        f.input = Self.link
        return f
    }

    override func setUp() async throws { AIConsentGate.shared.ask = nil }

    func testOnlyOnePublicPostLink() {
        for ok in ["https://www.instagram.com/p/C1_a-b/?igsh=x", "https://instagram.com/reel/abc", "https://vm.tiktok.com/ZMabc/",
                   "https://www.tiktok.com/@a.b/video/123", "https://x.com/someone/status/42", " https://twitter.com/i/web/status/42 "] {
            XCTAssertNotNil(PostLink.check(ok), ok)
        }
        for bad in ["", "instagram.com/p/abc", "https://www.instagram.com/someone/", "https://instagram.com.evil.com/p/abc", "https://user@x.com/a/status/1",
                    "https://x.com:8080/a/status/1", "https://x.com/a/status/1 https://x.com/a/status/2", "https://www.youtube.com/watch?v=1", "see https://x.com/a/status/1"] {
            XCTAssertNil(PostLink.check(bad), bad)
        }
    }

    func testMeTurnsTheEntryOnAndOff() async throws {
        let user = #"{"id":1,"email":"a@example.com","name":"A"}"#
        MockURL.reply(200, "{\"user\":\(user),\"shared_posts\":true}")
        _ = try await live().me()
        XCTAssertTrue(SocialImportSwitch.on)
        // A server from before the field.
        MockURL.reply(200, "{\"user\":\(user)}")
        _ = try await live().me()
        XCTAssertFalse(SocialImportSwitch.on)
    }

    func testReadChooseAndSaveToTheTripItStartedFrom() async throws {
        let f = await flow()
        XCTAssertEqual(f.trips.map(\.id), [3, 5])
        MockURL.reply(200, SharedPostTests.answer)
        await f.read()
        XCTAssertEqual(f.step, .review)
        XCTAssertEqual(f.tripId, 5, "not the server's suggestion")
        XCTAssertEqual(f.count, 2)
        f.toggle(f.places[1])
        MockURL.reply(500, #"{"error":"Oops"}"#)
        await f.save()
        XCTAssertEqual(f.step, .review)
        XCTAssertEqual(f.saveError, .unsure)
        let key = MockURL.lastBody?["key"]?.string
        MockURL.reply(200, SharedPostTests.saved)
        await f.save()
        XCTAssertEqual(MockURL.lastBody?["key"]?.string, key)
        XCTAssertEqual(MockURL.lastBody?["trip_id"]?.number, 5)
        XCTAssertNil(MockURL.lastBody?["new_trip"])
        XCTAssertEqual(MockURL.lastBody?["places"]?.array?.count, 1)
        guard case .saved = f.step else { return XCTFail("not saved") }
        f.another()
        XCTAssertEqual(f.step, .link)
        XCTAssertEqual(f.input, "")
        XCTAssertEqual(f.tripId, 5)
    }

    func testBackKeepsTheReadingUntilTheLinkChanges() async {
        let f = await flow()
        MockURL.reply(200, SharedPostTests.answer)
        await f.read()
        f.toggle(f.places[0])
        f.back()
        MockURL.reply(500, "{}")
        await f.read()
        XCTAssertEqual(f.step, .review)
        XCTAssertEqual(f.count, 1)
        f.toggle(f.places[1])
        XCTAssertFalse(f.canSave, "nothing ticked")
        f.input = Self.link + "x"
        XCTAssertNil(f.reading)
    }

    func testAPostThatCantBeReadTakesATypedPlace() async {
        let f = await flow()
        MockURL.reply(200, SharedPostTests.empty)
        await f.read()
        XCTAssertEqual(f.step, .problem(.unreadable))
        XCTAssertTrue(f.places.isEmpty, "the post itself isn't a place")
        XCTAssertFalse(f.canSave)
        f.name = " South Pointe Park "
        MockURL.reply(200, SharedPostTests.saved)
        await f.save()
        XCTAssertEqual(MockURL.lastBody?["places"]?.array?.first?["title"]?.string, "South Pointe Park")
        XCTAssertEqual(MockURL.lastBody?["places"]?.array?.first?["kind"]?.string, "activity")
    }

    func testRefusals() async {
        let f = await flow()
        MockURL.reply(403, #"{"error":"Agree first","code":"ai_consent_required"}"#)
        await f.read()
        XCTAssertEqual(f.step, .problem(.aiOff))
        f.back()
        MockURL.reply(403, #"{"error":"Off","code":"feature_off"}"#)
        await f.read()
        XCTAssertEqual(f.step, .problem(.featureOff))
        f.name = "A"
        XCTAssertFalse(f.canSave)
        f.back()
        f.enterByHand()
        // Write access taken away meanwhile: pick another trip and confirm again.
        MockURL.reply(200, #"{"trips":[{"id":3,"title":"Miami","role":"owner"}]}"#)
        MockURL.queue(403, #"{"error":"Viewers can't add"}"#)
        await f.save()
        XCTAssertEqual(f.step, .manual)
        XCTAssertEqual(f.saveError, .chooseTrip)
        XCTAssertNil(f.tripId)
        XCTAssertFalse(f.canSave)
        f.choose(trip: 3)
        XCTAssertNil(f.saveError)
        XCTAssertTrue(f.canSave)
    }
}
