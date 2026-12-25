import XCTest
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
        try await demo.undo(undo)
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
        try await demo.undo(try XCTUnwrap(PlanUndo(action, before: before, after: after)))
        let now = try await demo.trip(1).items.first { $0.id == before.id }
        XCTAssertNil(now?.startTime); XCTAssertNil(now?.price)
    }

    func testANewPlanGoesAwayAndALaterEditIsKept() async throws {
        let demo = DemoService()
        let action = AIAction(type: "add_plan", plan: ["kind": .string("restaurant"), "title": .string("Lunch"), "start_date": .string("2027-04-23")])
        let added = try await demo.apply(action, trip: 1)
        let after = try XCTUnwrap(added)
        let undo = try XCTUnwrap(PlanUndo(action, before: nil, after: after))
        _ = try await demo.updateItem(after.id, ["title": .string("Long lunch")])
        var items = try await demo.trip(1).items
        XCTAssertFalse(undo.possible(in: items), "Edited since")
        _ = try await demo.updateItem(after.id, ["title": .string("Lunch")])
        try await demo.undo(undo)
        items = try await demo.trip(1).items
        XCTAssertFalse(items.contains { $0.id == after.id })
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
        XCTAssertNil(at("La escena final")); XCTAssertNil(at("Museum")); XCTAssertNil(at(nil))
    }
}
