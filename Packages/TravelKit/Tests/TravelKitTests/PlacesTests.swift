import XCTest
@testable import TravelKit

/// Airports and places found by name, so nobody has to know a code.
final class PlacesTests: XCTestCase {
    func testDecodesTheServersAirports() throws {
        let json = #"{"airports":[{"code":"MUC","city":"Munich","name":"Franz Josef Strauss","country":"DE"},{"code":"FMM","city":"Munich","name":"Memmingen"}],"match":{"code":"MUC","city":"Munich","name":"Franz Josef Strauss","country":"DE"}}"#
        let r = try Coders.decoder.decode(AirportSearch.self, from: Data(json.utf8))
        XCTAssertEqual(r.airports.map(\.code), ["MUC", "FMM"])
        XCTAssertEqual(r.match?.label, "MUC · Munich")
        XCTAssertEqual(r.airports[1].detail(), "Memmingen", "No country, no dot")
        XCTAssertNil(try Coders.decoder.decode(AirportSearch.self, from: Data(#"{"airports":[],"match":null}"#.utf8)).match)
    }

    func testTheSearchIsWrittenSafely() {
        XCTAssertEqual(LiveService.search("/api/airports", "São + a&b"), "/api/airports?q=S%C3%A3o%20%2B%20a%26b")
    }

    func testAPlaceKeepsItsRegion() {
        XCTAssertEqual(PlaceHit(name: "Portland", region: "Maine, United States").value, "Portland, Maine, United States")
        XCTAssertEqual(PlaceHit(name: "Portland").value, "Portland")
    }

    func testTheDemoFindsByCityWithoutAccents() async throws {
        let demo = DemoService()
        let found = try await demo.airports("brasilia")
        XCTAssertEqual(found.match?.code, "BSB")
        let two = try await demo.airports("sao paulo")
        XCTAssertEqual(two.airports.map(\.code), ["GRU", "CGH"])
        let none = try await demo.airports("nowhere")
        XCTAssertTrue(none.airports.isEmpty); XCTAssertNil(none.match)
        let short = try await demo.airports("b")
        XCTAssertTrue(short.airports.isEmpty)
    }

    func testTheProfileTakesAnAirportItCanName() async throws {
        let demo = DemoService()
        let me = try await demo.saveProfile(["home_airport": .string("LIS")])
        XCTAssertEqual(me.user.homeAirportCity, "Lisbon")
        do { _ = try await demo.saveProfile(["home_airport": .string("QQQ")]); XCTFail("Not an airport") }
        catch { XCTAssertEqual((error as? APIError)?.reason, "bad_airport") }
    }
}
