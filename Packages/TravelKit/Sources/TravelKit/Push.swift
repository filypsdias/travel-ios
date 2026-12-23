import Foundation

// MARK: - Trip notifications pushed by the server (Account → Notifications → Trips)

/// The four kinds the server pushes, each with its own switch; all on until turned off.
public struct PushPrefs: Codable, Sendable, Hashable {
    /// 30, 7 and 1 days before the trip, about 9:00.
    public var countdown: Bool
    /// Someone joined your trip, or invited you to theirs.
    public var joins: Bool
    /// Others changed the trip (at most one every 30 minutes per trip).
    public var changes: Bool
    /// The morning of a travel day, with the first flight.
    public var travelDay: Bool
    public init(countdown: Bool = true, joins: Bool = true, changes: Bool = true, travelDay: Bool = true) {
        self.countdown = countdown; self.joins = joins; self.changes = changes; self.travelDay = travelDay
    }
}

public struct PushSettings: Codable, Sendable, Hashable {
    public var prefs: PushPrefs
    /// False when the server isn't set up to push (a self-hosted one without an Apple key).
    public var enabled: Bool?
    public init(prefs: PushPrefs, enabled: Bool? = true) { self.prefs = prefs; self.enabled = enabled }
}

/// Where tapping a notification goes.
public enum PushRoute: Hashable, Sendable {
    case trip(Int)
    /// "X invited you": not on the trip yet, so the invites waiting on the trips list.
    case invites
    /// "Your trip draft is ready": the planner, which picks its saved conversation back up.
    case planner
    /// A push the server kept in the notifications inbox: its details, with Open in trip.
    case inbox(Int)
    /// Not from a notification: a trip just made from inside another one, on one of its sections ("days", "concierge") or Today.
    case made(Int, section: String?)

    /// From a notification's payload: the server's pushes carry `type` and `trip_id`; the phone's own flight alerts `tripId`.
    /// Trip cards (type weather, gaps or morning, with `card_id`) open the trip too; its Today shows the card.
    public init?(userInfo: [AnyHashable: Any]) {
        if userInfo["type"] as? String == "invited" { self = .invites; return }
        if userInfo["type"] as? String == "planner" { self = .planner; return }
        if let n = Self.int(userInfo["inbox_id"]) { self = .inbox(n); return }
        guard let n = Self.int(userInfo["trip_id"] ?? userInfo["tripId"]) else { return nil }
        self = .trip(n)
    }

    private static func int(_ raw: Any?) -> Int? {
        if let n = raw as? Int { return n }
        if let n = raw as? NSNumber { return n.intValue }
        if let s = raw as? String { return Int(s) }
        return nil
    }
}

public enum PushToken {
    /// The device token as the lowercase hex the server (and Apple) expect.
    public static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
}
