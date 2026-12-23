import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

final class PriceWatchTests: XCTestCase {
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

    static let watch = #"""
    {"id":7,"from":"BSB","to":"LIS","from_city":"Brasília","to_city":"Lisbon","depart":"2027-04-22","return":"2027-05-02","flex":3,"adults":2,"child_ages":[2],"bags":1,
     "target":5200,"currency":"BRL","alert_target":true,"alert_drop":false,"drop_percent":10,"push":true,"email":false,"status":"active","state":"ok","muted_until":null,
     "last":{"at":"2026-12-22T09:00:00.000Z","total":5089.9,"airline":"Sample Air","depart":"2027-04-23","return":"2027-05-02","bags_included":false,"url":"https://example.com/fare"},
     "last_try_at":"2026-12-22T09:00:00.000Z","last_failed":false,"created_at":"2026-12-01T09:00:00.000Z","history":[{"at":"2026-12-22T09:00:00.000Z","total":5089.9,"airline":"Sample Air","depart":"2027-04-23","return":"2027-05-02","bags_included":false,"url":"https://example.com/fare"}]}
    """#

    func testReadsTheRoutes() async throws {
        MockURL.reply(200, #"{"available":true,"subscribed":true,"limit":3,"active":1,"currencies":["BRL","USD"],"can_push":true,"watches":[\#(Self.watch)]}"#)
        let l = try await live().priceWatches()
        XCTAssertEqual(MockURL.last?.url?.path, "/api/price-watches"); XCTAssertEqual(MockURL.last?.httpMethod, "GET")
        XCTAssertTrue(l.canPush); XCTAssertFalse(l.full)
        let w = l.watches[0]
        XCTAssertEqual(w.route, "BSB → LIS"); XCTAssertEqual(w.people, 3); XCTAssertEqual(w.return, "2027-05-02")
        XCTAssertEqual(w.gap, -110.1); XCTAssertTrue(w.hit); XCTAssertTrue(w.otherDates); XCTAssertTrue(w.bagsCostExtra); XCTAssertTrue(w.hasAlerts)
        XCTAssertEqual(w.last?.link?.host, "example.com")
        XCTAssertTrue(((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).isEmpty, "a price isn't kept on the phone")
    }

    func testCallsTheServer() async throws {
        MockURL.reply(200, #"{"watch":\#(Self.watch),"limit_reached":false}"#)
        _ = try await live().priceWatch(7)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/price-watches/7")
        _ = try await live().addPriceWatch(["from": "BSB"])
        XCTAssertEqual(MockURL.last?.url?.path, "/api/price-watches"); XCTAssertEqual(MockURL.last?.httpMethod, "POST")
        _ = try await live().savePriceWatch(7, ["push": false])
        XCTAssertEqual(MockURL.last?.httpMethod, "PATCH"); XCTAssertEqual(MockURL.lastBody, ["push": false])
        _ = try await live().stopPriceWatch(7)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/price-watches/7/stop")
        _ = try await live().startPriceWatch(7)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/price-watches/7/start")
        _ = try await live().mutePriceWatch(7, on: true)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/price-watches/7/mute"); XCTAssertEqual(MockURL.lastBody, ["on": true])
        MockURL.reply(200, #"{"ok":true}"#)
        try await live().deletePriceWatch(7)
        XCTAssertEqual(MockURL.last?.httpMethod, "DELETE")
    }

    func testTheFieldTheServerRefused() async throws {
        MockURL.reply(400, #"{"error":"Choose an airport from the list.","code":"bad_watch","field":"to"}"#)
        do { _ = try await live().addPriceWatch(["from": "BSB"]); XCTFail("refused") }
        catch let e as APIError { XCTAssertEqual(e.reason, "bad_watch"); XCTAssertEqual(e.field.flatMap(WatchDraft.Field.init), .to) }
    }

    func testOnlyASecureLinkOpens() {
        XCTAssertNil(PriceWatch.Check(at: "", total: 1, url: "http://example.com").link)
        XCTAssertNil(PriceWatch.Check(at: "", total: 1, url: "javascript:alert(1)").link)
        XCTAssertNil(PriceWatch.Check(at: "", total: 1).link)
    }

    func testHistoryIsOnlyWhatWasFound() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func check(_ days: Double, _ total: Double) -> PriceWatch.Check { .init(at: DemoPriceWatch.stamp(now.addingTimeInterval(-days * 86400)), total: total) }
        var w = PriceWatch(id: 1, from: "BSB", to: "LIS", depart: "2027-04-22", target: 95, currency: "BRL", history: [check(20, 300), check(6, 120), check(2, 100), check(0, 110)])
        let week = PriceHistory(w, all: false, now: now)!, all = PriceHistory(w, all: true, now: now)!
        XCTAssertTrue(week.hasSpans); XCTAssertEqual(week.points.map(\.check.total), [120, 100, 110]); XCTAssertEqual(all.points.count, 4)
        XCTAssertEqual(week.low, 100); XCTAssertEqual(all.high, 300)
        XCTAssertTrue(week.showsTarget); XCTAssertLessThan(week.scale(target: 95).lowerBound, 95); XCTAssertGreaterThan(week.scale(target: 95).upperBound, 120)
        XCTAssertEqual(week.nearest(now.addingTimeInterval(-2.4 * 86400))?.check.total, 100)
        w.target = 5
        XCTAssertFalse(PriceHistory(w, all: false, now: now)!.showsTarget, "a far target would flatten the line")
        w.history = [check(9, 100)]
        XCTAssertFalse(PriceHistory(w, all: false, now: now)!.hasSpans); XCTAssertEqual(PriceHistory(w, all: false, now: now)!.points.count, 1)
        w.history = []
        XCTAssertNil(PriceHistory(w, all: true, now: now))
    }

    func testTheFormSaysWhatIsMissing() {
        var d = WatchDraft(currency: "BRL")
        XCTAssertEqual(d.missing, .from)
        d.from = "BSB"; XCTAssertEqual(d.missing, .to)
        d.to = "BSB"; XCTAssertEqual(d.missing, .to, "the same airport twice")
        d.to = "LIS"; d.back = "2020-01-01"; XCTAssertEqual(d.missing, .back)
        d.oneWay = true; d.ages = [nil]; XCTAssertEqual(d.missing, .ages)
        d.ages = [2]; XCTAssertEqual(d.missing, .target)
        d.target = "0"; XCTAssertEqual(d.missing, .target)
        d.target = "5200"; XCTAssertNil(d.missing)
        XCTAssertEqual(d.body["return"], .null); XCTAssertEqual(d.body["child_ages"], .array([.number(2)])); XCTAssertEqual(d.body["target"], .number(5200))
        XCTAssertNil(d.body["name"])
    }

    func testStartsWithWhatTheTripKnows() async throws {
        let demo = DemoService()
        var full = try await demo.trip(1)
        for i in full.items.indices where full.items[i].kind == .flight { full.items[i].details = ["from": "bsb", "to": "MIA"] }
        var d = WatchDraft(currency: "USD")
        d.fill(from: full, currencies: ["USD", "BRL"])
        XCTAssertEqual(d.from, "BSB"); XCTAssertEqual(d.to, "MIA")
        XCTAssertEqual(d.total, full.travellers.count); XCTAssertFalse(d.ages.isEmpty); XCTAssertFalse(d.ages.contains(nil))
        XCTAssertGreaterThanOrEqual(d.depart, Fmt.today())
    }

    func testTheDemo() async throws {
        let plain = try await DemoService().priceWatches()
        XCTAssertFalse(plain.available, "the demo people see has no Price Watch and no prices"); XCTAssertTrue(plain.watches.isEmpty)
        let me = try await DemoService().me(); XCTAssertNotEqual(me.priceWatch, true)

        let offer = try await DemoService(plans: true).priceWatches()
        XCTAssertTrue(offer.available); XCTAssertFalse(offer.subscribed)

        let demo = DemoService(priceWatch: true)
        var l = try await demo.priceWatches()
        XCTAssertTrue(l.subscribed); XCTAssertEqual(l.active, 2); XCTAssertNil(l.watches[0].history)
        let covered = try await demo.trip(1).plan?.covered
        XCTAssertNotEqual(covered, true, "Price Watch unlocks nothing else")
        let first = try await demo.priceWatch(951)
        XCTAssertEqual(first.history?.count, 14); XCTAssertTrue(first.hit)
        var d = WatchDraft(currency: "BRL"); d.from = "BSB"; d.to = "MIA"; d.target = "3000"
        let third = try await demo.addPriceWatch(d.body), fourth = try await demo.addPriceWatch(d.body)
        XCTAssertEqual(third.state, "pending"); XCTAssertEqual(fourth.state, "draft", "a fourth route waits as a draft")
        do { _ = try await demo.startPriceWatch(fourth.id); XCTFail("full") } catch let e as APIError { XCTAssertEqual(e.reason, "watch_limit") }
        let stopped = try await demo.stopPriceWatch(951); XCTAssertEqual(stopped.state, "stopped"); XCTAssertEqual(stopped.history?.count, 14)
        let started = try await demo.startPriceWatch(fourth.id); XCTAssertTrue(started.isActive)
        let muted = try await demo.mutePriceWatch(third.id, on: true); XCTAssertNotNil(muted.mutedUntil)
        var e = WatchDraft(try await demo.priceWatch(952)); e.adults = 2
        let old = try await demo.priceWatch(952); XCTAssertTrue(e.changesFlights(of: old)); XCTAssertFalse(WatchDraft(old).changesFlights(of: old))
        let other = try await demo.savePriceWatch(952, e.body); XCTAssertEqual(other.history, [], "other flights start a new history")
        d.to = "XXX"
        do { _ = try await demo.addPriceWatch(d.body); XCTFail("no such airport") } catch let e as APIError { XCTAssertEqual(e.field, "to") }
        try await demo.deletePriceWatch(952)
        l = try await demo.priceWatches(); XCTAssertEqual(l.watches.count, 3)
    }

    func testAnAlertPointsAtItsRoute() async throws {
        MockURL.reply(200, #"{"item":{"id":5,"type":"price-watch","title":"BSB → LIS","body":"R$ 5.090","trip_id":null,"trip_title":null,"section":null,"arg":null,"data":{"watch_id":7},"created_at":"2026-12-22T09:00:00Z","expires_at":"2026-12-29T09:00:00Z","read":false}}"#)
        let i = try await live().inboxItem(5)
        XCTAssertEqual(i.watchId, 7)
    }
}
