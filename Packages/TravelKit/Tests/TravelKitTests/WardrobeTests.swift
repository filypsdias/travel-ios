import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

final class WardrobeTests: XCTestCase {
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

    static let item = #"{"id":4,"trip_id":3,"name":"Blue shirt","person":"Ana","category":"top","keep":false,"use_ai":true,"ai_state":"waiting","details":null,"photo":"/wardrobe/4/photo?v=7","created_at":"2026-12-22T10:00:00Z"}"#
    static let plan = #"""
    {"id":9,"traveller_id":12,"traveller":"Ana","age":4,"source":"rules","activities":["park"],"laundry_days":5,"use_wardrobe":true,
     "days":[{"date":"2027-04-22","title":"Park day","why":"Light clothes.","items":[{"name":"Blue shirt","id":4,"kind":"top"},{"name":"Shorts","id":null}],"weather":{"high_c":29.6,"low_c":22.2,"condition":"clear","precip_pct":10}},
             {"date":"2027-04-23","title":"Easy day","why":"Layers.","items":[],"weather":null}],
     "pack":[{"name":"Blue shirt","qty":1,"id":4,"on_list":false,"packed":false},{"name":"Shorts","qty":3,"id":null,"on_list":true,"packed":true},{"name":"Pyjamas","qty":2,"id":null,"on_list":false,"packed":false}],
     "added":0,"stale":false,"updated_at":"2026-12-22T10:00:00Z"}
    """#

    func testReadsTheWardrobe() async throws {
        MockURL.reply(200, #"{"items":[\#(Self.item)],"max":60,"keep_days":30,"allowed":true,"plans":[\#(Self.plan)]}"#)
        let w = try await live().wardrobe(trip: 3)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/wardrobe")
        XCTAssertEqual(w.keepDays, 30); XCTAssertTrue(w.allowed)
        XCTAssertEqual(w.items[0].kind, .top); XCTAssertTrue(w.items[0].needsReading)
        let p = w.plans[0]
        XCTAssertEqual(p.days[0].degrees, "22–30°"); XCTAssertNil(p.days[1].degrees)
        XCTAssertEqual(p.days[0].items[0].id, 4)
        XCTAssertEqual(p.toPack, [0, 2], "what's on the list can't be ticked again")
        XCTAssertTrue(((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).isEmpty, "no copy of it stays on the phone")
    }

    func testClothesAndPhotos() async throws {
        MockURL.reply(200, #"{"item":\#(Self.item)}"#)
        let i = try await live().addClothes(trip: 3, ["name": "Blue shirt", "use_ai": true, "image": "data:image/jpeg;base64,AA=="])
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/wardrobe"); XCTAssertEqual(MockURL.last?.httpMethod, "POST")
        XCTAssertEqual(MockURL.lastBody?["use_ai"], .bool(true))
        _ = try await live().readClothes(i.id)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/wardrobe/4/read")
        _ = try await live().updateClothes(i.id, ["use_ai": false])
        XCTAssertEqual(MockURL.last?.httpMethod, "PATCH")
        MockURL.reply(200, "jpeg")
        let photo = try await live().clothesPhoto(i.photo!)
        XCTAssertEqual(photo, Data("jpeg".utf8))
        XCTAssertEqual(MockURL.last?.url?.absoluteString, "https://travel.example.com/wardrobe/4/photo?v=7")
        XCTAssertTrue(((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).isEmpty, "a photo isn't saved on the phone")
        MockURL.reply(200, #"{"ok":true}"#)
        try await live().removeClothes(4)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/wardrobe/4"); XCTAssertEqual(MockURL.last?.httpMethod, "DELETE")
        try await live().clearWardrobe()
        XCTAssertEqual(MockURL.last?.url?.path, "/api/wardrobe")
    }

    func testOutfitsAndPacking() async throws {
        MockURL.reply(200, #"{"plan":\#(Self.plan)}"#)
        _ = try await live().planOutfits(trip: 3, ["traveller_id": 12, "ai": false])
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/outfits")
        _ = try await live().anotherOutfit(trip: 3, plan: 9, date: "2027-04-22")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/outfits/9/another")
        XCTAssertEqual(MockURL.lastBody, ["date": "2027-04-22"])
        MockURL.reply(200, #"{"added":2,"plan":\#(Self.plan),"tasks":[{"id":1,"list":"packing","title":"Pyjamas ×2 · Ana","done":false}]}"#)
        let r = try await live().packOutfits(trip: 3, plan: 9, items: [0, 2])
        XCTAssertEqual(MockURL.lastBody, .object(["items": .array([0, 2])]))
        XCTAssertEqual(r.added, 2); XCTAssertEqual(r.tasks.count, 1)
        MockURL.reply(200, #"{"removed":2,"plan":\#(Self.plan),"tasks":[]}"#)
        let u = try await live().unpackOutfits(trip: 3, plan: 9)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/outfits/9/unpack"); XCTAssertEqual(u.removed, 2)
        MockURL.reply(200, #"{"travellers":[{"id":12,"name":"Ana","age":4,"documents":[]}]}"#)
        let t = try await live().setTravellerAge(12, age: 4)
        XCTAssertEqual(t[0].age, 4); XCTAssertEqual(MockURL.lastBody, ["age": 4])
        _ = try await live().setTravellerAge(12, age: nil)
        XCTAssertEqual(MockURL.lastBody, ["age": nil], "an adult has no age")
    }

    func testWhoAPieceFitsAndWhoIsNext() {
        let i = WardrobeItem(id: 1, name: "Hat", person: "JOÃO ", category: "hat")
        XCTAssertTrue(i.fits("Joao")); XCTAssertFalse(i.fits("Ana")); XCTAssertEqual(i.kind, .accessory, "a kind from a newer server")
        XCTAssertTrue(WardrobeItem(id: 2, name: "Hat", person: "", category: "top").fits("Ana"))
        let people = [Traveller(id: 1, name: "Ana", documents: []), Traveller(id: 2, name: "Joao", documents: [])]
        var w = Wardrobe(items: [i], allowed: true)
        XCTAssertEqual(w.next(people)?.id, 1)
        let plan = OutfitPlan(id: 5, travellerId: 1, traveller: "Ana", source: "ai", days: [], pack: [])
        w.put(plan); w.put(plan)
        XCTAssertEqual(w.plans.count, 1); XCTAssertEqual(w.next(people)?.id, 2)
        XCTAssertNil(w.next([]))
    }

    func testTheDemoPlansPacksAndUndoes() async throws {
        let demo = DemoService()
        let w = try await demo.wardrobe(trip: 1)
        XCTAssertTrue(w.allowed); XCTAssertEqual(w.fitting("Theo").count, 3)
        let p = try await demo.planOutfits(trip: 1, ["traveller_id": 12, "activities": .array(["pool"]), "use_wardrobe": true, "laundry_days": 5, "ai": true])
        XCTAssertEqual(p.days.count, 11); XCTAssertEqual(p.age, 5)
        XCTAssertTrue(p.days[0].items.contains { $0.name == "Dinosaur T-shirt" && $0.id == 803 })
        let other = try await demo.anotherOutfit(trip: 1, plan: p.id, date: p.days[0].date)
        XCTAssertNotEqual(other.days[0].items, p.days[0].items); XCTAssertEqual(other.days[1], p.days[1])
        let before = try await demo.trip(1).tasks.count
        let r = try await demo.packOutfits(trip: 1, plan: p.id, items: Array(other.toPack.prefix(3)))
        XCTAssertEqual(r.added, 3); XCTAssertEqual(r.tasks.count, before + 3); XCTAssertEqual(r.plan.pack.filter(\.onList).count, 3)
        let done = r.tasks.last!.id
        _ = try await demo.updateTask(done, ["done": true])
        let u = try await demo.unpackOutfits(trip: 1, plan: p.id)
        XCTAssertEqual(u.removed, 2, "what's packed already stays"); XCTAssertEqual(u.tasks.count, before + 1)
        try await demo.clearWardrobe()
        let empty = try await demo.wardrobe(trip: 1)
        XCTAssertTrue(empty.items.isEmpty && empty.plans.isEmpty)
    }

    func testTheDemoKeepsAPhotoInMemoryAndAsksForAPlan() async throws {
        let demo = DemoService(plans: true)
        let allowed = try await demo.wardrobe(trip: 1).allowed
        XCTAssertFalse(allowed)
        do { _ = try await demo.planOutfits(trip: 1, ["traveller_id": 12]); XCTFail("needs a plan") }
        catch let e as APIError { XCTAssertEqual(e.plan?.feature, "wardrobe") }
        let i = try await demo.addClothes(trip: 1, ["name": "Red socks", "category": "accessory", "use_ai": true, "image": "data:image/jpeg;base64,AAEC"])
        XCTAssertEqual(i.aiState, "waiting")
        let photo = try await demo.clothesPhoto(i.photo!)
        XCTAssertEqual(photo, Data([0, 1, 2]))
        let read = try await demo.readClothes(i.id)
        XCTAssertEqual(read.aiState, "read")
    }
}
