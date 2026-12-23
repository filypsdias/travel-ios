import Foundation

// MARK: - Suggestions (server src/proactive.mjs): weather, closed venues, full days, missing bookings, morning brief

/// A card the server made for a trip: rain or heat on a day with outdoor plans (with an indoor swap to apply),
/// nights or flights not booked yet, or the morning brief of a trip day. Title and body come in the app's language.
/// Nothing changes on the trip until someone looks at the swap and applies it.
public struct ProactiveCard: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    /// weather, closures, rest, gaps or morning.
    public var kind: String
    /// The trip day it is about.
    public var day: String?
    public var title: String
    public var body: String
    public var createdAt: String?
    /// new, applied or dismissed.
    public var status: String
    public var weather: Weather?
    public var morning: Morning?
    public var gaps: Gaps?
    public var action: Action?
    /// It can't wait: it is about today or tomorrow, or the trip starts within a week.
    public var urgent: Bool?
    /// When the forecast was read.
    public var checkedAt: String?
    /// The day's plans as this card saw them. Sent back with Apply: when the day changed since, nothing moves.
    public var stamp: String?
    /// Applied, and the original plan can still be restored.
    public var canUndo: Bool?

    public struct Weather: Codable, Sendable, Hashable {
        /// rain, heat, clear, cloudy, snow…
        public var condition: String?
        public var highC: Double?
        public var lowC: Double?
        public var precipPct: Double?
        /// Apple Weather asks for its mark and a link to its data sources wherever its forecast shows.
        public var attribution: Attribution?
        public init(condition: String? = nil, highC: Double? = nil, lowC: Double? = nil, precipPct: Double? = nil, attribution: Attribution? = .apple) {
            self.condition = condition; self.highC = highC; self.lowC = lowC; self.precipPct = precipPct; self.attribution = attribution
        }
    }

    public struct Attribution: Codable, Sendable, Hashable {
        public var name: String?
        public var url: String?
        public init(name: String?, url: String?) { self.name = name; self.url = url }
        public static let apple = Attribution(name: "Apple Weather", url: "https://developer.apple.com/weatherkit/data-source-attribution/")
    }

    public struct Morning: Codable, Sendable, Hashable {
        public struct Entry: Codable, Sendable, Hashable { public var title: String; public var time: String?
            public init(title: String, time: String? = nil) { self.title = title; self.time = time } }
        public var sunset: String?
        public var leaveAt: String?
        public var items: [Entry]
        public init(sunset: String? = nil, leaveAt: String? = nil, items: [Entry] = []) { self.sunset = sunset; self.leaveAt = leaveAt; self.items = items }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            sunset = (try? c.decodeIfPresent(String.self, forKey: .sunset)) ?? nil
            leaveAt = (try? c.decodeIfPresent(String.self, forKey: .leaveAt)) ?? nil
            items = (try? c.decodeIfPresent([Entry].self, forKey: .items)) ?? []
        }
    }

    public struct Gaps: Codable, Sendable, Hashable {
        /// The first and last date of the nights without a stay.
        public var nights: [String]?
        /// hotel, return_flight or outbound_flight.
        public var missing: String?
        public var daysToGo: Int?
        public init(nights: [String]? = nil, missing: String? = nil, daysToGo: Int? = nil) { self.nights = nights; self.missing = missing; self.daysToGo = daysToGo }
        /// The server counts the nights (1, 4); only dates are shown here, so anything else is left out, not the whole part.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            nights = ((try? c.decodeIfPresent([String].self, forKey: .nights)) ?? nil)?.filter { Fmt.date($0) != nil }
            missing = (try? c.decodeIfPresent(String.self, forKey: .missing)) ?? nil
            daysToGo = (try? c.decodeIfPresent(Int.self, forKey: .daysToGo)) ?? nil
        }
    }

    /// The weather swap: outdoor plans out (shown struck through), indoor ideas in.
    public struct Action: Codable, Sendable, Hashable {
        public struct Idea: Codable, Sendable, Hashable { public var title: String; public var notes: String?
            public init(title: String, notes: String? = nil) { self.title = title; self.notes = notes } }
        public var type: String
        public var label: String
        public var remove: [Int]
        public var add: [Idea]
        public init(type: String = "swap", label: String, remove: [Int], add: [Idea]) { self.type = type; self.label = label; self.remove = remove; self.add = add }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? "swap"
            label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? ""
            remove = (try? c.decodeIfPresent([Int].self, forKey: .remove)) ?? []
            add = (try? c.decodeIfPresent([Idea].self, forKey: .add)) ?? []
        }
    }

    public init(id: String, kind: String, day: String? = nil, title: String, body: String, createdAt: String? = nil, status: String = "new",
                weather: Weather? = nil, morning: Morning? = nil, gaps: Gaps? = nil, action: Action? = nil,
                urgent: Bool? = nil, checkedAt: String? = nil, stamp: String? = nil, canUndo: Bool? = nil) {
        self.id = id; self.kind = kind; self.day = day; self.title = title; self.body = body; self.createdAt = createdAt; self.status = status
        self.weather = weather; self.morning = morning; self.gaps = gaps; self.action = action
        self.urgent = urgent; self.checkedAt = checkedAt; self.stamp = stamp; self.canUndo = canUndo
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? ""
        day = (try? c.decodeIfPresent(String.self, forKey: .day)) ?? nil
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        body = (try? c.decodeIfPresent(String.self, forKey: .body)) ?? ""
        createdAt = (try? c.decodeIfPresent(String.self, forKey: .createdAt)) ?? nil
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? "new"
        // A part this app can't read is left out rather than losing the whole card.
        weather = (try? c.decodeIfPresent(Weather.self, forKey: .weather)) ?? nil
        morning = (try? c.decodeIfPresent(Morning.self, forKey: .morning)) ?? nil
        gaps = (try? c.decodeIfPresent(Gaps.self, forKey: .gaps)) ?? nil
        action = (try? c.decodeIfPresent(Action.self, forKey: .action)) ?? nil
        urgent = (try? c.decodeIfPresent(Bool.self, forKey: .urgent)) ?? nil
        checkedAt = (try? c.decodeIfPresent(String.self, forKey: .checkedAt)) ?? nil
        stamp = (try? c.decodeIfPresent(String.self, forKey: .stamp)) ?? nil
        canUndo = (try? c.decodeIfPresent(Bool.self, forKey: .canUndo)) ?? nil
    }

    /// The swap can still be applied.
    public var canApply: Bool { kind == "weather" && status == "new" && action?.type == "swap" }
}

