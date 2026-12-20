import XCTest
@testable import TravelKit

/// TestFlight round 1: the in-app language, place info (photos, stars, links), meals on day places and
/// widgets opening again with an earlier answer.
final class Round1Tests: XCTestCase {
    func testLanguageMatchesThePhone() {
        XCTAssertEqual(AppLanguage.match(["pt-BR"]), "pt-BR")
        XCTAssertEqual(AppLanguage.match(["pt"]), "pt-BR")
        XCTAssertEqual(AppLanguage.match(["pt-PT"]), "pt-PT")
        XCTAssertEqual(AppLanguage.match(["es-MX"]), "es-419")
        XCTAssertEqual(AppLanguage.match(["es-ES"]), "es-ES")
        XCTAssertEqual(AppLanguage.match(["zh-Hant-TW", "de-DE"]), "de")
        XCTAssertEqual(AppLanguage.match(["zh-Hans-CN"]), "zh-Hans")
        XCTAssertEqual(AppLanguage.match(["ko-KR"]), "en")
        XCTAssertEqual(AppLanguage.match(["en_GB"]), "en")
        XCTAssertEqual(AppLanguage.all.count, 10)
    }

    func testChosenLanguageIsKeptAndChecked() {
        let d = UserDefaults(suiteName: "round1-\(UUID().uuidString)")!
        AppLanguage.defaults = d
        defer { AppLanguage.defaults = .standard }
        XCTAssertNil(AppLanguage.chosen)
        XCTAssertEqual(AppLanguage.current(preferred: ["fr-FR"]), "fr")
        AppLanguage.chosen = "ja"
        XCTAssertEqual(AppLanguage.current(preferred: ["fr-FR"]), "ja")
        AppLanguage.chosen = "klingon"
        XCTAssertNil(AppLanguage.chosen, "Unknown languages are Automatic")
        AppLanguage.chosen = "de"; AppLanguage.chosen = nil
        XCTAssertNil(AppLanguage.chosen)
    }

