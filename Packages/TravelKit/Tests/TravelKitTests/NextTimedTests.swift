import XCTest
@testable import TravelKit

final class NextTimedTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2027-03-10T12:00:00Z")!
    private let utc = TimeZone(identifier: "UTC")!

    private func full(_ items: [Item]) -> TripFull {
        var trip = DemoData.trip().trip
        trip.startDate = "2027-03-09"
        trip.endDate = "2027-03-12"
        return TripFull(trip: trip, members: [], items: items, photos: [], travellers: [], tasks: [])
    }

    private func item(_ id: Int, _ date: String, _ time: String?, tz: String? = nil, status: ItemStatus = .booked) -> Item {
        var i = Item(id: id, kind: .flight, status: status, title: "Plan \(id)", startDate: date, startTime: time)
        i.startTz = tz
        return i
    }

    func testNextIsTheEarliestMomentNotTheEarliestClockTime() {
        // 14:00 in Tokyo is 05:00 UTC (already gone); 10:00 in São Paulo is 13:00 UTC (still ahead).
        let trip = full([item(1, "2027-03-10", "14:00", tz: "Asia/Tokyo"), item(2, "2027-03-10", "10:00", tz: "America/Sao_Paulo"),
                         item(3, "2027-03-10", "15:00", tz: "UTC"), item(4, "2027-03-10", nil),
                         item(5, "2027-03-10", "12:30", tz: "UTC", status: .cancelled)])
        XCTAssertEqual(trip.nextTimed(now: now, zone: utc)?.id, 2)
    }

    func testFreeDayOnlyInsideTheTripWithNothingStartingToday() {
        XCTAssertTrue(full([item(1, "2027-03-11", "09:00")]).isFreeDay(now: now))
        XCTAssertFalse(full([item(1, "2027-03-10", nil)]).isFreeDay(now: now))
        XCTAssertFalse(full([]).isFreeDay(now: ISO8601DateFormatter().date(from: "2027-04-01T12:00:00Z")!))
    }
}
