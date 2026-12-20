import XCTest
@testable import TravelKit

final class ProfileTests: XCTestCase {
    func testDecodesProfileAndPictures() throws {
        let json = #"""
        {"user":{"id":7,"email":"a@example.com","name":"Ana Lima","is_admin":false,"created_at":"2026-03-02T10:00:00.000Z",
          "home_city":"Brasília","home_airport":"BSB","home_airport_city":"Brasília","currency":"BRL","birthday":"08-17",
          "picture":{"kind":"avatar","avatar":"a07","bg":"fff0b8","initials":"AL","color":"#0a84ff"}},
         "stats":{"trips":12,"countries":5,"days_away":96}}
        """#
        let p = try TravelService_decoder().decode(ProfileInfo.self, from: Data(json.utf8))
        XCTAssertEqual(p.user.homeAirport, "BSB")
        XCTAssertEqual(p.user.picture?.avatar, "a07")
        XCTAssertEqual(p.stats.daysAway, 96)
        XCTAssertEqual(Birthday.parts(p.user.birthday)?.month, 8)
        XCTAssertEqual(Birthday.parts(p.user.birthday)?.day, 17)

        let inbox = ##"{"items":[{"id":1,"type":"joined","title":"Marina joined","body":"","read":false,"created_at":"2026-12-19T10:00:00Z","expires_at":"2026-12-26T10:00:00Z","actor":{"id":6,"name":"Marina","picture":{"kind":"photo","url":"/pictures/6?v=3","initials":"MA","color":"#30b158"}}}],"unread":1,"keep_days":7}"##
        let list = try TravelService_decoder().decode(InboxList.self, from: Data(inbox.utf8))
        XCTAssertEqual(list.items.first?.actor?.picture?.url, "/pictures/6?v=3")
    }

    func testAvatarsAndInitials() {
        XCTAssertEqual(Picture.avatars.count, 18)
        XCTAssertEqual(Picture.avatars.first, "a01")
        XCTAssertEqual(Picture.avatars.last, "a18")
        XCTAssertEqual(Picture.backgrounds.count, 8)
        XCTAssertEqual(Picture.initials("Ana Maria Lima"), "AL")
        XCTAssertEqual(Picture.initials("Bruno"), "BR")
        XCTAssertNil(Birthday.parts("13-01"))
        XCTAssertEqual(Birthday.text(month: 2, day: 9), "02-09")
    }

    func testDemoProfileSavesAndPicksAvatar() async throws {
        let demo = DemoService()
        var p = try await demo.profile()
        XCTAssertEqual(p.user.homeAirport, "BSB")
        p = try await demo.saveProfile(["name": "Alex Silva", "home_airport": "lis"])
        XCTAssertEqual(p.user.name, "Alex Silva")
        XCTAssertEqual(p.user.homeAirport, "LIS")
        do { _ = try await demo.saveProfile(["home_airport": "ZZZ"]); XCTFail("unknown airport") }
        catch { XCTAssertEqual((error as? APIError)?.reason, "bad_airport") }
        p = try await demo.pickAvatar("a05", bg: "dcd6ff")
        XCTAssertEqual(p.user.picture?.kind, "avatar")
        XCTAssertEqual(p.user.picture?.avatar, "a05")
        p = try await demo.useInitials()
        XCTAssertEqual(p.user.picture?.kind, "initials")
    }
}

private func TravelService_decoder() -> JSONDecoder { Coders.decoder }
