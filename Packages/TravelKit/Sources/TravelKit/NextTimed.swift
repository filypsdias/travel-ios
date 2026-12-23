import Foundation

/// UX 09A: what Today puts first.
public extension Item {
    /// The place to head to: the address if there is one, else the location.
    var place: String? { [address, location].compactMap { $0 }.first { !$0.isEmpty } }

    /// The moment it starts. Its date and time are local to `startTz`; without one, to the phone's zone.
    func startInstant(in fallback: TimeZone = .current) -> Date? {
        guard let startDate, let startTime, !startTime.isEmpty else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = startTz.flatMap(TimeZone.init(identifier:)) ?? fallback
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: "\(startDate) \(startTime.prefix(5))")
    }
}

public extension TripFull {
    /// The next plan with a time that hasn't started yet, compared as moments so time zones don't reorder them.
    func nextTimed(now: Date = Date(), zone: TimeZone = .current) -> Item? {
        items.filter { $0.kind != .note && $0.status != .cancelled && $0.status != .idea }
            .compactMap { item in item.startInstant(in: zone).map { (item, $0) } }
            .filter { $0.1 >= now }
            .min { $0.1 < $1.1 }?.0
    }

    /// A day inside the trip with nothing starting on it.
    func isFreeDay(now: Date = Date()) -> Bool {
        let today = Fmt.today(now)
        guard let start = trip.startDate, let end = trip.endDate, start <= today, today <= end else { return false }
        return !items.contains { $0.kind != .note && $0.status != .cancelled && $0.status != .idea && $0.startDate == today }
    }
}
