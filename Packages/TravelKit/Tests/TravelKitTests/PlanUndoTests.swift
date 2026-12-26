import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

/// Taking back what Ask AI did, only while nobody has changed the plan since.
final class PlanUndoTests: XCTestCase {
    func testAMoveIsTakenBack() async throws {
        let demo = DemoService()
        let reply = try await demo.ask(trip: 1, messages: [ChatMessage(role: "user", content: "Move it a day")])
        let action = try XCTUnwrap(reply.actions?.first)
        var items = try await demo.trip(1).items
        let before = try XCTUnwrap(items.first { $0.id == action.id })
        let changed = try await demo.apply(action, trip: 1)
        let after = try XCTUnwrap(changed)
        XCTAssertNotEqual(after.startDate, before.startDate)
        let undo = try XCTUnwrap(PlanUndo(action, before: before, after: after))
        items = try await demo.trip(1).items
        XCTAssertTrue(undo.possible(in: items))
        try await demo.undo(undo, trip: 1)
        items = try await demo.trip(1).items
        XCTAssertEqual(items.first { $0.id == before.id }?.startDate, before.startDate)
        XCTAssertFalse(undo.possible(in: items), "Once")
    }

    func testAnEmptyFieldBecomesEmptyAgain() async throws {
        let demo = DemoService()
        let before = try await demo.addItem(trip: 1, ["kind": .string("activity"), "title": .string("Walk")])
        let action = AIAction(type: "update_plan", id: before.id, changes: ["start_time": .string("09:00"), "price": .number(20)])
        let changed = try await demo.apply(action, trip: 1)
        let after = try XCTUnwrap(changed)
        XCTAssertEqual(after.startTime, "09:00")
        try await demo.undo(try XCTUnwrap(PlanUndo(action, before: before, after: after)), trip: 1)
        let now = try await demo.trip(1).items.first { $0.id == before.id }
        XCTAssertNil(now?.startTime); XCTAssertNil(now?.price)
    }

    private func added(_ demo: DemoService) async throws -> (Item, PlanUndo) {
        let action = AIAction(type: "add_plan", plan: ["kind": .string("restaurant"), "title": .string("Lunch"), "start_date": .string("2027-04-23")])
        let applied = try await demo.apply(action, trip: 1)
        let after = try XCTUnwrap(applied)
        return (after, try XCTUnwrap(PlanUndo(action, before: nil, after: after)))
    }

    func testANewPlanGoesAway() async throws {
        let demo = DemoService()
        let (after, undo) = try await added(demo)
        var items = try await demo.trip(1).items
        XCTAssertTrue(undo.possible(in: items))
        let gone = try await demo.undo(undo, trip: 1)
        XCTAssertTrue(gone)
        items = try await demo.trip(1).items
        XCTAssertFalse(items.contains { $0.id == after.id })
    }

    /// Also the fields Ask AI didn't set: a booking reference written afterwards went with the plan.
    func testANewPlanEditedSinceStays() async throws {
        for edit in ["title": "Long lunch", "notes": "Ask for the terrace", "confirmation": "ABC123"] {
            let demo = DemoService()
            let (after, undo) = try await added(demo)
            _ = try await demo.updateItem(after.id, [edit.key: .string(edit.value)])
            let gone = try await demo.undo(undo, trip: 1)
            XCTAssertFalse(gone, edit.key)
            let items = try await demo.trip(1).items
            XCTAssertFalse(undo.possible(in: items), edit.key)
            XCTAssertTrue(items.contains { $0.id == after.id }, edit.key)
        }
    }

