import Foundation

// MARK: - Price Watch (server src/price-watch.mjs): up to 3 flight routes checked once a day, a monthly add-on of its own.
// Prices only ever come from the server. Without a price provider there, the app doesn't offer it at all.

/// One route with its dates, group and target, and the prices found so far.
public struct PriceWatch: Codable, Sendable, Hashable, Identifiable {
    /// One price that was really found.
    public struct Check: Codable, Sendable, Hashable {
        public var at: String
        public var total: Double
        public var airline: String?
        public var depart: String?
        public var `return`: String?
        public var bagsIncluded: Bool?
        /// Where to check the fare with the airline; https only.
        public var url: String?
        public init(at: String, total: Double, airline: String? = nil, depart: String? = nil, return back: String? = nil, bagsIncluded: Bool? = nil, url: String? = nil) {
            self.at = at; self.total = total; self.airline = airline; self.depart = depart; self.return = back; self.bagsIncluded = bagsIncluded; self.url = url
        }
        public var date: Date? { Fmt.instant(at) }
        public var link: URL? { url.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil } }
    }

    public var id: Int
    public var from: String
    public var to: String
    public var fromCity: String?
    public var toCity: String?
    public var depart: String
    public var `return`: String?
    /// Days around the dates that also count: 0 or 3.
    public var flex: Int
    public var adults: Int
    /// Children by age only, never by name.
    public var childAges: [Int]
    public var bags: Int
    public var target: Double
    public var currency: String
    public var alertTarget: Bool
    public var alertDrop: Bool
    public var dropPercent: Int
    public var push: Bool
    public var email: Bool
    /// active, stopped or draft.
    public var status: String
    /// draft, stopped, past, paused, pending, error, empty, stale or ok.
    public var state: String
    public var mutedUntil: String?
    public var last: Check?
    public var lastTryAt: String?
    public var lastFailed: Bool?
    public var createdAt: String?
    /// Oldest first; only when one watch is asked for.
    public var history: [Check]?

    public init(id: Int, from: String, to: String, fromCity: String? = nil, toCity: String? = nil, depart: String, return back: String? = nil, flex: Int = 0, adults: Int = 1,
                childAges: [Int] = [], bags: Int = 0, target: Double, currency: String, alertTarget: Bool = true, alertDrop: Bool = true, dropPercent: Int = 10, push: Bool = true,
                email: Bool = false, status: String = "active", state: String = "pending", mutedUntil: String? = nil, last: Check? = nil, history: [Check]? = nil) {
        self.id = id; self.from = from; self.to = to; self.fromCity = fromCity; self.toCity = toCity; self.depart = depart; self.return = back; self.flex = flex
        self.adults = adults; self.childAges = childAges; self.bags = bags; self.target = target; self.currency = currency; self.alertTarget = alertTarget
        self.alertDrop = alertDrop; self.dropPercent = dropPercent; self.push = push; self.email = email; self.status = status; self.state = state
        self.mutedUntil = mutedUntil; self.last = last; self.history = history
    }

    public static let dropPercents = [5, 10, 15, 20]
    public var route: String { "\(from) → \(to)" }
    public var people: Int { adults + childAges.count }
    public var isActive: Bool { status == "active" }
    /// The last price minus the target: under zero is good news.
    public var gap: Double? { last.map { (($0.total - target) * 100).rounded() / 100 } }
    /// At or under the target, with a price that's still fresh.
    public var hit: Bool { state == "ok" && (gap ?? 1) <= 0 }
    public var hasAlerts: Bool { (alertTarget || alertDrop) && (push || email) }
    /// With flexible dates, the price can be for other days than the ones asked for.
    public var otherDates: Bool { flex > 0 && last?.depart != nil && (last?.depart != depart || last?.return != self.return) }
    public var bagsCostExtra: Bool { bags > 0 && last?.bagsIncluded == false }
}

