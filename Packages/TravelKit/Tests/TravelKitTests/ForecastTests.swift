import XCTest
@testable import TravelKit

final class ForecastTests: XCTestCase {
    func testReadsTheServersReply() throws {
        let json = #"{"state":"ok","start_date":"2027-03-20","today":"2027-03-15","opens":null,"days":[{"date":"2027-03-20","place":null,"condition":"rain","high_c":21.4,"low_c":14,"precip_pct":null}],"missing":["2027-03-25"],"updated_at":"2027-03-15T09:00:00.000Z","attribution":{"name":"Apple Weather","url":"https://weatherkit.apple.com/legal-attribution.html"},"items":[{"key":"umbrella","why":"rain","dates":["2027-03-20"],"title":"Umbrella","on_list":false,"due_date":"2027-03-19"},{"key":"sweater","why":"cool","dates":["2027-03-20"],"title":"Sweater","on_list":true,"due_date":null}]}"#
        let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase
        let f = try d.decode(TripForecast.self, from: Data(json.utf8))
        XCTAssertEqual(f.days[0].highC, 21.4); XCTAssertNil(f.days[0].place); XCTAssertNil(f.days[0].precipPct)
        XCTAssertEqual(f.missing, ["2027-03-25"])
        XCTAssertEqual(f.groups.map(\.why), ["rain", "cool"])
        XCTAssertEqual(f.items[0].body, .object(["list": "packing", "title": "Umbrella", "due_date": "2027-03-19"]))
        XCTAssertEqual(f.items[1].body, .object(["list": "packing", "title": "Sweater"]))
    }
    func testNoForecastReply() throws {
        let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase
        let f = try d.decode(TripForecast.self, from: Data(#"{"state":"too_early","opens":"2027-03-11","days":[],"missing":[],"updated_at":null,"attribution":null,"items":[]}"#.utf8))
        XCTAssertEqual(f.state, "too_early"); XCTAssertEqual(f.opens, "2027-03-11"); XCTAssertTrue(f.groups.isEmpty)
    }
    func testDemoAddsAndTakesBack() async throws {
        let s = DemoService(), f = try await s.forecast(trip: 1)
        XCTAssertEqual(f.state, "ok"); XCTAssertFalse(f.days.isEmpty)
        XCTAssertTrue(Set(f.days.map(\.date)).isDisjoint(with: f.missing))
        let open = f.items.filter { !$0.onList }
        XCTAssertFalse(open.isEmpty)
        let r = try await s.addPicks(trip: 1, open.map(\.body))
        XCTAssertEqual(r.added.count, open.count)
        let after = try await s.forecast(trip: 1)
        XCTAssertTrue(after.items.allSatisfy(\.onList))
        _ = try await s.undoPicks(trip: 1, r.added)
        let back = try await s.forecast(trip: 1)
        XCTAssertEqual(back, TripForecast(state: f.state, days: f.days, missing: f.missing, updatedAt: back.updatedAt, items: f.items))
    }
}
