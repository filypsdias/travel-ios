import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

/// The trip's suggestions (#32): what the server sends, what goes back, and the day as it was looked at.
final class SuggestionsTests: XCTestCase {
    func live() -> LiveService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return LiveService(server: URL(string: "https://trips.test")!, token: "demo-token", cache: OfflineCache(directory: dir), session: URLSession(configuration: config))
    }

    func testReadsTheServersSuggestions() async throws {
        let api = live()
        MockURL.reply(200, #"""
        {"on":true,"cards":[
          {"id":"c_1","kind":"weather","day":"2027-04-25","title":"Rain","body":"","status":"new","urgent":true,"checked_at":"2027-04-24T10:00:00.000Z","stamp":"ab12","can_undo":false,
           "action":{"type":"swap","label":"Swap","remove":[8],"add":[{"title":"Museum","notes":null}]}},
          {"id":"c_2","kind":"gaps","title":"No stay","body":"3 nights","status":"new","gaps":{"nights":[1,4],"missing":"hotel","days_to_go":5}},
          {"id":"c_3","kind":"rest","day":"2027-04-23","title":"A full day","body":"","status":"new","stamp":null}]}
        """#)
        let feed = try await api.cards(trip: 1)
        XCTAssertEqual(feed.on, true)
        XCTAssertEqual(feed.cards.count, 3)
        XCTAssertEqual(feed.cards[0].urgent, true)
        XCTAssertEqual(feed.cards[0].stamp, "ab12")
        XCTAssertEqual(feed.cards[0].checkedAt, "2027-04-24T10:00:00.000Z")
        // The nights come counted: the rest of that part is still read.
        XCTAssertEqual(feed.cards[1].gaps?.missing, "hotel")
        XCTAssertEqual(feed.cards[1].gaps?.daysToGo, 5)
        XCTAssertNil(feed.cards[1].gaps?.nights)
        XCTAssertEqual(feed.cards[2].kind, "rest")
        XCTAssertFalse(feed.cards[2].canApply)
    }

    func testSendsTheDayAsItWasSeen() async throws {
        let api = live()
        MockURL.reply(200, #"{"card":{"id":"c_1","kind":"weather","title":"Rain","body":"","status":"applied","can_undo":true}}"#)
        let done = try await api.applyCard(trip: 1, card: "c_1", stamp: "ab12")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/1/cards/c_1/apply")
        XCTAssertEqual(MockURL.lastBody, ["stamp": "ab12"])
        XCTAssertEqual(done.canUndo, true)

        MockURL.reply(409, #"{"error":"The plans of that day changed. Look at it again.","code":"plans_changed"}"#)
        do { _ = try await api.applyCard(trip: 1, card: "c_1", stamp: "old"); XCTFail("The day changed") } catch let e as APIError { XCTAssertEqual(e.reason, "plans_changed") }

        MockURL.reply(200, #"{"card":{"id":"c_1","kind":"weather","title":"Rain","body":"","status":"new"}}"#)
        let back = try await api.undoCard(trip: 1, card: "c_1")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/1/cards/c_1/undo")
        XCTAssertEqual(MockURL.last?.httpMethod, "POST")
        XCTAssertEqual(back.status, "new")

        MockURL.reply(200, #"{"on":false}"#)
        let on = try await api.setCards(trip: 1, on: false)
        XCTAssertFalse(on)
        XCTAssertEqual(MockURL.last?.httpMethod, "PUT")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/1/cards")
        XCTAssertEqual(MockURL.lastBody, ["on": .bool(false)])
    }

    func testTopicsAndQuietHours() async throws {
        let api = live()
        MockURL.reply(200, #"{"weather":true,"gaps":true,"morning":true,"closures":true,"rest":false,"quiet_from":22,"quiet_to":7}"#)
        let p = try await api.saveProactive(ProactivePrefs(rest: false, quietFrom: 22, quietTo: 7))
        XCTAssertEqual(MockURL.lastBody?["rest"], .bool(false))
        XCTAssertEqual(MockURL.lastBody?["closures"], .bool(true))
        XCTAssertEqual(MockURL.lastBody?["quiet_from"], .number(22))
        XCTAssertEqual(MockURL.lastBody?["quiet_to"], .number(7))
        XCTAssertEqual(p, ProactivePrefs(rest: false, quietFrom: 22, quietTo: 7))
        // A server from before: the usual hours, everything on. An hour that isn't one is the usual one.
        let old = try Coders.decoder.decode(ProactivePrefs.self, from: Data(#"{"weather":true,"quiet_from":31}"#.utf8))
        XCTAssertEqual(old, ProactivePrefs())
    }

    func testWhenThereIsNothingToSuggest() {
        func says(_ on: Bool?, _ today: String) -> Bool { TripCards.speaks(on: on, start: "2027-04-22", end: "2027-05-02", today: today) }
        XCTAssertFalse(says(true, "2027-04-12"))
        XCTAssertTrue(says(true, "2027-04-13"))
        XCTAssertTrue(says(true, "2027-05-02"))
        XCTAssertFalse(says(true, "2027-05-03"))
        XCTAssertTrue(says(false, "2027-01-01"), "There's always a way to turn them on again")
        XCTAssertFalse(says(false, "2027-05-03"))
        XCTAssertFalse(says(nil, "2027-04-20"), "Not known yet, or an older server")
        XCTAssertFalse(TripCards.speaks(on: false, start: nil, end: nil))
    }

    func testTheDayAndWhatChangedInIt() {
        let a = Item(id: 1, kind: .activity, status: .planned, title: "Beach", startDate: "2027-04-25", startTime: "09:00")
        let late = Item(id: 2, kind: .food, status: .booked, title: "Dinner", startDate: "2027-04-25", startTime: "19:00")
        let idea = Item(id: 3, kind: .activity, status: .idea, title: "Park", startDate: "2027-04-25")
        let off = Item(id: 4, kind: .activity, status: .cancelled, title: "Zoo", startDate: "2027-04-25")
        let other = Item(id: 5, kind: .activity, status: .planned, title: "Museum", startDate: "2027-04-26")
        XCTAssertEqual(SuggestionDay.plans([idea, late, off, other, a], on: "2027-04-25").map(\.id), [1, 2, 3])
        XCTAssertEqual(SuggestionDay.plans([a], on: nil), [])
        var moved = other; moved.startDate = "2027-04-25"
        var renamed = a; renamed.title = "Beach and lunch"
        XCTAssertEqual(SuggestionDay.news([renamed, late, moved], since: [a, late, other], on: "2027-04-25").map(\.id), [1, 5])
    }

    func testDemoDayThatChangesMeanwhile() async throws {
        let demo = DemoService(today: Fmt.date("2027-04-14")!, suggestions: true)
        let cards = try await demo.cards(trip: 1).cards
        XCTAssertTrue(cards.contains { $0.kind == "rest" })
        let rain = try XCTUnwrap(cards.first { $0.kind == "weather" })
        let before = try await demo.trip(1).items
        do { _ = try await demo.applyCard(trip: 1, card: rain.id, stamp: rain.stamp); XCTFail("The day changed") } catch let e as APIError { XCTAssertEqual(e.reason, "plans_changed") }
        let now = try await demo.trip(1).items
        XCTAssertEqual(SuggestionDay.news(now, since: before, on: rain.day).map(\.title), ["Lunch with Grandma"])
        _ = try await demo.applyCard(trip: 1, card: rain.id, stamp: rain.stamp)

        let on = try await demo.setCards(trip: 1, on: false)
        XCTAssertFalse(on)
        let quiet = try await demo.cards(trip: 1)
        XCTAssertEqual(quiet, TripCards(cards: [], on: false))
    }
}
