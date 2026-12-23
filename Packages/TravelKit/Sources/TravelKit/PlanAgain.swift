import Foundation

/// What a trip that ended offers to the next one (travel #117): only choices, never names, plans, money spent or files.
public struct AgainChoices: Codable, Sendable, Hashable {
    public struct Old: Codable, Sendable, Hashable {
        public var title: String
        public var destinations: String?
        public var startDate: String?
        public var endDate: String?
        public init(title: String, destinations: String?, startDate: String?, endDate: String?) { self.title = title; self.destinations = destinations; self.startDate = startDate; self.endDate = endDate }
    }
    public var ended: Bool
    public var trip: Old
    /// False when nothing was written down about what they like: they pick now, or go on without.
    public var briefed: Bool
    public var adults: Int
    /// Ages last time, only shown as a hint; nil when nobody said.
    public var childAges: [Int?]
    public var interests: [String]
    public var pace: String?
    public var budget: Double?
    public var currency: String
    public var ideas: [String]
    public init(ended: Bool, trip: Old, briefed: Bool, adults: Int, childAges: [Int?], interests: [String], pace: String?, budget: Double?, currency: String, ideas: [String]) {
        self.ended = ended; self.trip = trip; self.briefed = briefed; self.adults = adults; self.childAges = childAges
        self.interests = interests; self.pace = pace; self.budget = budget; self.currency = currency; self.ideas = ideas
    }
    public var place: String { trip.destinations.flatMap { $0.isEmpty ? nil : $0 } ?? trip.title }
}

/// The new trip while it's being filled in.
public struct AgainDraft: Sendable, Hashable {
    public enum Wrong: Sendable, Hashable { case destination, dates, returnFirst, ages, budget }
    public static let maxAdults = 20, maxChildren = 8, maxDays = 366, maxInterests = 10

    // What carries over. The place and the budget only when asked.
    public var group = true, keepPace = true, same = false, money = false
    public var liked: [String]
    // The new trip.
    public var destination = ""
    public var start: String
    public var end: String
    public var adults = 1
    public var ages: [Int?] = []
    public var budget = ""

    public let old: AgainChoices
    private struct Applied: Hashable, Sendable { var group = false, same = false, money = false }
    private var applied = Applied()

    /// Starts a month from now and lasts as long as the old trip did.
    public init(_ old: AgainChoices, today: String = Fmt.today()) {
        self.old = old; liked = old.interests
        start = Self.day(today, plus: 30)
        end = Self.day(today, plus: 30 + Self.length(old))
    }

    /// Nights of the old trip; a week when it had no dates, a day at least.
    static func length(_ c: AgainChoices) -> Int { max(1, c.trip.startDate == nil || c.trip.endDate == nil ? 7 : Fmt.days(from: c.trip.startDate, to: c.trip.endDate).count - 1) }
    static func day(_ ymd: String, plus n: Int) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = Fmt.tz
        return Fmt.date(ymd).flatMap { cal.date(byAdding: .day, value: n, to: $0) }.map(Fmt.ymd) ?? ymd
    }

    /// Ideas that weren't on the old trip.
    public var others: [String] { old.ideas.filter { !old.interests.contains($0) } }
    public mutating func toggle(_ x: String) {
        if let i = liked.firstIndex(of: x) { liked.remove(at: i) } else if liked.count < Self.maxInterests { liked.append(x) }
    }

    /// A tick fills its own field once; coming back without changing it keeps what was typed since.
    public mutating func carry(locale: Locale = Fmt.locale) {
        if group != applied.group { adults = group ? max(1, old.adults) : 1; ages = group ? old.childAges.map { _ in nil } : [] }
        if same != applied.same { destination = same ? old.place : "" }
        if money != applied.money { budget = money ? Amount.input(old.budget, locale: locale) : "" }
        applied = Applied(group: group, same: same, money: money)
    }

    public mutating func setChildren(_ n: Int) { ages = n > ages.count ? ages + Array(repeating: nil, count: n - ages.count) : Array(ages.prefix(max(0, n))) }
    /// The child's age on the old trip, while the group is the old one.
    public func ageBefore(_ i: Int) -> Int? { group && old.childAges.indices.contains(i) ? old.childAges[i] : nil }

    public var returnFirst: Bool { end < start }
    /// A return that works: as long as last time.
    public var laterReturn: String { Self.day(start, plus: Self.length(old)) }

    public func wrong(locale: Locale = Fmt.locale) -> Wrong? {
        if returnFirst { return .returnFirst }
        if destination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .destination }
        if end >= Self.day(start, plus: Self.maxDays) { return .dates }
        if ages.contains(nil) { return .ages }
        if !budget.trimmingCharacters(in: .whitespaces).isEmpty, (Amount.parse(budget, locale: locale) ?? -1) < 0 { return .budget }
        return nil
    }

    public func body(locale: Locale = Fmt.locale) -> Body {
        let total = Amount.parse(budget, locale: locale) ?? 0
        return ["destination": .string(destination.trimmingCharacters(in: .whitespacesAndNewlines)), "start_date": .string(start), "end_date": .string(end),
                "adults": .number(Double(adults)), "child_ages": .array(ages.compactMap { $0 }.map { .number(Double($0)) }), "interests": .array(liked.map { .string($0) }),
                "pace": keepPace ? old.pace.map { .string($0) } ?? .null : .null, "budget": total > 0 ? .number(total) : .null]
    }
}

public extension TravelService {
    func again(trip: Int) async throws -> AgainChoices { throw APIError(status: 404, message: "Not found") }
    func planAgain(trip: Int, _ draft: AgainDraft) async throws -> Trip { throw APIError(status: 404, message: "Not found") }
}

extension LiveService {
    public func again(trip: Int) async throws -> AgainChoices { try await fresh("/api/trips/\(trip)/again", AgainChoices.self) }
    public func planAgain(trip: Int, _ draft: AgainDraft) async throws -> Trip { try await write("POST", "/api/trips/\(trip)/again", draft.body(), as: Created.self).trip }
}

extension DemoService {
    static let ideas = ["Sights", "Food", "Shopping", "Theme parks", "Nature", "Beaches", "Museums", "Shows", "Nightlife", "Kids' fun"]

    public func again(trip: Int) async throws -> AgainChoices {
        let t = DemoData.pastTrip
        guard trip == t.id else { throw APIError(status: 409, message: "You can plan again once this trip has ended.") }
        return DemoStrings.apply(AgainChoices(ended: true, trip: .init(title: t.title, destinations: t.destinations, startDate: t.startDate, endDate: t.endDate), briefed: true,
                                              adults: 2, childAges: [5, 0], interests: ["Food", "Museums"], pace: "relaxed", budget: 18000, currency: "BRL", ideas: Self.ideas))
    }
    public func planAgain(trip: Int, _ d: AgainDraft) async throws -> Trip {
        let id = newId(), place = d.destination.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = Trip(id: id, title: place, destinations: place, startDate: d.start, endDate: d.end, travelers: d.adults + d.ages.count, notes: "", role: .owner)
        planned[id] = TripFull(trip: t, members: Array(full.members.prefix(1)), items: [], photos: [], travellers: [], tasks: [], shopping: [], passes: [], fx: full.fx)
        return t
    }
}
