import XCTest
@testable import TravelKit

final class MapLinksTests: XCTestCase {
    func testGoogleDirectionsUsesTheLastStopAsDestinationAndTheRestAsWaypoints() throws {
        let url = try XCTUnwrap(MapLinks.googleDirections([
            MapStop(name: "Hotel", lat: 40.7, lng: -74.0),
            MapStop(name: "Ferry", address: "Battery Park, New York"),
            MapStop(name: "Empire State", lat: 40.748, lng: -73.985),
        ]))
        let q = Dictionary(uniqueKeysWithValues: try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(url.host, "www.google.com")
        XCTAssertEqual(q["api"], "1")
        XCTAssertEqual(q["destination"], "40.748,-73.985")
        XCTAssertEqual(q["waypoints"], "40.7,-74.0|Battery Park, New York")
        XCTAssertEqual(q["travelmode"], "driving")
    }

    func testOneStopHasNoWaypointsAndAnAddressIsEncoded() throws {
        let url = try XCTUnwrap(MapLinks.googleDirections([MapStop(name: "Casa", address: "SQS 308, Brasília")]))
        XCTAssertFalse(url.absoluteString.contains("waypoints"))
        XCTAssertTrue(url.absoluteString.contains("destination=SQS%20308,%20Bras%C3%ADlia"), url.absoluteString)
    }

    func testNoCoordinateNorAddressGivesNoLink() {
        XCTAssertNil(MapLinks.googleDirections([MapStop(name: "Somewhere")]))
        XCTAssertNil(MapLinks.appleDirections(MapStop(name: "Somewhere", address: "  ")))
    }

    func testPlaceLinks() throws {
        let p = MapStop(name: "Joe's Pizza", lat: 40.73, lng: -74.0, address: "7 Carmine St")
        XCTAssertEqual(MapLinks.googlePlace(p)?.absoluteString, "https://www.google.com/maps/search/?api=1&query=Joe's%20Pizza,%207%20Carmine%20St")
        XCTAssertEqual(MapLinks.applePlace(p)?.absoluteString, "https://maps.apple.com/?q=Joe's%20Pizza&ll=40.73,-74.0")
        XCTAssertEqual(MapLinks.appleDirections(p)?.absoluteString, "https://maps.apple.com/?daddr=40.73,-74.0&dirflg=d")
    }

    func testGoogleAppScheme() throws {
        let web = try XCTUnwrap(MapLinks.googlePlace(MapStop(name: "MoMA")))
        XCTAssertEqual(MapLinks.googleApp(web)?.absoluteString, "comgooglemapsurl://www.google.com/maps/search/?api=1&query=MoMA")
    }
}