/// A trip's suggestions as this person sees them.
public struct TripCards: Codable, Sendable, Hashable {
    public var cards: [ProactiveCard]
    /// Whether they want suggestions about this trip. Nil from a server that can't turn them off per trip.
    public var on: Bool?
    public init(cards: [ProactiveCard], on: Bool? = nil) { self.cards = cards; self.on = on }

    /// Whether to say that there's nothing to suggest: from 10 days before the trip. When they're off it says so until the
    /// trip is over, so there is always a way to turn them on again.
    public static func speaks(on: Bool?, start: String?, end: String?, today: String = Fmt.today()) -> Bool {
        guard let on, let start, let now = Fmt.date(today), let s = Fmt.daysUntil(start, now: now), let e = Fmt.daysUntil(end ?? start, now: now) else { return false }
        return e >= 0 && (!on || s < 10)
    }
}

/// The plans of a day, for the page that shows what a swap does.
public enum SuggestionDay {
    public static func plans(_ items: [Item], on day: String?) -> [Item] {
        guard let day else { return [] }
        return items.filter { $0.startDate == day && $0.status != .cancelled && $0.kind != .note }.sorted { ($0.startTime ?? "99", $0.id) < ($1.startTime ?? "99", $1.id) }
    }
    /// The day's plans that are new or not as they were.
    public static func news(_ now: [Item], since before: [Item], on day: String?) -> [Item] {
        plans(now, on: day).filter { i in
            guard let was = before.first(where: { $0.id == i.id }) else { return true }
            return was.startDate != i.startDate || was.title != i.title || was.status != i.status || was.startTime != i.startTime || was.endTime != i.endTime
        }
    }
}

/// Account → AI features: which suggestions the person wants, on all their trips, and the hours without notifications.
public struct ProactivePrefs: Codable, Sendable, Hashable {
    public var weather: Bool
    public var gaps: Bool
    public var morning: Bool
    public var closures: Bool
    public var rest: Bool
    /// Hours of the day, 0 to 23. The same hour twice: no quiet hours.
    public var quietFrom: Int
    public var quietTo: Int
    public init(weather: Bool = true, gaps: Bool = true, morning: Bool = true, closures: Bool = true, rest: Bool = true, quietFrom: Int = 21, quietTo: Int = 8) {
        self.weather = weather; self.gaps = gaps; self.morning = morning; self.closures = closures; self.rest = rest
        self.quietFrom = quietFrom; self.quietTo = quietTo
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func on(_ k: CodingKeys) -> Bool { (try? c.decodeIfPresent(Bool.self, forKey: k)) ?? true }
        func hour(_ k: CodingKeys, _ or: Int) -> Int { ((try? c.decodeIfPresent(Int.self, forKey: k)) ?? nil).flatMap { (0..<24).contains($0) ? $0 : nil } ?? or }
        weather = on(.weather); gaps = on(.gaps); morning = on(.morning); closures = on(.closures); rest = on(.rest)
        quietFrom = hour(.quietFrom, 21); quietTo = hour(.quietTo, 8)
    }
}
