import Foundation

/// Each person's flight alert choices, shared with the website (Account → Notifications).
public struct NotifyPrefs: Codable, Sendable, Hashable {
    public struct Timed: Codable, Sendable, Hashable {
        public var on: Bool
        public var hours: Double
        public init(on: Bool, hours: Double) { self.on = on; self.hours = hours }
    }
    /// "Your flight is near: check in", so many hours before take-off.
    public var checkin: Timed
    /// "Time to go to the airport".
    public var leave: Timed
    /// The booked time changed.
    public var changes: Bool
    /// Took off, landed.
    public var live: Bool
    /// Not in the air well after its time.
    public var delay: Bool
    public init(checkin: Timed = .init(on: true, hours: 24), leave: Timed = .init(on: true, hours: 3), changes: Bool = true, live: Bool = true, delay: Bool = true) {
        self.checkin = checkin; self.leave = leave; self.changes = changes; self.live = live; self.delay = delay
    }
}

public struct NotifyOptions: Codable, Sendable, Hashable {
    public var checkin: [Double]
    public var leave: [Double]
    public static let standard = NotifyOptions(checkin: [12, 24, 48, 72], leave: [1.5, 2, 2.5, 3, 4])
}

public struct NotifySettings: Codable, Sendable, Hashable {
    public var prefs: NotifyPrefs
    public var options: NotifyOptions?
}

/// One flight alert from the server, already worded. `at` is epoch milliseconds.
public struct FlightAlert: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var itemId: Int
    public var tripId: Int
    public var kind: String
    public var at: Double
    public var title: String
    public var body: String
    public var date: Date { Date(timeIntervalSince1970: at / 1000) }
    public init(id: String, itemId: Int, tripId: Int, kind: String, at: Date, title: String, body: String) {
        self.id = id; self.itemId = itemId; self.tripId = tripId; self.kind = kind; self.at = at.timeIntervalSince1970 * 1000; self.title = title; self.body = body
    }
}

/// What the iPhone needs from the server: reminders to schedule on the phone, and the last 12 hours of alerts.
public struct AlertFeed: Codable, Sendable, Hashable {
    public var prefs: NotifyPrefs
    public var upcoming: [FlightAlert]
    public var recent: [FlightAlert]
    public init(prefs: NotifyPrefs = .init(), upcoming: [FlightAlert] = [], recent: [FlightAlert] = []) { self.prefs = prefs; self.upcoming = upcoming; self.recent = recent }
}

/// What the phone remembers between checks: alerts already shown and reminders it scheduled (id → when).
public struct AlertLedger: Codable, Sendable, Hashable {
    public var shown: [String: Date] = [:]
    public var scheduled: [String: Date] = [:]
    public init() {}
}

/// Turns the server's list into what to do on the phone. Plain logic, so it's tested on Linux.
public enum AlertPlanner {
    public struct Plan: Sendable, Equatable {
        /// Show these now (as notifications from the phone).
        public var show: [FlightAlert]
        /// Schedule these for their time, replacing what was scheduled before.
        public var schedule: [FlightAlert]
        public var ledger: AlertLedger
    }

    /// Alerts older than this aren't shown late (a phone that was off all day doesn't get "took off" at dinner).
    public static let freshFor: TimeInterval = 2 * 3600

    public static func plan(_ feed: AlertFeed, ledger old: AlertLedger, now: Date) -> Plan {
        var ledger = old
        // A reminder that was scheduled and whose time came has shown on the phone.
        for (id, at) in old.scheduled where at <= now { ledger.shown[id] = at }
        ledger.scheduled = [:]
        var show: [FlightAlert] = [], schedule: [FlightAlert] = []
        for a in feed.upcoming where ledger.shown[a.id] == nil {
            if a.date > now.addingTimeInterval(5) { schedule.append(a); ledger.scheduled[a.id] = a.date }
            else { show.append(a); ledger.shown[a.id] = now }
        }
        for a in feed.recent where ledger.shown[a.id] == nil && now.timeIntervalSince(a.date) < freshFor {
            show.append(a); ledger.shown[a.id] = now
        }
        // Forget what was shown more than 3 days ago; the server only lists the last 12 hours.
        ledger.shown = ledger.shown.filter { now.timeIntervalSince($0.value) < 3 * 86400 }
        return Plan(show: show, schedule: schedule, ledger: ledger)
    }
}
