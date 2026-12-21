import XCTest
@testable import TravelKit

/// QA round C: each day shows its city on a several-city trip (F-23).
final class RoundCTests: XCTestCase {
    func testEachDayShowsItsCity() throws {
        let json = #"""
        {"trip":{"id":4,"title":"East Coast","destinations":"New York, Philadelphia, Washington","start_date":"2027-04-10","end_date":"2027-04-23"},
         "members":[],"photos":[],"travellers":[],"tasks":[],
         "items":[{"id":1,"kind":"hotel","status":"booked","title":"Hotel NY","start_date":"2027-04-10","end_date":"2027-04-16","location":"Midtown, New York"},
                  {"id":2,"kind":"activity","status":"idea","title":"Liberty Bell","start_date":"2027-04-17","location":"Independence Mall, Philadelphia"},
                  {"id":3,"kind":"activity","status":"idea","title":"Air and Space","start_date":"2027-04-20","location":"National Mall, Washington"}]}
        """#
        let f = try Coders.decoder.decode(TripFull.self, from: Data(json.utf8))
        XCTAssertEqual(f.cities, ["New York", "Philadelphia", "Washington"])
        let c = f.dayCities()
        XCTAssertEqual(c["2027-04-10"], "New York")
        XCTAssertEqual(c["2027-04-16"], "New York") // check-out day: still where it was
        XCTAssertEqual(c["2027-04-17"], "New York → Philadelphia")
        XCTAssertEqual(c["2027-04-18"], "Philadelphia")
        XCTAssertEqual(c["2027-04-20"], "Philadelphia → Washington")
        XCTAssertEqual(c["2027-04-23"], "Washington")
        // One city: every day is in it.
        let one = try Coders.decoder.decode(TripFull.self, from: Data(#"{"trip":{"id":5,"title":"Lisbon","destinations":"Lisbon","start_date":"2027-05-01","end_date":"2027-05-03"},"members":[],"photos":[],"travellers":[],"tasks":[],"items":[]}"#.utf8))
        XCTAssertEqual(one.dayCities()["2027-05-02"], "Lisbon")
    }
}
