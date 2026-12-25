import XCTest
@testable import TravelKit

final class ExploreTests: XCTestCase {
    func testQueryLeavesOutWhatWasSkipped() throws {
        let data = try JSONEncoder().encode(ExploreQuery(origin: " BSB "))
        let o = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(o.keys.sorted(), ["origin"])
        XCTAssertEqual(o["origin"] as? String, "BSB")
    }

    func testAtMostSixInterests() {
        XCTAssertEqual(ExploreQuery(origin: "BSB", interests: (1...9).map(String.init)).interests?.count, 6)
    }

    func testReplyWithoutOptionalFields() throws {
        let r = try JSONDecoder().decode(ExploreReply.self, from: Data(#"{"ideas":[{"city":"Sample Bay"}]}"#.utf8))
        XCTAssertEqual(r.ideas.first?.city, "Sample Bay")
        XCTAssertNil(r.ideas.first?.when)
    }

    func testSearchLinkEscapesTheRoute() {
        let url = ExploreIdea(city: "São Paulo").searchURL(from: "A & B", language: "pt-BR")?.absoluteString ?? ""
        XCTAssertTrue(url.contains("%26"))
        XCTAssertTrue(url.hasSuffix("hl=pt-BR"))
    }

    func testDatesGoWithTheQuestionAndTheLink() throws {
        let o = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(ExploreQuery(origin: "BSB", depart: "2027-04-22", back: "2027-04-28"))) as? [String: Any])
        XCTAssertEqual(o["depart"] as? String, "2027-04-22"); XCTAssertEqual(o["return"] as? String, "2027-04-28")
        XCTAssertNil(ExploreQuery(origin: "BSB", back: "2027-04-28").back, "No return without a departure")
        func words(_ depart: String?, _ back: String?) -> String? {
            URLComponents(url: ExploreIdea(city: "Porto", country: "Portugal").searchURL(from: "BSB", depart: depart, back: back, language: "en")!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
        }
        XCTAssertEqual(words("2027-04-22", "2027-04-28"), "Flights from BSB to Porto, Portugal on 2027-04-22 through 2027-04-28")
        XCTAssertEqual(words("2027-04-22", nil), "Flights from BSB to Porto, Portugal on 2027-04-22 one way")
        XCTAssertEqual(words(nil, nil), "Flights from BSB to Porto, Portugal")
    }

    func testAnIdeasAirport() throws {
        XCTAssertEqual(try JSONDecoder().decode(ExploreReply.self, from: Data(#"{"ideas":[{"city":"Porto","code":"OPO"}]}"#.utf8)).ideas.first?.code, "OPO")
    }
}
