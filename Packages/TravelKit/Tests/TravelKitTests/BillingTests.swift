import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

final class BillingTests: XCTestCase {
    var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        AIConsentGate.shared.ask = nil; PlanGate.shared.ask = nil
        PlanNeed.words = { _ in nil }
    }
    override func tearDown() async throws { PlanGate.shared.ask = nil; PlanNeed.words = { _ in nil } }

    func live() -> LiveService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        return LiveService(server: URL(string: "https://travel.example.com")!, token: "demo-token", cache: OfflineCache(directory: dir), session: URLSession(configuration: config))
    }

    static let need = #"{"error":"You've used your 10 free AI requests.","code":"plan_limit","feature":"ai","trip_id":3,"limit":10,"left":0,"needs":1,"source":"free","resets_at":null}"#
    static let overview = #"""
    {"enabled":true,"live":false,"web_checkout":true,"web_manage":false,"currency":"BRL","products":[
      {"id":"trip_pass","available":true,"interval":null,"amount_minor":2990,"currency":"BRL","apple_product_id":"com.example.pass","ai":500,"photo_bytes":5368709120,"grace_days":7},
      {"id":"annual","available":true,"interval":"year","amount_minor":8990,"currency":"BRL","apple_product_id":"","ai":300,"photo_bytes":5368709120,"grace_days":null},
      {"id":"price_watch","available":false,"interval":"month","amount_minor":1990,"currency":"BRL","apple_product_id":"com.example.watch","ai":null,"photo_bytes":null,"grace_days":null}],
     "free":{"ai":10,"imports":1,"photo_bytes":209715200},"annual":null,"price_watch":null,"own_ai":false,
     "ai":{"source":"free","used":2,"limit":10,"left":8,"resets_at":null},
     "purchases":[{"id":1,"product":"trip_pass","provider":"stripe","test":true,"trip_id":null,"trip_title":null,"status":"active","purchased_at":"2026-12-20T10:00:00Z","until":"2028-01-01T00:00:00Z","renews":false,"unused":true}]}
    """#

    func testReadsTheOverviewAndHidesWhatIsNotForSale() async throws {
        MockURL.reply(200, Self.overview)
        let b = try await live().billing()
        XCTAssertEqual(MockURL.last?.url?.path, "/api/billing")
        XCTAssertEqual(b.onSale(PlanID.tripPass)?.appleProductId, "com.example.pass")
        XCTAssertNil(b.onSale(PlanID.priceWatch), "Price Watch can't be bought until the tracker exists")
        XCTAssertNil(b.onSale(PlanID.annual), "no App Store product, nothing to buy")
        XCTAssertEqual(b.unusedPass?.id, 1)
        XCTAssertEqual(b.ai?.left, 8)
        MockURL.reply(200, #"{"enabled":false}"#)
        let off = try await live().billing()
        XCTAssertFalse(off.enabled); XCTAssertNil(off.onSale(PlanID.tripPass))
    }

    func testSendsWhatTheAppStoreSigned() async throws {
        MockURL.reply(200, #"{"token":"6f0a2a5e-6a43-4b0c-9a54-3f1c2f6f7a11"}"#)
        let token = try await live().appleIntent(product: PlanID.tripPass, trip: 3, environment: "Sandbox")
        XCTAssertEqual(token, UUID(uuidString: "6F0A2A5E-6A43-4B0C-9A54-3F1C2F6F7A11"))
        XCTAssertEqual(MockURL.last?.url?.path, "/api/billing/apple/intent")
        XCTAssertEqual(MockURL.lastBody, .object(["product": .string("trip_pass"), "trip_id": .number(3), "environment": .string("Sandbox")]))
        MockURL.reply(200, Self.overview)
        _ = try await live().applePurchase(transaction: "a.b.c", renewal: nil)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/billing/apple")
        XCTAssertEqual(MockURL.lastBody, .object(["transaction": .string("a.b.c")]))
        _ = try await live().usePass(1, trip: 3)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/billing/passes/1")
    }

    func testSaysWhatAPlanMeansBeforePaying() async throws {
        MockURL.reply(200, #"{"product":"trip_pass","amount_minor":2990,"currency":"BRL","interval":null,"trip":{"id":3,"title":"NY"},"blocked":{"code":"already_covered","via":"annual","until":"2028-01-01T00:00:00Z","mine":false,"by":"Ana"},"renews_at":null,"until":null}"#)
        let q = try await live().billingQuote(product: PlanID.tripPass, trip: 3)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/billing/quote")
        XCTAssertEqual(MockURL.last?.url?.query, "product=trip_pass&trip_id=3")
        XCTAssertEqual(q?.blocked, .init(code: "already_covered", until: "2028-01-01T00:00:00Z", mine: false, by: "Ana"))

        MockURL.reply(200, #"{"product":"annual","interval":"year","trip":null,"blocked":null,"renews_at":"2027-12-23T10:00:00Z","until":null}"#)
        let year = try await live().billingQuote(product: PlanID.annual, trip: nil)
        XCTAssertEqual(MockURL.last?.url?.query, "product=annual")
        XCTAssertEqual(year?.renewsAt, "2027-12-23T10:00:00Z"); XCTAssertNil(year?.blocked)

        // A server that can't say yet, and one that refuses for another reason.
        MockURL.reply(404, #"{"error":"Not found."}"#)
        let none = try await live().billingQuote(product: PlanID.annual, trip: nil)
        XCTAssertNil(none)
        MockURL.reply(403, #"{"error":"Plans aren't available yet.","code":"feature_off"}"#)
        do { _ = try await live().billingQuote(product: PlanID.annual, trip: nil); XCTFail("refused") } catch let e as APIError { XCTAssertEqual(e.status, 403) }
    }

    func testTheDemoNeverSellsATripTwice() {
        var d = DemoPlans()
        XCTAssertEqual(d.quote(product: PlanID.tripPass, trip: 1, tripEnds: "2028-01-20T23:59:59Z").until, "2028-01-20T23:59:59Z")
        XCTAssertNotNil(d.quote(product: PlanID.annual, trip: nil, tripEnds: nil).renewsAt)
        d.purchases = [Purchase(id: 1, product: PlanID.tripPass, provider: "apple", tripId: 1, status: "active", until: "2028-01-20T23:59:59Z")]
        XCTAssertEqual(d.quote(product: PlanID.tripPass, trip: 1, tripEnds: nil).blocked?.code, "already_covered")
        XCTAssertNil(d.quote(product: PlanID.tripPass, trip: 2, tripEnds: nil).blocked)
        XCTAssertNil(d.quote(product: PlanID.annual, trip: nil, tripEnds: nil).blocked)
    }

    func testAPlanNeededIsOfferedOnceThenRetried() async throws {
        let asked = Asked()
        PlanGate.shared.ask = { need in asked.add(need); return true }
        MockURL.reply(200, #"{"reply":"Zoo day","actions":[]}"#); MockURL.queue(402, Self.need)
        let r = try await live().ask(trip: 3, messages: [ChatMessage(role: "user", content: "Day 3?")])
        XCTAssertEqual(r.reply, "Zoo day")
        XCTAssertEqual(asked.all, [PlanNeed(code: "plan_limit", feature: "ai", tripId: 3, limit: 10, left: 0, needs: 1, source: "free")])

        // Still refused after the sheet: the error, not a second sheet.
        MockURL.reply(402, Self.need)
        do { _ = try await live().ask(trip: 3, messages: []); XCTFail("refused") }
        catch let e as APIError { XCTAssertEqual(e.status, 402); XCTAssertEqual(e.plan?.feature, "ai"); XCTAssertEqual(e.message, "You've used your 10 free AI requests.") }
        XCTAssertEqual(asked.all.count, 2)

        // Closed without a plan: the error in the app's words. What loads by itself never opens the sheet.
        PlanGate.shared.ask = { need in asked.add(need); return false }
        PlanNeed.words = { "Words for \($0.feature ?? "")" }
        do { _ = try await live().ask(trip: 3, messages: []); XCTFail("refused") }
        catch let e as APIError { XCTAssertEqual(e.message, "Words for ai") }
        XCTAssertEqual(asked.all.count, 3)
        do { _ = try await live().trip(3); XCTFail("refused") } catch let e as APIError { XCTAssertNotNil(e.plan) }
        XCTAssertEqual(asked.all.count, 3)
    }

    func testAPlannerJobSaysItNeedsAPlan() {
        let j = LiveService.job(Data(#"{"job":"j_1","status":"failed","error":"You've used your 10 free AI requests.","http":402,"code":"plan_limit","feature":"ai","limit":10,"left":0,"source":"free"}"#.utf8))
        XCTAssertEqual(j.failure?.plan?.limit, 10)
        XCTAssertNil(LiveService.job(Data(#"{"job":"j_1","status":"failed","error":"x","http":429,"code":"ai_limit"}"#.utf8)).failure?.plan)
    }

    func testOfflineCopyFollowsThePlan() async throws {
        let api = live(), cache = OfflineCache(directory: dir)
        func trip(_ plan: String) -> String {
            #"{"trip":{"id":3,"title":"NY","destinations":"New York","start_date":"2028-01-10","end_date":"2028-01-20","role":"owner"},"members":[],"items":[],"photos":[],"travellers":[],"tasks":[],"passes":[]\#(plan)}"#
        }
        func plan(_ on: Bool) -> String {
            #","plan":{"covered":\#(on),"via":null,"until":null,"features":{"import":\#(on),"offline":\#(on),"live_flights":\#(on),"passes":\#(on),"reminders":\#(on),"templates":\#(on),"review":\#(on)},"own_ai":false,"ai":{"source":"free","used":1,"limit":10,"left":9,"resets_at":null},"imports":{"used":0,"limit":1},"photos":{"used_bytes":10,"limit_bytes":200}}"#
        }
        MockURL.reply(200, trip(""))
        let off = try await api.trip(3)
        XCTAssertNil(off.plan); XCTAssertNotNil(cache.load(key: "trip-3"), "payments off: kept as always")

        MockURL.reply(200, trip(plan(false)))
        let free = try await api.trip(3)
        XCTAssertEqual(free.plan?.features.liveFlights, false); XCTAssertEqual(free.plan?.imports?.limit, 1)
        XCTAssertNil(cache.load(key: "trip-3"))
        MockURL.fail = true
        defer { MockURL.fail = false }
        do { _ = try await api.trip(3); XCTFail("offline") }
        catch let e as APIError { XCTAssertEqual(e.plan?.feature, "offline"); XCTAssertEqual(e.status, -1) }

        MockURL.fail = false
        MockURL.reply(200, trip(plan(true)))
        _ = try await api.trip(3)
        MockURL.fail = true
        let saved = try await api.trip(3)
        XCTAssertEqual(saved.plan?.covered, true)
    }

    func testDemoSellsNothingUnlessAsked() async throws {
        let off = DemoService()
        let me = try await off.me(), b = try await off.billing(), t = try await off.trip(1)
        XCTAssertEqual(me.payments, false); XCTAssertFalse(b.enabled); XCTAssertNil(t.plan)
    }

    func testDemoPurchaseUnlocksTheTrip() async throws {
        let demo = DemoService(plans: true)
        let id = try await demo.trips()[0].id
        let before = try await demo.trip(id)
        XCTAssertEqual(before.plan?.covered, false)
        let quiet = try await demo.suggestTasks(trip: id)
        XCTAssertEqual(quiet.planRequired, true)
        do { _ = try await demo.ask(trip: id, messages: []); XCTFail("needs a plan") } catch let e as APIError { XCTAssertEqual(e.plan?.tripId, id) }
        let token = try await demo.appleIntent(product: PlanID.tripPass, trip: id, environment: "Xcode")
        let payload = Data(#"{"productId":"com.filypsdias.tripola.trippass","appAccountToken":"\#(token.uuidString)"}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let b = try await demo.applePurchase(transaction: "h.\(payload).s", renewal: nil)
        XCTAssertEqual(b.purchases?.first?.tripId, id)
        let after = try await demo.trip(id)
        XCTAssertEqual(after.plan?.covered, true); XCTAssertEqual(after.plan?.ai.limit, 500)
        do { _ = try await demo.applePurchase(transaction: "nope", renewal: nil); XCTFail("not a purchase") } catch {}
    }

    func testDemoUsesAPassBoughtWithoutATrip() async throws {
        let demo = DemoService(plans: true)
        let trip = try await demo.trips()[0]
        let token = try await demo.appleIntent(product: PlanID.tripPass, trip: nil, environment: "Xcode")
        let payload = Data(#"{"productId":"com.filypsdias.tripola.trippass","appAccountToken":"\#(token.uuidString)"}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let bought = try await demo.applePurchase(transaction: "h.\(payload).s", renewal: nil)
        let pass = try XCTUnwrap(bought.purchases?.first)
        XCTAssertEqual(pass.unused, true)
        let used = try await demo.usePass(pass.id, trip: trip.id)
        XCTAssertEqual(used.purchases?.first?.unused, false); XCTAssertEqual(used.purchases?.first?.tripTitle, trip.title)
        let after = try await demo.trip(trip.id)
        XCTAssertEqual(after.plan?.covered, true)
        do { _ = try await demo.usePass(pass.id, trip: trip.id); XCTFail("it is used now") } catch let e as APIError { XCTAssertEqual(e.status, 404) }
    }
}

/// What the plans sheet was asked for.
final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var needs: [PlanNeed] = []
    func add(_ n: PlanNeed) { lock.lock(); needs.append(n); lock.unlock() }
    var all: [PlanNeed] { lock.lock(); defer { lock.unlock() }; return needs }
}