    func testPlacesInfoDecodes() throws {
        let json = #"""
        {"source":"google","places":[
          {"name":"Jacob's Pickles","area":"Upper West Side","photo":"/api/places/photo?ref=abc","photo_credit":"Ana","rating":4.6,"reviews":12034,
           "price_level":2,"website":"https://jacobspickles.com","phone":"+1 212","address":"509 Amsterdam Ave","lat":40.7,"lng":-73.9,
           "google_maps_url":"https://maps.google.com/?cid=1","wiki_url":null,"summary":"Southern comfort food","open_hours":["Mon: 9–23"]},
          null,
          {"name":"Bryant Park","rating":9,"price_level":"x","open_hours":"Mon: 7–22\nTue: 7–22"}
        ]}
        """#
        let r = try Coders.decoder.decode(PlacesInfo.self, from: Data(json.utf8))
        XCTAssertEqual(r.source, "google")
        XCTAssertEqual(r.places.count, 3)
        let a = try XCTUnwrap(r.places[0])
        XCTAssertEqual(a.rating, 4.6); XCTAssertEqual(a.reviews, 12034); XCTAssertEqual(a.priceSymbols, "$$")
        XCTAssertEqual(a.photoCredit, "Ana"); XCTAssertEqual(a.googleMapsUrl, "https://maps.google.com/?cid=1")
        XCTAssertNil(a.wikiUrl); XCTAssertEqual(a.openHours, ["Mon: 9–23"])
        XCTAssertEqual(a.ratingText(Locale(identifier: "pt-BR")), "4,6")
        XCTAssertNil(r.places[1])
        let b = try XCTUnwrap(r.places[2])
        XCTAssertNil(b.rating, "A rating outside 1–5 is dropped"); XCTAssertNil(b.priceLevel)
        XCTAssertEqual(b.openHours.count, 2)
        let q = [PlaceQuery(name: "Jacob's Pickles", area: "Upper West Side"), PlaceQuery(name: "Nowhere"), PlaceQuery(name: "Bryant Park")]
        let keyed = r.byKey(q)
        XCTAssertEqual(keyed.count, 2)
        XCTAssertEqual(keyed[q[0].key]?.name, "Jacob's Pickles")
    }

    func testMealOnDayPlaces() throws {
        let json = #"{"name":"Katz's","kind":"food","meal":"lunch"}"#
        XCTAssertEqual(try Coders.decoder.decode(PlanPlace.self, from: Data(json.utf8)).meal, "lunch")
        let odd = #"{"name":"Katz's","kind":"food","meal":"brunchy"}"#
        XCTAssertNil(try Coders.decoder.decode(PlanPlace.self, from: Data(odd.utf8)).meal)
    }

    func testDemoHasMealsAndPlaceCards() async throws {
        let days = DemoPlanner.days(start: Date())
        let food = days.flatMap(\.places).filter { $0.kind == "food" }
        XCTAssertFalse(food.isEmpty)
        XCTAssertTrue(food.allSatisfy { $0.meal != nil }, "Every demo meal says which one it is")
        XCTAssertTrue(days.flatMap(\.places).filter { $0.kind != "food" }.allSatisfy { $0.meal == nil })
        let q = days[0].places.map { PlaceQuery(name: $0.name, area: $0.area, lat: $0.lat, lng: $0.lng) }
        let r = try await DemoService().placesInfo(destination: "New York", places: q)
        XCTAssertEqual(r.places.count, q.count)
        XCTAssertEqual(r.places.compactMap { $0?.name }, q.map(\.name), "Same order as asked")
        XCTAssertNotNil(r.places[0]?.rating)
    }

    func testWidgetsOpenWithTheEarlierAnswer() {
        let who = PlanUI.who(.init(adults: 2, needOptions: [.init(id: "naps", label: "Naps")]))
        guard case .who(let w) = who.prefilled(with: .who(adults: 3, kids: 1, babies: 0, ages: [4], needs: ["naps"])) else { return XCTFail() }
        XCTAssertEqual([w.adults, w.kids], [3, 1]); XCTAssertEqual(w.ages, [4]); XCTAssertEqual(w.needs, ["naps"])

        let when = PlanUI.when(.init(months: [.init(value: "2027-04", label: "April")]))
        guard case .when(let d) = when.prefilled(with: .dates(start: "2027-04-10", end: "2027-04-15")) else { return XCTFail() }
        XCTAssertEqual(d.mode, "dates"); XCTAssertEqual(d.start, "2027-04-10"); XCTAssertEqual(d.end, "2027-04-15")
        guard case .when(let m) = when.prefilled(with: .month("2027-04", nights: 7)) else { return XCTFail() }
        XCTAssertEqual(m.mode, "month"); XCTAssertEqual(m.month, "2027-04"); XCTAssertEqual(m.nights, 7)

        let tiles = PlanUI.tiles(.init(topic: "interests", options: [.init(id: "food", label: "Food")]))
        guard case .tiles(let t) = tiles.prefilled(with: .tiles("interests", ids: ["food"])) else { return XCTFail() }
        XCTAssertEqual(t.selected, ["food"])

        // "I don't know" and another topic's answer open it as first asked.
        XCTAssertEqual(who.prefilled(with: .dontKnow("who")), who)
        XCTAssertEqual(who.prefilled(with: .month("2027-04", nights: 7)), who)

        let pins = [MustPlace(key: "en:Central Park", name: "Central Park")]
        let pick = PlanUI.mustPick(.init(destination: "New York", pins: [], labels: MustLabels()))
        guard case .mustPick(let p) = pick.prefilled(with: .mustPins(pins)) else { return XCTFail() }
        XCTAssertEqual(p.pins, pins)
    }

    func testAnswersAreKeptWithTheChat() throws {
        let a = PlanAnswer.mustPins([MustPlace(key: "en:Central Park", name: "Central Park")])
        let back = try JSONDecoder().decode(PlanAnswer.self, from: JSONEncoder().encode(a))
        XCTAssertEqual(back, a)
        XCTAssertNil(a.json["picked"], "The picked places never go to the server")
    }
}
