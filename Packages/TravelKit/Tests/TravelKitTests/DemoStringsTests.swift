import XCTest
@testable import TravelKit

/// The store screenshots' translated demo: every model the screens show survives the round trip with its texts swapped.
final class DemoStringsTests: XCTestCase {
    let t = ["Miami & Orlando": "Miami e Orlando", "Flight home": "Voo de volta", "Rain likely on Sunday": "Provável chuva no domingo",
             "Kids' rain ponchos": "Capas de chuva das crianças", "Who's coming along?": "Quem vai junto?", "Stroller": "Carrinho", "Who": "Quem"]

    func testTripAndWallet() {
        let f = DemoStrings.apply(DemoData.trip(), t)
        XCTAssertEqual(f.trip.title, "Miami e Orlando")
        XCTAssertEqual(f.items.first { $0.id == 14 }?.title, "Voo de volta")
        XCTAssertEqual(f.items.count, DemoData.trip().items.count)
        XCTAssertEqual(f.items.first { $0.id == 1 }?.location, "BSB → MIA")
        let s = DemoStrings.apply([DemoData.summary(DemoData.trip(), me: User(id: 1, email: "a@example.com", name: "Alex", isAdmin: false, hasPassword: true))], t)
        XCTAssertEqual(s.first?.title, "Miami e Orlando")
    }

    func testCardsInboxBudget() {
        XCTAssertEqual(DemoStrings.apply(DemoData.cards, t).first?.title, "Provável chuva no domingo")
        XCTAssertEqual(DemoStrings.apply(DemoData.budget, t).expenses.last?.title, "Capas de chuva das crianças")
        let inbox = DemoStrings.apply(InboxList(items: DemoData.inbox(trip: 1, title: "Miami & Orlando", now: Date()), unread: 2), t)
        XCTAssertEqual(inbox.items.first?.title, "Provável chuva no domingo")
        XCTAssertEqual(inbox.items.first?.tripTitle, "Miami e Orlando")
    }

    func testPlannerWho() {
        var d = PlanDraft(); d.destination = "New York"; d.travelers = 3; d.kids = "a toddler"
        var r = DemoPlanner.edit("who", draft: d, today: Date())
        r.brief = DemoPlanner.brief(d)
        let out = DemoStrings.apply(r, t)
        XCTAssertEqual(out.reply, "Quem vai junto?")
        guard case .who(let w)? = out.ui else { return XCTFail("who widget") }
        XCTAssertEqual(w.needOptions.first?.label, "Carrinho")
        XCTAssertEqual(w.needOptions.first?.id, "stroller")
        XCTAssertEqual(out.brief?.items.first { $0.topic == "who" }?.title, "Quem")
    }

    func testNoTableNoChange() {
        XCTAssertEqual(DemoStrings.apply(DemoData.trip(), [:]).trip.title, "Miami & Orlando")
    }
}