    /// Without a connection the saved trip can miss someone's edit, so nothing is deleted on its word.
    func testTheSavedCopyIsNotEnough() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { MockURL.fail = false; try? FileManager.default.removeItem(at: folder) }
        let live = LiveService(server: URL(string: "https://example.com")!, token: "t", cache: OfflineCache(directory: folder), session: URLSession(configuration: config))
        let (after, undo) = try await added(DemoService())
        let sample = try Coders.encoder.encode(try await DemoService().trip(1))
        var trip = try XCTUnwrap(JSONSerialization.jsonObject(with: sample) as? [String: Any])
        trip["items"] = [try JSONSerialization.jsonObject(with: Coders.encoder.encode(after))]
        MockURL.reply(200, String(decoding: try JSONSerialization.data(withJSONObject: trip), as: UTF8.self))
        _ = try await live.trip(1)
        MockURL.fail = true
        let saved = try await live.trip(1).items
        XCTAssertTrue(undo.possible(in: saved), "The saved copy still shows it unedited")
        do { try await live.undo(undo, trip: 1); XCTFail("Taken back offline") }
        catch let e as APIError { XCTAssertEqual(e.status, -1) }
        XCTAssertEqual(MockURL.last?.httpMethod, "GET", "Nothing sent to delete it")
    }

    func testAChangeIsTakenBackWithoutTouchingOtherEdits() async throws {
        let demo = DemoService()
        let before = try await demo.addItem(trip: 1, ["kind": .string("activity"), "title": .string("Walk")])
        let action = AIAction(type: "update_plan", id: before.id, changes: ["start_time": .string("09:00")])
        let changed = try await demo.apply(action, trip: 1)
        let undo = try XCTUnwrap(PlanUndo(action, before: before, after: try XCTUnwrap(changed)))
        _ = try await demo.updateItem(before.id, ["notes": .string("Bring water")])
        let gone = try await demo.undo(undo, trip: 1)
        XCTAssertTrue(gone)
        let now = try await demo.trip(1).items.first { $0.id == before.id }
        XCTAssertNil(now?.startTime); XCTAssertEqual(now?.notes, "Bring water")
    }

    func testAFieldThisVersionDoesNotKnow() async throws {
        let item = try await DemoService().addItem(trip: 1, ["kind": .string("activity"), "title": .string("Walk")])
        XCTAssertNil(PlanUndo(AIAction(type: "update_plan", id: item.id, changes: ["mood": .string("calm")]), before: item, after: item))
        XCTAssertNil(PlanUndo(AIAction(type: "add_task", task: ["title": .string("x")]), before: nil, after: item))
    }

    func testMealTimes() {
        func at(_ s: String?) -> String? { MealTime.of(s).map { "\($0.hour):\($0.minute)" } }
        XCTAssertEqual(at("Lunch in Belém"), "12:30"); XCTAssertEqual(at("Almoço na praia"), "12:30"); XCTAssertEqual(at("Déjeuner"), "12:30")
        XCTAssertEqual(at("Café da manhã"), "9:0"); XCTAssertEqual(at("晩ごはん"), "19:0"); XCTAssertEqual(at("jantar"), "19:0")
        for lunch in ["Zu Mittag essen", "Midday meal near Baixa", "Comida del mediodía", "Repas de midi", "お昼", "Traditional Portuguese lunch, casual, good with a 5 year old, near Baixa"] { XCTAssertEqual(at(lunch), "12:30", lunch) }
        XCTAssertNil(at("Kaffee am Nachmittag"));
        XCTAssertNil(at("La escena final")); XCTAssertNil(at("Museum")); XCTAssertNil(at(nil))
    }

    /// The report: a restaurant was offered at 19:00 beside a dinner already on that day.
    func testAMealIsOfferedInAFreeSlot() async throws {
        func at(_ named: String?, _ times: [String]) async throws -> String {
            var day: [Item] = []
            for t in times { day.append(try await DemoService().addItem(trip: 1, ["kind": .string("food"), "title": .string("Table"), "start_time": .string(t)])) }
            let m = MealTime.offered(named: MealTime.of(named), day: day)
            return "\(m.hour):\(m.minute)"
        }
        let free = try await at(nil, []), dinner = try await at(nil, ["19:30"]), both = try await at(nil, ["19:30", "13:00"])
        XCTAssertEqual(free, "19:0"); XCTAssertEqual(dinner, "12:30"); XCTAssertEqual(both, "9:0")
        let lunch = try await at("Lunch", ["12:30"]), late = try await at(nil, ["21:00", "12:00", "09:00"]), full = try await at(nil, ["19:00", "12:00", "09:00"])
        XCTAssertEqual(lunch, "12:30", "What the person asked for wins"); XCTAssertEqual(late, "19:0"); XCTAssertEqual(full, "19:0")
    }
}
