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
}
