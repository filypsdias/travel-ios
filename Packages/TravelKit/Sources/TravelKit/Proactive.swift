import Foundation

// MARK: - Proactive cards (server src/proactive.mjs): weather, missing bookings, morning brief

/// A card the server made for a trip: rain or heat on a day with outdoor plans (with an indoor swap to apply),
/// nights or flights not booked yet, or the morning brief of a trip day. Title and body come in the app's language.
/// Nothing changes on the trip until someone taps Apply.
public struct ProactiveCard: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    /// weather, gaps or morning.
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
                weather: Weather? = nil, morning: Morning? = nil, gaps: Gaps? = nil, action: Action? = nil) {
        self.id = id; self.kind = kind; self.day = day; self.title = title; self.body = body; self.createdAt = createdAt; self.status = status
        self.weather = weather; self.morning = morning; self.gaps = gaps; self.action = action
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
    }

    /// The swap can still be applied.
    public var canApply: Bool { kind == "weather" && status == "new" && action?.type == "swap" }
}

/// Account → AI features: which cards the person wants (each also pushes, at most once a day per trip).
public struct ProactivePrefs: Codable, Sendable, Hashable {
    public var weather: Bool
    public var gaps: Bool
    public var morning: Bool
    public init(weather: Bool = true, gaps: Bool = true, morning: Bool = true) { self.weather = weather; self.gaps = gaps; self.morning = morning }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weather = (try? c.decodeIfPresent(Bool.self, forKey: .weather)) ?? true
        gaps = (try? c.decodeIfPresent(Bool.self, forKey: .gaps)) ?? true
        morning = (try? c.decodeIfPresent(Bool.self, forKey: .morning)) ?? true
    }
}
