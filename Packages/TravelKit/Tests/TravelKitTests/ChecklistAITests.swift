import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

/// AI-suggested checklist: the server's new fields decode, and the demo suggests from the trip's place and month.
final class ChecklistAITests: XCTestCase {
    func testDecodesChecklistAiAtAndSuggestions() throws {
        let trip = #"{"id":3,"title":"New York 2028","destinations":"New York, USA","start_date":"2028-01-10","end_date":"2028-01-20","role":"editor","checklist_ai_at":"2026-12-21T10:00:00.000Z"}"#
        let t = try Coders.decoder.decode(Trip.self, from: Data(trip.utf8))
        XCTAssertEqual(t.checklistAiAt, "2026-12-21T10:00:00.000Z")
        // Older servers don't send it: nil, so the app suggests once.
        let old = try Coders.decoder.decode(Trip.self, from: Data(#"{"id":3,"title":"Rio"}"#.utf8))
        XCTAssertNil(old.checklistAiAt)

        let json = #"""
        {"tasks":[
          {"id":1,"trip_id":3,"list":"todo","title":"Check passport validity","due_date":"2027-11-11","done":false,"goal_id":null,"ai":"pending","ai_why":"The US asks for a passport valid for the whole stay"},
          {"id":2,"trip_id":3,"list":"packing","title":"Pack a warm coat","done":false,"ai":"accepted","ai_why":"New York in January is around 0 °C"},
          {"id":3,"trip_id":3,"list":"todo","title":"Book the museum","done":true,"ai":null}
        ],"suggested":1,"checklist_ai_at":"2026-12-21T10:00:00.000Z"}
        """#
        let r = try Coders.decoder.decode(TaskSuggestions.self, from: Data(json.utf8))
        XCTAssertEqual(r.suggested, 1)
        XCTAssertEqual(r.checklistAiAt, "2026-12-21T10:00:00.000Z")
        XCTAssertEqual(r.tasks[0].ai, .pending)
        XCTAssertTrue(r.tasks[0].isSuggestion)
        XCTAssertNil(r.tasks[0].goalId)
        XCTAssertEqual(r.tasks[0].aiWhy, "The US asks for a passport valid for the whole stay")
        XCTAssertEqual(r.tasks[1].ai, .accepted)
        XCTAssertTrue(r.tasks[1].counts)
        XCTAssertNil(r.tasks[2].ai)
        XCTAssertFalse(r.tasks[2].isSuggestion)
    }

    func testSuggestTasksRequest() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURL.self]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let api = LiveService(server: URL(string: "https://travel.example.com")!, token: "demo-token", cache: OfflineCache(directory: dir), session: URLSession(configuration: config))
        MockURL.reply(200, #"{"tasks":[{"id":4,"list":"packing","title":"Pack a warm coat","done":false,"ai":"pending","ai_why":"Cold in January"}],"suggested":1,"checklist_ai_at":"2026-12-21T10:00:00Z"}"#)
        let r = try await api.suggestTasks(trip: 3)
        XCTAssertEqual(MockURL.last?.httpMethod, "POST")
        XCTAssertEqual(MockURL.last?.url?.path, "/api/trips/3/tasks/suggest")
        XCTAssertEqual(r.tasks.first?.aiWhy, "Cold in January")
        XCTAssertEqual(r.suggested, 1)
    }

    func testDemoIdeasFollowThePlaceAndMonth() {
        let ny = Trip(id: 50, title: "New York", destinations: "New York", startDate: "2028-01-10", endDate: "2028-01-17", travelers: 3)
        let ideas = DemoData.checklistIdeas(for: ny)
        let titles = ideas.map(\.title)
        XCTAssertTrue(titles.contains("Check that passports are valid for the trip"))
        XCTAssertTrue(titles.contains("Check the US visa or ESTA"))
        let coat = ideas.first { $0.title == "Pack warm coats, gloves and hats" }
        XCTAssertEqual(coat?.list, .packing)
        XCTAssertEqual(coat?.why, "New York is around 0 °C in January")
        XCTAssertFalse(titles.contains("Pack sunscreen, hats and light clothes"))

        let summer = Trip(id: 51, title: "New York", destinations: "New York", startDate: "2028-07-10", endDate: "2028-07-17", travelers: 2)
        XCTAssertFalse(DemoData.checklistIdeas(for: summer).map(\.title).contains("Pack warm coats, gloves and hats"))
        let home = Trip(id: 52, title: "Chapada", destinations: "Alto Paraíso de Goiás", startDate: "2028-07-09", endDate: "2028-07-12", travelers: 3)
        XCTAssertFalse(DemoData.checklistIdeas(for: home).map(\.title).contains("Check that passports are valid for the trip"))

        let today = Date(timeIntervalSince1970: 1_798_329_600) // 2026-12-27
        XCTAssertEqual(DemoData.dueDate(start: "2028-01-10", daysBefore: 60, today: today), "2027-11-11")
        XCTAssertEqual(DemoData.dueDate(start: "2027-01-10", daysBefore: 60, today: today), "2026-12-27")
        XCTAssertNil(DemoData.dueDate(start: "2026-01-10", daysBefore: 60, today: today))
        XCTAssertNil(DemoData.dueDate(start: nil, daysBefore: 60, today: today))
    }

    func testDemoSuggestsAcceptsAndNeverBringsBackDismissed() async throws {
        let demo = DemoService()
        var trip = try await demo.trip(1)
        XCTAssertNil(trip.trip.checklistAiAt, "never suggested: the app asks once")
        let r = try await demo.suggestTasks(trip: 1)
        XCTAssertGreaterThan(r.suggested, 0)
        XCTAssertNotNil(r.checklistAiAt)
        let mine = r.tasks.filter { $0.isSuggestion && $0.goalId == nil }
        XCTAssertEqual(mine.count, r.suggested)
        XCTAssertTrue(mine.allSatisfy { !($0.aiWhy ?? "").isEmpty }, "every suggestion says why")
        XCTAssertTrue(mine.contains { $0.title == "Check that passports are valid for the trip" && $0.list == .todo && $0.dueDate != nil })
        XCTAssertTrue(mine.contains { $0.title == "Check the US visa or ESTA" })
        XCTAssertFalse(mine.contains { $0.title == "Buy travel insurance" }, "already on the list")
        let titles = r.tasks.map { $0.title.lowercased() }
        XCTAssertEqual(titles.count, Set(titles).count, "no title twice")

        let accept = try XCTUnwrap(mine.first { $0.title == "Check that passports are valid for the trip" })
        let dismiss = try XCTUnwrap(mine.first { $0.title == "Check the US visa or ESTA" })
        _ = try await demo.updateTask(accept.id, ["ai": "accepted"])
        let left = try await demo.updateTask(dismiss.id, ["ai": "dismissed"])
        XCTAssertFalse(left.contains { $0.id == dismiss.id })

        let again = try await demo.suggestTasks(trip: 1)
        XCTAssertEqual(again.tasks.filter { $0.title == accept.title }.count, 1)
        XCTAssertEqual(again.tasks.first { $0.title == accept.title }?.ai, .accepted)
        XCTAssertFalse(again.tasks.contains { $0.title == dismiss.title }, "a dismissed suggestion never comes back")
        trip = try await demo.trip(1)
        XCTAssertNotNil(trip.trip.checklistAiAt)

        // Alex only views Maria's trip.
        do { _ = try await demo.suggestTasks(trip: 8); XCTFail("viewers can't ask") } catch let e as APIError { XCTAssertEqual(e.status, 403) }
    }
}
