import XCTest
@testable import TravelKit

/// Must-see places (board 5): the two widgets decode as the server sends them, the answers go back in its shape,
/// and the demo keeps the rules: pins and likes end up in the days, skipped places never do, "Nothing in mind" skips.
extension TravelKitTests {
    func testMustSeeWidgetsDecode() throws {
        let pick = try Coders.decoder.decode(PlanReply.self, from: Data(#"""
        {"reply":"Anything you already want to see?","ask":"mustsee","chips":["Done · show me ideas","Nothing in mind yet"],
         "ui":{"type":"mustsee_pick","props":{"destination":"New York","pins":[{"key":"wish:a broadway show","name":"a Broadway show","wish":true},{"name":"no key"}],
           "labels":{"done":"Done · show me ideas","none":"Nothing in mind yet","addText":"Add “{text}”","skippedN":"{n} skipped"}}}}
        """#.utf8))
        guard case .mustPick(let p)? = pick.ui else { return XCTFail("mustsee_pick widget") }
        XCTAssertEqual(pick.ui?.topic, "mustsee")
        XCTAssertEqual(p.pins.map(\.name), ["a Broadway show"], "a pin without a key is left out")
        XCTAssertTrue(p.pins[0].wish)
        XCTAssertEqual(p.labels.text("addText", ["text": "Hamilton"]), "Add “Hamilton”")
        XCTAssertEqual(p.labels.text("skippedN", ["n": "2"]), "2 skipped", "camelCase label keys survive the snake_case decoder")

        let cards = try Coders.decoder.decode(PlanUI.self, from: Data(#"""
        {"type":"mustsee_cards","props":{"destination":"New York","days":6,"cards":[
          {"key":"en:Central Park Zoo","name":"Central Park Zoo","desc":"Zoo · Manhattan","photo":"https://upload.wikimedia.org/x.jpg","credit":"Tim Rodenberg / Wikimedia Commons",
           "license":"CC BY 2.0","url":"https://en.wikipedia.org/wiki/Central_Park_Zoo","tag":"Toddlers · animals","bullets":["🦭 Sea lions","👶 Small","⏱️ ~2 h (estimate)"]}],
          "pins":[],"liked":[],"skipped":[],"labels":{"draftN":"Draft with {n} must-sees"}}}
        """#.utf8))
        guard case .mustCards(let c) = cards else { return XCTFail("mustsee_cards widget") }
        XCTAssertEqual(c.days, 6)
        XCTAssertEqual(c.cards.first?.tag, "Toddlers · animals")
        XCTAssertEqual(c.cards.first?.bullets.count, 3)
        XCTAssertEqual(c.cards.first?.credit, "Tim Rodenberg / Wikimedia Commons")

        // Kept with the chat: the widget survives a round trip.
        let back = try JSONDecoder().decode(PlanUI.self, from: JSONEncoder().encode(cards))
        XCTAssertEqual(back, cards)

        let place = try Coders.decoder.decode(PlanPlace.self, from: Data(#"{"name":"Statue of Liberty","must":"pin","lat":40.6892,"lng":-74.0445}"#.utf8))
        XCTAssertEqual(place.must, "pin")
        XCTAssertNil(try Coders.decoder.decode(PlanPlace.self, from: Data(#"{"name":"X","must":"maybe"}"#.utf8)).must)
    }

    func testMustSeeAnswers() {
        let pins = PlanAnswer.mustPins([MustPlace(key: "en:Statue of Liberty", name: "Statue of Liberty"), .wish("a Broadway show"),
                                        MustPlace(key: "wish:hamilton", name: "Hamilton", wish: true)]).json
        XCTAssertEqual(pins["topic"]?.string, "mustsee")
        let list = pins["pins"]?.array ?? []
        XCTAssertEqual(list[0]["key"]?.string, "en:Statue of Liberty")
        XCTAssertEqual(list[1]["text"]?.string, "a Broadway show", "a new wish goes as the person's words")
        XCTAssertEqual(list[2]["key"]?.string, "wish:hamilton", "a wish the server already has goes by its key")
        XCTAssertEqual(PlanAnswer.mustNone.json["none"], true)
        let done = PlanAnswer.mustCards(liked: ["en:A"], skipped: ["en:B"], more: false).json
        XCTAssertEqual(done["done"], true); XCTAssertNil(done["more"])
        XCTAssertEqual(done["liked"]?.array?.compactMap(\.string), ["en:A"])
        XCTAssertEqual(PlanAnswer.mustCards(liked: [], skipped: [], more: true).json["more"], true)
    }

    func testMustSeeDemoFlow() throws {
        var d = PlanDraft(destination: "New York", startDate: "2027-05-10", endDate: "2027-05-14", travelers: 4, kids: "2 children")
        var m = DemoPlanner.Must()
        let ask = DemoPlanner.mustAsk(&m, draft: d)
        guard case .mustPick? = ask.ui else { return XCTFail("asks W12a") }
        XCTAssertEqual(DemoPlanner.brief(d, must: m).items.first { $0.topic == "mustsee" }?.state, "unknown")

        let cards = DemoPlanner.mustAnswer(.mustPins([MustPlace(key: "en:Statue of Liberty", name: "Statue of Liberty"), .wish("a Broadway show")]), &m, draft: d, today: Date())
        guard case .mustCards(let c)? = cards.ui else { return XCTFail("shows W12b") }
        XCTAssertEqual(c.cards.count, 5)
        XCTAssertFalse(c.cards.contains { $0.name == "Statue of Liberty" }, "a pin isn't suggested again")
        XCTAssertTrue(c.cards.allSatisfy { $0.photo != nil && $0.credit != nil && $0.bullets.count == 3 })
        XCTAssertEqual(DemoPlanner.brief(d, must: m).items.first { $0.topic == "mustsee" }?.label, "2 + picking…")

        let keys = c.cards.map(\.key)
        let liked = [keys[0], keys[1], keys[3]], skipped = [keys[2], keys[4]]
        let r = DemoPlanner.mustAnswer(.mustCards(liked: liked, skipped: skipped, more: false), &m, draft: d, today: Date())
        d = try XCTUnwrap(r.draft)
        let places = d.days.flatMap(\.places)
        for k in liked { XCTAssertEqual(places.first { "en:" + $0.name == k }?.must, "like", "\(k) is in the days, liked") }
        XCTAssertEqual(places.first { $0.name == "Statue of Liberty" }?.must, "pin")
        XCTAssertTrue(places.contains { $0.must == "pin" && $0.why.contains("a Broadway show") }, "the wish became a real place")
        for k in skipped { XCTAssertFalse(places.contains { "en:" + $0.name == k }, "\(k) was skipped") }
        XCTAssertEqual(DemoPlanner.brief(d, must: m).items.first { $0.topic == "mustsee" }?.state, "known")

        // "Nothing in mind yet": straight to the cards, nothing pinned.
        var n = DemoPlanner.Must()
        _ = DemoPlanner.mustAsk(&n, draft: d)
        let none = DemoPlanner.mustAnswer(.mustNone, &n, draft: d, today: Date())
        guard case .mustCards(let nc)? = none.ui else { return XCTFail("none skips to the cards") }
        XCTAssertTrue(nc.pins.isEmpty); XCTAssertEqual(nc.cards.count, 5)
    }
}
