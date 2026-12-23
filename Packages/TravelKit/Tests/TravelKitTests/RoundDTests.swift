import XCTest
@testable import TravelKit

/// QA round D: a new trip's default documents don't badge the Trip tab (F-75).
final class RoundDTests: XCTestCase {
    func testDefaultDocumentsDontCountAsWarnings() throws {
        func trip(_ docs: String) throws -> TripFull {
            let json = #"{"trip":{"id":6,"title":"Lisbon"},"members":[],"photos":[],"tasks":[],"items":[],"travellers":[{"id":3,"name":"A","documents":["# + docs + #"]}]}"#
            return try Coders.decoder.decode(TripFull.self, from: Data(json.utf8))
        }
        let fresh = #"{"id":1,"kind":"insurance","label":"","status":"todo","notes":"","warnings":[{"level":"bad","text":"Still to get"}]},"#
            + #"{"id":2,"kind":"other","status":"todo","warnings":[{"level":"warn","text":"Check if you need one"}]}"#
        XCTAssertEqual(try trip(fresh).warningCount, 0)
        // Once filled in, its warnings count.
        let filled = #"{"id":1,"kind":"insurance","label":"","status":"todo","expires":"2027-01-10","warnings":[{"level":"bad","text":"Expires before the trip"}]},"#
            + #"{"id":2,"kind":"other","status":"applied","warnings":[{"level":"warn","text":"Not yet granted"}]}"#
        XCTAssertEqual(try trip(filled).warningCount, 2)
    }
}
