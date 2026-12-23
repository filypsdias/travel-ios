import XCTest
@testable import TravelKit

final class PicksTests: XCTestCase {
    private func answer() async throws -> (DemoService, ChatMessage) {
        let s = DemoService()
        let r = try await s.ask(trip: 1, messages: [ChatMessage(role: "user", content: "Add a to-do")])
        return (s, ChatMessage(role: "assistant", content: r.reply, actions: r.actions ?? []))
    }
    func testAddThenUndo() async throws {
        var (s, m) = try await answer()
        XCTAssertEqual(m.picks.map(\.list), [.todo, .packing, .shopping])
        m.picks[1].on = false; m.picks[0].title = "  Car seats "; m.picks[0].onlyMe = true
        let sent = m.picks.chosen, before = try await s.trip(1)
        let r = try await s.addPicks(trip: 1, sent.map { $0.body(m.actions[$0.ai]) })
        XCTAssertEqual(r.added.map(\.title), ["Car seats", "Window shades for the car"])
        m.picks.mark(sent: sent, added: r.added)
        XCTAssertEqual(m.picks.map { $0.added != nil }, [true, false, true])
        let after = try await s.trip(1)
        XCTAssertEqual(after.tasks.first { $0.title == "Car seats" }?.isPrivate, true)
        XCTAssertEqual(after.tasks.first { $0.title == "Car seats" }?.dueDate, "2027-03-15")
        XCTAssertEqual(after.shopping?.last?.price, 15)

        // Bought in the meantime: it stays.
        let shop = try XCTUnwrap(r.added.last)
        _ = try await s.updateShopping(shop.id, ["bought": true])
        let back = try await s.undoPicks(trip: 1, r.added)
        XCTAssertEqual(back.undone, 1); XCTAssertEqual(back.left, [shop])
        m.picks.unmark(r.added, left: back.left)
        XCTAssertEqual(m.picks.map { $0.added != nil }, [false, false, true])
        let end = try await s.trip(1)
        XCTAssertEqual(end.tasks.count, before.tasks.count)
    }
    func testAlreadyThereStaysUnticked() async throws {
        var (s, m) = try await answer()
        let sent = m.picks.chosen
        _ = try await s.addTask(trip: 1, ["title": "car seat COVERS", "list": "packing"])
        let r = try await s.addPicks(trip: 1, sent.map { $0.body(m.actions[$0.ai]) })
        XCTAssertEqual(r.kept.map(\.title), ["Car seat covers"])
        m.picks.mark(sent: sent, added: r.added)
        XCTAssertFalse(m.picks[1].on); XCTAssertNil(m.picks[1].added)
        XCTAssertTrue(m.picks.chosen.isEmpty)
    }
    /// The planner keeps its chat on the phone: one saved before picks existed still opens.
    func testOldSavedChatOpens() throws {
        let old = #"{"id":"5B1E0B6E-6C3C-4C0B-9E52-0A7B8B0F2F11","role":"assistant","content":"Hi","actions":[{"type":"add_task","task":{"title":"Buy eSIM"}}],"applied":[]}"#
        let m = try JSONDecoder().decode(ChatMessage.self, from: Data(old.utf8))
        XCTAssertEqual(m.picks.map(\.title), ["Buy eSIM"])
    }
    func testBody() throws {
        let a = try Coders.decoder.decode(AIAction.self, from: Data(#"{"type":"add_task","task":{"title":"Buy eSIM","list":"todo","notes":"10 GB","due_date":"2027-04-15"}}"#.utf8))
        var p = [TaskPick](suggested: [a])[0]
        XCTAssertEqual(p.body(a), ["title": "Buy eSIM", "list": "todo", "notes": "10 GB", "due_date": "2027-04-15", "private": false])
        p.list = .shopping
        XCTAssertEqual(p.body(a), ["title": "Buy eSIM", "list": "shopping", "notes": "10 GB", "private": false], "shopping has no date")
        XCTAssertTrue([TaskPick](suggested: [AIAction(type: "add_plan", plan: ["title": "Zoo"])]).isEmpty)
        p.title = "  "
        XCTAssertTrue([p].chosen.isEmpty)
        let r = try Coders.decoder.decode(PicksAdded.self, from: Data(#"{"added":[{"list":"todo","id":7,"title":"Buy eSIM"}],"kept":[{"list":"packing","title":"Hat"}],"tasks":[],"shopping":[]}"#.utf8))
        XCTAssertEqual(r.added, [Picked(list: .todo, id: 7, title: "Buy eSIM")]); XCTAssertEqual(r.kept.count, 1)
    }
}
