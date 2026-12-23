import XCTest
@testable import TravelKit

final class JoinLinkTests: XCTestCase {
    func testOnlyOurHttpsJoinLinksGiveACode() {
        XCTAssertEqual(AppLink.joinCode(in: URL(string: "https://console.tripola.app/j/LX7K4P9Q")!), "LX7K4P9Q")
        XCTAssertNil(AppLink.joinCode(in: URL(string: "http://console.tripola.app/j/LX7K4P9Q")!))
        XCTAssertNil(AppLink.joinCode(in: URL(string: "https://example.com/j/LX7K4P9Q")!))
        XCTAssertNil(AppLink.joinCode(in: URL(string: "https://tripola.app/j/abc")!))
        XCTAssertNil(AppLink.joinCode(in: URL(string: "https://tripola.app/verify?token=x")!))
    }
}