/// GET /api/price-watches: every route, and what the add-on allows.
public struct PriceWatches: Codable, Sendable, Hashable {
    public var available: Bool
    public var subscribed: Bool
    public var limit: Int
    public var active: Int
    public var currencies: [String]
    /// Whether any phone or browser of this person gets notifications.
    public var canPush: Bool
    public var watches: [PriceWatch]
    public init(available: Bool, subscribed: Bool, limit: Int = 3, active: Int = 0, currencies: [String] = ["USD"], canPush: Bool = false, watches: [PriceWatch] = []) {
        self.available = available; self.subscribed = subscribed; self.limit = limit; self.active = active; self.currencies = currencies; self.canPush = canPush; self.watches = watches
    }
    public var full: Bool { active >= limit }
}

/// The price history as drawn: the points of the last 7 days or all of them, and the scale. A day without a price has
/// no point; nothing is filled in.
public struct PriceHistory: Sendable, Equatable {
    public struct Point: Sendable, Equatable, Identifiable { public var date: Date; public var check: PriceWatch.Check; public var id: Date { date } }
    public var points: [Point]
    /// There's a choice between 7 days and everything.
    public var hasSpans: Bool
    public var low: Double, high: Double
    /// The target is drawn only while it's near the prices; far away it would flatten the line.
    public var showsTarget: Bool

    public init?(_ w: PriceWatch, all: Bool, now: Date = Date()) {
        let every = (w.history ?? []).compactMap { c in c.date.map { Point(date: $0, check: c) } }
        let start = now.addingTimeInterval(-7 * 86400)
        let week = every.filter { $0.date >= start }
        hasSpans = week.count >= 2 && week.count < every.count
        points = hasSpans && !all ? week : every
        let totals = points.map(\.check.total)
        guard let lo = totals.min(), let hi = totals.max() else { return nil }
        low = lo; high = hi
        let span = hi - lo
        showsTarget = w.target >= lo - (span > 0 ? span : lo * 0.1) * 1.5 && w.target <= hi + (span > 0 ? span : hi * 0.1) * 1.5
    }
    public var scale: ClosedRange<Double> { scale(target: nil) }
    /// A little air above and below, never under zero.
    public func scale(target: Double?) -> ClosedRange<Double> {
        let lo = min(low, showsTarget ? target ?? low : low), hi = max(high, showsTarget ? target ?? high : high)
        let air = max((hi - lo) * 0.12, hi * 0.01, 1)
        return max(0, lo - air)...(hi + air)
    }
    /// The price closest to a moment, for the finger on the chart.
    public func nearest(_ d: Date) -> Point? { points.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) } }
}

/// What the form holds, and what's missing before it can be sent.
public struct WatchDraft: Sendable, Equatable {
    public var from = "", to = ""
    public var depart: String
    public var back: String
    public var oneWay = false
    public var flexible = false
    public var adults = 1
    /// nil: the age isn't chosen yet.
    public var ages: [Int?] = []
    public var bags = 0
    public var target = ""
    public var currency: String

    /// The server's names for the fields that can be wrong.
    public enum Field: String, Sendable { case from, to, depart, back = "return", ages = "child_ages", adults, target }
    public static let people = 9

    public init(currency: String, today: Date = Date()) {
        self.currency = currency
        depart = Fmt.ymd(today.addingTimeInterval(30 * 86400))
        back = Fmt.ymd(today.addingTimeInterval(37 * 86400))
    }

    public init(_ w: PriceWatch) {
        from = w.from; to = w.to; depart = w.depart; back = w.return ?? w.depart; oneWay = w.return == nil; flexible = w.flex > 0
        adults = w.adults; ages = w.childAges; bags = w.bags; target = Amount.input(w.target); currency = w.currency
    }

    /// What a trip already knows: its first flight's airports, the dates still to come, how many adults and the children's ages.
    public mutating func fill(from full: TripFull, currencies: [String], today: String = Fmt.today()) {
        func code(_ v: String?) -> String {
            let c = (v ?? "").trimmingCharacters(in: .whitespaces).uppercased()
            return c.count == 3 && c.allSatisfy { $0.isASCII && $0.isLetter } ? c : ""
        }
        let flight = full.items.filter { $0.kind == .flight && $0.status != .cancelled }.min { ($0.startDate ?? "9") < ($1.startDate ?? "9") }
        from = code(flight?.details?["from"]?.string); to = code(flight?.details?["to"]?.string)
        if let s = full.trip.startDate, s >= today {
            depart = s
            if let e = full.trip.endDate, e > s { back = e } else { back = s }
        }
        let children = full.travellers.compactMap(\.age).filter { $0 < 18 }.prefix(Self.people - 1)
        ages = Array(children)
        adults = min(Self.people - children.count, max(1, full.travellers.count - full.travellers.filter { ($0.age ?? 18) < 18 }.count))
        if let c = full.trip.currency, currencies.contains(c) { currency = c }
    }

