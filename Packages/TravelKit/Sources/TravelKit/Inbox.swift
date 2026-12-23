import Foundation

// MARK: - Notifications inbox (server src/inbox.mjs): every push, kept for 7 days

/// One notification the person was sent, in the app's language. Tapping its push opens it; "Open in trip"
/// goes to the section it is about. `tripId` is nil once they are no longer on the trip.
public struct InboxItem: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    /// changes, joined, invited, countdown, travelday, proactive, flight-…, price-watch, test.
    public var type: String
    public var title: String
    public var body: String
    public var tripId: Int?
    public var tripTitle: String?
    /// overview, days, bookings, budget, checklist, shopping, concierge, photos, documents, people, notes, ask.
    public var section: String?
    /// The day (yyyy-mm-dd) for days.
    public var arg: String?
    public var data: [String: JSON]?
    public var createdAt: String
    public var expiresAt: String
    public var read: Bool
    /// Who did it (a change, a join), shown with their picture; nil for alerts and reminders nobody made.
    public var actor: Person?

    public init(id: Int, type: String, title: String, body: String, tripId: Int? = nil, tripTitle: String? = nil, section: String? = nil,
                arg: String? = nil, data: [String: JSON]? = nil, createdAt: String, expiresAt: String, read: Bool = false, actor: Person? = nil) {
        self.id = id; self.type = type; self.title = title; self.body = body; self.tripId = tripId; self.tripTitle = tripTitle
        self.section = section; self.arg = arg; self.data = data; self.createdAt = createdAt; self.expiresAt = expiresAt; self.read = read
        self.actor = actor
    }

    /// For proactive pushes: weather, gaps or morning.
    public var kind: String? { if case .string(let s)? = data?["kind"] { return s }; return nil }
    /// For price alerts: the route it is about.
    public var watchId: Int? { (data?["watch_id"] ?? data?["watchId"])?.number.map { Int($0) } }
    public var created: Date? { Fmt.instant(createdAt) }
    public var expires: Date? { Fmt.instant(expiresAt) }
}

/// The last 7 days, newest first.
public struct InboxList: Codable, Sendable, Hashable {
    public var items: [InboxItem]
    public var unread: Int
    public var keepDays: Int
    public init(items: [InboxItem] = [], unread: Int = 0, keepDays: Int = 7) { self.items = items; self.unread = unread; self.keepDays = keepDays }
}

public extension Fmt {
    /// A server timestamp (ISO 8601, with or without milliseconds).
    static func instant(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}
