import Foundation

/// The trip days the forecast reaches and what to pack for them (travel #99, server src/proactive.mjs and weather-packing.mjs).
public struct TripForecast: Codable, Sendable, Hashable {
    public struct Day: Codable, Sendable, Hashable, Identifiable {
        public var date: String
        /// The trip's city that day; nil when it isn't near any of them.
        public var place: String?
        /// rain, snow, cloudy, wind, heat or clear.
        public var condition: String
        public var highC: Double
        public var lowC: Double
        public var precipPct: Double?
        public var id: String { date }
        public init(date: String, place: String?, condition: String, highC: Double, lowC: Double, precipPct: Double?) {
            self.date = date; self.place = place; self.condition = condition; self.highC = highC; self.lowC = lowC; self.precipPct = precipPct
        }
    }
    public struct Item: Codable, Sendable, Hashable, Identifiable {
        public var key: String
        /// rain, snow, cold, cool or heat.
        public var why: String
        public var dates: [String]
        public var title: String
        public var onList: Bool
        public var dueDate: String?
        public var id: String { key }
        public init(key: String, why: String, dates: [String], title: String, onList: Bool, dueDate: String?) {
            self.key = key; self.why = why; self.dates = dates; self.title = title; self.onList = onList; self.dueDate = dueDate
        }
        public var body: JSON {
            var b: Body = ["list": "packing", "title": .string(title)]
            if let dueDate { b["due_date"] = .string(dueDate) }
            return .object(b)
        }
    }
    /// The things one kind of weather calls for, together.
    public struct Group: Hashable, Sendable, Identifiable { public var why: String; public var dates: [String]; public var items: [Item]; public var id: String { why } }

    /// ok, no_dates, no_place, too_early, over or unavailable.
    public var state: String
    /// For too_early: the day the forecast opens.
    public var opens: String?
    public var days: [Day]
    /// Trip days without a forecast yet: said, never guessed.
    public var missing: [String]
    public var updatedAt: String?
    public var attribution: ProactiveCard.Attribution?
    public var items: [Item]
    public init(state: String, opens: String? = nil, days: [Day] = [], missing: [String] = [], updatedAt: String? = nil, attribution: ProactiveCard.Attribution? = .apple, items: [Item] = []) {
        self.state = state; self.opens = opens; self.days = days; self.missing = missing; self.updatedAt = updatedAt; self.attribution = attribution; self.items = items
    }
    public var groups: [Group] {
        var out: [Group] = []
        for x in items { if let i = out.firstIndex(where: { $0.why == x.why }) { out[i].items.append(x) } else { out.append(Group(why: x.why, dates: x.dates, items: [x])) } }
        return out
    }
}

extension LiveService {
    /// Read now or not at all: yesterday's saved copy would pass for today's forecast.
    public func forecast(trip: Int) async throws -> TripForecast { try await fresh("/api/trips/\(trip)/forecast", TripForecast.self) }
}

extension DemoService {
    /// Made-up weather for the trip's first days.
    public func forecast(trip: Int) async throws -> TripForecast {
        let full = try await self.trip(trip)
        guard let start = full.trip.startDate, let first = Fmt.date(start) else { return TripForecast(state: "no_dates") }
        let made: [(String, Double, Double, Double)] = [("clear", 27, 21, 10), ("rain", 24, 20, 80), ("cloudy", 25, 19, 20), ("heat", 32, 24, 5)]
        let end = full.trip.endDate ?? start, city = full.trip.destinations?.split(separator: ",").first.map(String.init)
        let dates = (0..<6).compactMap { n in Fmt.calendar.date(byAdding: .day, value: n, to: first).map(Fmt.ymd) }.filter { $0 <= end }
        let days = zip(dates, made).map { TripForecast.Day(date: $0, place: city, condition: $1.0, highC: $1.1, lowC: $1.2, precipPct: $1.3) }
        let have = full.tasks.filter { $0.list == .packing && !$0.isSuggestion }.map { $0.title.lowercased() }
        let due = Fmt.calendar.date(byAdding: .day, value: -1, to: first).map(Fmt.ymd)
        func items(_ why: String, _ rows: [(String, String)]) -> [TripForecast.Item] {
            let on = days.filter { $0.condition == why }.map(\.date)
            return on.isEmpty ? [] : rows.map { TripForecast.Item(key: $0.0, why: why, dates: on, title: $0.1, onList: have.contains($0.1.lowercased()), dueDate: due) }
        }
        return TripForecast(state: "ok", days: days, missing: Array(dates.dropFirst(made.count)), updatedAt: ISO8601DateFormatter().string(from: Date()),
                            items: items("rain", [("rain", "Rain jacket"), ("umbrella", "Umbrella"), ("spare", "Spare shoes")]) + items("heat", [("hat", "Sun hat"), ("sunscreen", "Sunscreen"), ("bottle", "Water bottle")]))
    }
}
