import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

final class PackingTests: XCTestCase {
    override func setUp() async throws { PlanGate.shared.ask = nil }

    func live() -> LiveService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return LiveService(server: URL(string: "https://travel.example.com")!, token: "demo-token", cache: OfflineCache(directory: dir), session: URLSession(configuration: config))
    }
    let lia = PackingDetails(kind: .beach, travellerId: 13, age: 2, days: 11, laundryDays: 3, nappies: false)

    func testPreviewReadsTheServerAndWhatItSends() async throws {
        MockURL.reply(200, #"""
        {"template":"beach","traveller_id":13,"age":2,"days":11,"laundry_days":3,"nappies":false,"nappy_days":3,"spare":2,"allowed":false,
         "items":[{"key":"tee","qty":5,"optional":false,"kind":"top","name":"T-shirts","listed":null},
                  {"key":"hat","qty":1,"optional":false,"kind":"accessory","name":"Sun hat","listed":{"id":7,"title":"Sun hat ×2","qty":2,"done":true,"can_change":false}},
                  {"key":"comfort","qty":1,"optional":true,"kind":null,"name":"Comfort toy","listed":null}]}
        """#)
        let p = try await live().previewPacking(trip: 3, lia)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/packing/preview"); XCTAssertEqual(MockURL.last?.httpMethod, "POST")
        XCTAssertEqual(MockURL.lastBody, ["template": "beach", "traveller_id": 13, "age": 2, "days": 11, "laundry_days": 3, "nappies": false])
        XCTAssertFalse(p.allowed); XCTAssertEqual(p.spare, 2); XCTAssertEqual(p.nappyDays, 3)
        XCTAssertEqual(p.items.map(\.start), [5, 2, 0], "what's on the list keeps its number; optional things start at none")
        XCTAssertEqual(p.items[1].range.lowerBound, 2); XCTAssertEqual(p.items[1].listed?.canChange, false)
        XCTAssertFalse(p.items[1].adds(2)); XCTAssertTrue(p.items[1].adds(3)); XCTAssertFalse(p.items[2].adds(0))
        XCTAssertEqual(p.picks([:]), [PackingPick(key: "tee", qty: 5, more: false), PackingPick(key: "hat", qty: 2, more: false)])
        XCTAssertEqual(p.picks(["tee": 0, "hat": 4, "comfort": 1]), [PackingPick(key: "hat", qty: 4, more: true), PackingPick(key: "comfort", qty: 1, more: false)])
    }

    func testAnAgeAloneSendsNobody() {
        XCTAssertEqual(PackingDetails(kind: .road, travellerId: nil, age: 0, days: 1, laundryDays: 1, nappies: true).body["traveller_id"], .null)
    }

    func testAddAndUndoSendBackWhatCame() async throws {
        MockURL.reply(201, #"""
        {"added":1,"changed":1,"kept":1,"task_ids":[21,7,8],"undo":{"added":[{"id":21,"title":"T-shirts ×5 · Lia"}],"changed":[{"id":7,"title":"Sun hat ×2","was":{"title":"Sun hat","done":true}}]},
         "tasks":[{"id":21,"list":"packing","title":"T-shirts ×5 · Lia","done":false}]}
        """#)
        let r = try await live().addPacking(trip: 3, lia, items: [PackingPick(key: "tee", qty: 5, more: false), PackingPick(key: "hat", qty: 2, more: true)])
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/packing")
        XCTAssertEqual(MockURL.lastBody?["items"], .array([["key": "tee", "qty": 5, "more": false], ["key": "hat", "qty": 2, "more": true]]))
        XCTAssertEqual(MockURL.lastBody?["age"], 2)
        XCTAssertEqual(r.taskIds, [21, 7, 8]); XCTAssertEqual(r.tasks.count, 1)
        MockURL.reply(200, #"{"undone":2,"tasks":[]}"#)
        let u = try await live().undoPacking(trip: 3, r.undo)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/packing/undo"); XCTAssertEqual(u.undone, 2)
        XCTAssertEqual(MockURL.lastBody, ["added": .array([["id": 21, "title": "T-shirts ×5 · Lia"]]),
                                          "changed": .array([["id": 7, "title": "Sun hat ×2", "was": ["title": "Sun hat", "done": true]]])])
    }

    func testAChildAddedHereIsOutOfTheSplit() async throws {
        MockURL.reply(200, #"{"travellers":[{"id":31,"name":"Bia","age":null,"split_out":true,"documents":[]},{"id":32,"name":"Ana","documents":[]}]}"#)
        let people = try await live().setTravellerSplitOut(31, true)
        XCTAssertEqual(MockURL.last?.url?.path, "/api/travellers/31"); XCTAssertEqual(MockURL.last?.httpMethod, "PATCH")
        XCTAssertEqual(MockURL.lastBody, ["split_out": true])
        XCTAssertEqual(people.map(\.isChild), [true, false])
        let saved = try JSONDecoder().decode(Traveller.self, from: JSONEncoder().encode(people[0]))
        XCTAssertEqual(saved.splitOut, true)
    }

    /// The same numbers as the server's rules.
    func testTheDemoRules() {
        func q(_ d: PackingDetails) -> [String: Int] { Dictionary(uniqueKeysWithValues: DemoPacking.items(d).map { ($0.key, $0.qty) }) }
        let beach = q(lia)
        XCTAssertEqual([beach["tee"], beach["shorts"], beach["under"], beach["swim"], beach["wipes"], beach["cup"], beach["nappies"]], [5, 5, 5, 2, 1, 1, nil])
        let nappies = q(PackingDetails(kind: .beach, travellerId: nil, age: 1, days: 11, laundryDays: 3, nappies: true))
        XCTAssertEqual([nappies["nappies"], nappies["swimnappies"], nappies["mat"], nappies["socks"], nappies["under"]], [18, 4, 1, 5, nil])
        let cold = q(PackingDetails(kind: .cold, travellerId: nil, age: 9, days: 2, laundryDays: 5, nappies: false))
        XCTAssertEqual([cold["long"], cold["trousers"], cold["sweater"], cold["thermals"], cold["coat"], cold["wipes"]], [3, 2, 2, 2, 1, nil], "a trip shorter than the days between washes")
        let flight = q(PackingDetails(kind: .flight, travellerId: nil, age: 0, days: 11, laundryDays: 3, nappies: true))
        XCTAssertEqual([flight["nappies"], flight["change"], flight["headphones"], flight["tee"]], [8, 2, nil, nil])
        let road = q(PackingDetails(kind: .road, travellerId: nil, age: 12, days: 1, laundryDays: 1, nappies: false))
        XCTAssertEqual([road["carseat"], road["shade"], road["change"]], [nil, 1, 1])
        for kind in PackingKind.allCases {
            for age in [0, 3, 8] {
                let items = DemoPacking.items(PackingDetails(kind: kind, travellerId: nil, age: age, days: 7, laundryDays: 3, nappies: age == 0))
                XCTAssertEqual(Set(items.map(\.key)).count, items.count); XCTAssertTrue(items.allSatisfy { DemoPacking.names[$0.key] != nil })
            }
        }
    }

    func testNumbersInTitles() {
        XCTAssertEqual(DemoPacking.title("Sun hat · Lia", qty: 2), "Sun hat ×2 · Lia")
        XCTAssertEqual(DemoPacking.title("Sun hat ×2 · Lia", qty: 5), "Sun hat ×5 · Lia")
        XCTAssertEqual(DemoPacking.title("Sun hat ×2", qty: 1), "Sun hat")
        XCTAssertEqual(DemoPacking.split("T-shirts ×12 · Lia").qty, 12); XCTAssertEqual(DemoPacking.split("T-shirts ×12 · Lia").name, "T-shirts · Lia")
    }

    func testTheDemoAddsKeepsRaisesAndUndoes() async throws {
        let demo = DemoService()
        let before = try await demo.trip(1).tasks
        let p = try await demo.previewPacking(trip: 1, lia)
        XCTAssertTrue(p.allowed); XCTAssertTrue(p.items.allSatisfy { $0.listed == nil })
        let r = try await demo.addPacking(trip: 1, lia, items: p.picks([:]))
        XCTAssertEqual(r.added, p.items.filter { !$0.optional }.count); XCTAssertEqual(r.kept, 0)
        XCTAssertTrue(r.tasks.contains { $0.title == "T-shirts ×5 · Lia" && $0.list == .packing })

        let hat = try XCTUnwrap(r.tasks.first { $0.title == "Sun hat · Lia" })
        _ = try await demo.updateTask(hat.id, ["done": true])
        let again = try await demo.previewPacking(trip: 1, lia)
        XCTAssertEqual(again.items.first { $0.key == "tee" }?.listed?.qty, 5); XCTAssertEqual(again.items.first { $0.key == "hat" }?.listed?.done, true)
        let more = try await demo.addPacking(trip: 1, lia, items: again.picks(["hat": 2]))
        XCTAssertEqual([more.added, more.changed, more.kept], [0, 1, r.added - 1], "nothing twice")
        XCTAssertEqual(more.tasks.first { $0.id == hat.id }?.title, "Sun hat ×2 · Lia"); XCTAssertEqual(more.tasks.first { $0.id == hat.id }?.done, false)
        let back = try await demo.undoPacking(trip: 1, more.undo)
        XCTAssertEqual(back.undone, 1); XCTAssertEqual(back.tasks.first { $0.id == hat.id }?.title, "Sun hat · Lia"); XCTAssertEqual(back.tasks.first { $0.id == hat.id }?.done, true)
        let all = try await demo.undoPacking(trip: 1, r.undo)
        XCTAssertEqual(all.undone, r.added - 1, "what's packed stays"); XCTAssertEqual(all.tasks.count, before.count + 1)

        // Somebody else's list isn't matched to this child's.
        let theo = try await demo.previewPacking(trip: 1, PackingDetails(kind: .beach, travellerId: 12, age: 5, days: 11, laundryDays: 3, nappies: false))
        XCTAssertNil(theo.items.first { $0.key == "hat" }?.listed)
    }

    func testTheDemoAsksForAPlanOnlyToAdd() async throws {
        let demo = DemoService(plans: true)
        let trip = try await demo.trip(1)
        let p = try await demo.previewPacking(trip: 1, lia)
        XCTAssertEqual(p.allowed, trip.plan?.covered)
        guard !p.allowed else { return }
        do { _ = try await demo.addPacking(trip: 1, lia, items: p.picks([:])); XCTFail("needs a plan") } catch { XCTAssertEqual((error as? APIError)?.status, 402) }
    }

    func testAViewersPackingIsTheirOwn() async throws {
        let demo = DemoService()
        let d = PackingDetails(kind: .beach, travellerId: nil, age: 6, days: 4, laundryDays: 4, nappies: false)
        let r = try await demo.addPacking(trip: 8, d, items: [PackingPick(key: "hat", qty: 1, more: false)])
        XCTAssertEqual(r.tasks.first { $0.id == r.taskIds[0] }?.isPrivate, true)
    }

    func testADaysPartOfTheChecklist() async throws {
        let demo = DemoService()
        var full = try await demo.trip(1)
        let day = full.days[1], plan = try XCTUnwrap(full.items(on: day).first { $0.startDate == day })
        let stay = try XCTUnwrap(full.items(on: day).first { $0.startDate != day }, "a stay that started before")
        full.tasks = [
            TripTask(id: 1, list: .todo, title: "Due that day", dueDate: day, done: false),
            TripTask(id: 2, itemId: plan.id, list: .todo, title: "For its plan", done: true),
            TripTask(id: 3, itemId: plan.id, list: .todo, title: "For its plan, due before", dueDate: full.days[0], done: false),
            TripTask(id: 4, itemId: stay.id, list: .todo, title: "For a stay that started before", done: false),
            TripTask(id: 5, list: .todo, title: "No date", done: false),
            TripTask(id: 6, list: .todo, title: "Only suggested", dueDate: day, done: false, ai: .pending),
            TripTask(id: 7, list: .packing, title: "Due that day too", dueDate: day, done: false),
        ]
        XCTAssertEqual(full.tasks(on: day).map(\.id), [1, 2, 7])
        XCTAssertEqual(full.tasks(on: full.days[0]).map(\.id), [3, 4])
        // A trip without dates: only what belongs to the plans of that number.
        full.trip.startDate = nil; full.trip.endDate = nil
        full.items = [Item(id: 60, kind: .activity, status: .planned, title: "Museum")]
        full.items[0].day = 2
        full.tasks = [TripTask(id: 8, itemId: 60, list: .todo, title: "Buy tickets", done: false), TripTask(id: 9, list: .todo, title: "Dated", dueDate: day, done: false)]
        XCTAssertEqual(full.tasks(on: "#2").map(\.id), [8]); XCTAssertTrue(full.tasks(on: "#1").isEmpty)
        XCTAssertEqual(full.packingDays, 7)
    }

    func testTheDemoEditsAToDo() async throws {
        let demo = DemoService()
        let renamed = try await demo.updateTask(40, ["title": "Renew passport", "due_date": "2027-04-22"])
        let t = try XCTUnwrap(renamed.first { $0.id == 40 })
        XCTAssertEqual(t.title, "Renew passport"); XCTAssertEqual(t.dueDate, "2027-04-22")
        let full = try await demo.trip(1)
        XCTAssertEqual(full.tasks(on: "2027-04-22").map(\.id), [40])
        let none = try await demo.updateTask(40, ["due_date": .null])
        XCTAssertNil(none.first { $0.id == 40 }?.dueDate)
        XCTAssertEqual(none.first { $0.id == 40 }?.title, "Renew passport")
    }

    func testPackingItemsHaveAKind() throws {
        let json = #"[{"id":1,"list":"packing","title":"Sun hat","done":false,"category":"accessory"},{"id":2,"list":"packing","title":"Shirts","done":true,"category":"clothing"},{"id":3,"list":"packing","title":"Tent","done":false,"category":"camping"},{"id":4,"list":"packing","title":"Old server","done":false},{"id":5,"list":"todo","title":"Book","done":false,"category":null},{"id":6,"list":"packing","title":"Socks","done":false,"category":"clothing"}]"#
        let tasks = try Coders.decoder.decode([TripTask].self, from: Data(json.utf8))
        XCTAssertEqual(tasks.map(\.packCategory), [.accessory, .clothing, .other, nil, nil, .clothing])
        XCTAssertEqual(PackCategory.counts(tasks).map(\.kind), [.clothing, .accessory, .other]); XCTAssertEqual(PackCategory.counts(tasks).map(\.count), [2, 1, 1])
    }

    func testTheDemoSortsPacking() async throws {
        let demo = DemoService()
        let added = try await demo.addTask(trip: 1, ["list": "packing", "title": "Phone charger"])
        XCTAssertEqual(added.last?.packCategory, .electronics)
        let id = try XCTUnwrap(added.last?.id)
        let chosen = try await demo.updateTask(id, ["category": "other"]); XCTAssertEqual(chosen.first { $0.id == id }?.packCategory, .other)
        let automatic = try await demo.updateTask(id, ["category": .null]); XCTAssertEqual(automatic.first { $0.id == id }?.packCategory, .electronics)
        let todo = try await demo.addTask(trip: 1, ["list": "todo", "title": "Buy a phone charger"]); XCTAssertNil(todo.last?.packCategory)
    }
}
