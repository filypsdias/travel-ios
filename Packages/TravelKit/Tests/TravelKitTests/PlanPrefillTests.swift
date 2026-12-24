import XCTest
@testable import TravelKit

/// Add plan → a post's link: what's filled in, and what never is.
@MainActor
final class PlanPrefillTests: XCTestCase {
    typealias F = PlanPrefill.Fields
    let blank = F(kind: .activity, status: .planned)
    let pizza = PostPlace(title: "Juliana's Pizza", kind: .food, location: "Brooklyn, New York, USA")
    let statue = PostPlace(title: "Statue of Liberty")

    func testFillsTypeTitleStatusAndWhere() {
        var p = PlanPrefill()
        XCTAssertEqual(p.fill(blank, with: pizza), F(kind: .food, status: .idea, title: "Juliana's Pizza", location: "Brooklyn, New York, USA"))
        var q = PlanPrefill()
        XCTAssertEqual(q.fill(blank, with: statue).location, "")
    }

    func testWhatWasTypedOrPickedStays() {
        var p = PlanPrefill()
        p.kindPicked = true; p.statusPicked = true
        let mine = F(kind: .hotel, status: .booked, title: "Dinner with Ana", location: "Queens")
        XCTAssertEqual(p.fill(mine, with: pizza), mine)
        XCTAssertEqual(p.takeBack(mine), mine)
        // Spaces aren't a title.
        var q = PlanPrefill()
        XCTAssertEqual(q.fill(F(kind: .activity, status: .planned, title: "  "), with: pizza).title, "Juliana's Pizza")
    }

    func testAnotherPlaceReplacesTheFirstButNotEdits() {
        var p = PlanPrefill()
        var form = p.fill(blank, with: pizza)
        form.title = "Pizza night"
        XCTAssertEqual(p.fill(form, with: statue), F(kind: .activity, status: .idea, title: "Pizza night"), "the first place's where doesn't stay behind")
    }

    func testClearingTheLinkBringsTheFormBack() {
        var p = PlanPrefill()
        var form = p.fill(blank, with: pizza)
        XCTAssertEqual(p.takeBack(form), blank)
        form = p.fill(blank, with: pizza)
        p.statusPicked = true
        form.status = .booked
        XCTAssertEqual(p.takeBack(form), F(kind: .activity, status: .booked))
    }

    func testTheLinkSavedWithThePlanHasNoTracking() {
        XCTAssertEqual(PostLink.plain("https://www.instagram.com/p/abc/?igsh=x#y"), "https://www.instagram.com/p/abc/")
    }

    func testDemoReadsOnePlaceAndKeepsTheLink() async throws {
        let demo = DemoService()
        let one = try await demo.readPost(url: "https://www.instagram.com/p/one-place/", text: nil, note: nil, useAI: true)
        XCTAssertEqual(one.places.map(\.kind), [.food])
        let item = try await demo.addItem(trip: 1, ["title": "Juliana's Pizza", "url": .string("https://www.instagram.com/p/one-place/")])
        XCTAssertEqual(item.url, "https://www.instagram.com/p/one-place/")
    }
}