    public var total: Int { adults + ages.count }

    /// The first thing that's missing; the server checks the rest (whether the airport exists, how far ahead).
    public var missing: Field? {
        if from.count != 3 { return .from }
        if to.count != 3 || to == from { return .to }
        if !oneWay, back < depart { return .back }
        if ages.contains(nil) { return .ages }
        if (Amount.parse(target) ?? 0) <= 0 { return .target }
        return nil
    }

    public var body: Body {
        ["from": .string(from), "to": .string(to), "depart": .string(depart), "return": oneWay ? .null : .string(back), "flex": .number(flexible ? 3 : 0),
         "adults": .number(Double(adults)), "child_ages": .array(ages.compactMap { $0.map { .number(Double($0)) } }), "bags": .number(Double(bags)),
         "target": .num(Amount.parse(target)), "currency": .string(currency)]
    }

    /// Another route, date, group or currency means other flights: the server starts the price history again.
    public func changesFlights(of w: PriceWatch) -> Bool {
        from != w.from || to != w.to || depart != w.depart || (oneWay ? nil : back) != w.return || (flexible ? 3 : 0) != w.flex
            || adults != w.adults || ages != w.childAges.map(Optional.some) || bags != w.bags || currency != w.currency
    }
}

public extension TravelService {
    /// Test fakes have no Price Watch.
    func priceWatches() async throws -> PriceWatches { PriceWatches(available: false, subscribed: false) }
    func priceWatch(_ id: Int) async throws -> PriceWatch { throw APIError(status: 404, message: "Not found") }
    func addPriceWatch(_ body: Body) async throws -> PriceWatch { throw APIError(status: 403, message: "Not available", reason: "feature_off") }
    func savePriceWatch(_ id: Int, _ body: Body) async throws -> PriceWatch { throw APIError(status: 404, message: "Not found") }
    func stopPriceWatch(_ id: Int) async throws -> PriceWatch { throw APIError(status: 404, message: "Not found") }
    func startPriceWatch(_ id: Int) async throws -> PriceWatch { throw APIError(status: 404, message: "Not found") }
    func mutePriceWatch(_ id: Int, on: Bool) async throws -> PriceWatch { throw APIError(status: 404, message: "Not found") }
    func deletePriceWatch(_ id: Int) async throws { throw APIError(status: 404, message: "Not found") }
}

extension LiveService {
    struct OneWatch: Decodable { var watch: PriceWatch }

    // Never saved on the phone: an old price shown without internet would look like today's.
    public func priceWatches() async throws -> PriceWatches { try await write("GET", "/api/price-watches", nil, as: PriceWatches.self) }
    public func priceWatch(_ id: Int) async throws -> PriceWatch { try await write("GET", "/api/price-watches/\(id)", nil, as: OneWatch.self).watch }
    public func addPriceWatch(_ body: Body) async throws -> PriceWatch { try await write("POST", "/api/price-watches", body, as: OneWatch.self).watch }
    public func savePriceWatch(_ id: Int, _ body: Body) async throws -> PriceWatch { try await write("PATCH", "/api/price-watches/\(id)", body, as: OneWatch.self).watch }
    public func stopPriceWatch(_ id: Int) async throws -> PriceWatch { try await write("POST", "/api/price-watches/\(id)/stop", as: OneWatch.self).watch }
    public func startPriceWatch(_ id: Int) async throws -> PriceWatch { try await write("POST", "/api/price-watches/\(id)/start", as: OneWatch.self).watch }
    public func mutePriceWatch(_ id: Int, on: Bool) async throws -> PriceWatch { try await write("POST", "/api/price-watches/\(id)/mute", ["on": .bool(on)], as: OneWatch.self).watch }
    public func deletePriceWatch(_ id: Int) async throws { try await write("DELETE", "/api/price-watches/\(id)", nil) }
}
