import Foundation

/// What kind of thing a packing item is, so a long list can be filtered. The server works it out from the title unless
/// someone chose one.
public enum PackCategory: String, Codable, Sendable, CaseIterable, Identifiable {
    case clothing, accessory, toiletries, medicine, electronics, documents, child, other
    public var id: String { rawValue }

    /// The kinds on a list in this order, with how many of each. A kind this version doesn't know counts as other.
    public static func counts(_ tasks: [TripTask]) -> [(kind: PackCategory, count: Int)] {
        let all = tasks.compactMap(\.packCategory)
        return allCases.compactMap { k in
            let n = all.filter { $0 == k }.count
            return n > 0 ? (k, n) : nil
        }
    }
}

extension TripTask {
    /// Nil for a to-do, or from a server that doesn't sort packing yet.
    public var packCategory: PackCategory? { list == .packing ? category.map { PackCategory(rawValue: $0) ?? .other } : nil }
}

/// Packing for a child: quantities from the age, the days and the washes. Fixed rules on the server, no AI; nothing is
/// kept but what people add to their packing list.
public enum PackingKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case beach, cold, flight, road
    public var id: String { rawValue }
    /// For the whole stay: clothes by the day, so the days and the washes matter. The others are for the journey itself.
    public var isStay: Bool { self == .beach || self == .cold }
}

/// What the quantities are worked out from. No date of birth: an age in years.
public struct PackingDetails: Sendable, Hashable {
    public var kind: PackingKind
    /// nil: only an age, nobody on the trip.
    public var travellerId: Int?
    public var age: Int
    public var days: Int
    public var laundryDays: Int
    public var nappies: Bool

    public static let dayRange = 1...60, laundryRange = 1...14, ages = 0..<18

    public init(kind: PackingKind, travellerId: Int?, age: Int, days: Int, laundryDays: Int, nappies: Bool) {
        self.kind = kind; self.travellerId = travellerId; self.age = age; self.days = days; self.laundryDays = laundryDays; self.nappies = nappies
    }

    public var body: Body {
        ["template": .string(kind.rawValue), "traveller_id": .num(travellerId.map(Double.init)), "age": .number(Double(age)), "days": .number(Double(days)),
         "laundry_days": .number(Double(laundryDays)), "nappies": .bool(nappies)]
    }
}

public struct PackingItem: Codable, Sendable, Hashable, Identifiable {
    /// The same thing already on the packing list, in any of the app's languages.
    public struct Listed: Codable, Sendable, Hashable {
        public var id: Int
        public var title: String
        public var qty: Int
        public var done: Bool
        /// A viewer can't change what others put on the list.
        public var canChange: Bool
        public init(id: Int, title: String, qty: Int, done: Bool, canChange: Bool) { self.id = id; self.title = title; self.qty = qty; self.done = done; self.canChange = canChange }
    }
    public var key: String
    public var qty: Int
    public var optional: Bool
    public var name: String
    public var listed: Listed?
    public var id: String { key }

    public init(key: String, qty: Int, optional: Bool, name: String, listed: Listed? = nil) { self.key = key; self.qty = qty; self.optional = optional; self.name = name; self.listed = listed }

    /// Where the number starts: what's on the list keeps its own, and optional things start at none.
    public var start: Int { listed?.qty ?? (optional ? 0 : qty) }
    /// What's on the list can go up here, never down.
    public var range: ClosedRange<Int> { let low = listed?.qty ?? 0; return low...Swift.max(99, low) }
    /// Whether this number adds something to the list.
    public func adds(_ n: Int) -> Bool { n > (listed?.qty ?? 0) }
}

public struct PackingPreview: Codable, Sendable, Hashable {
    public var travellerId: Int?
    public var days: Int
    public var laundryDays: Int
    /// Nappies are for the first days only: they're sold everywhere and take a lot of room.
    public var nappyDays: Int
    public var spare: Int
    /// Adding the whole list is part of a plan; looking is free.
    public var allowed: Bool
    public var items: [PackingItem]

    public init(travellerId: Int?, days: Int, laundryDays: Int, nappyDays: Int, spare: Int, allowed: Bool, items: [PackingItem]) {
        self.travellerId = travellerId; self.days = days; self.laundryDays = laundryDays; self.nappyDays = nappyDays; self.spare = spare; self.allowed = allowed; self.items = items
    }

    /// What to send for the numbers someone chose. Things on the list go too, so they're counted as kept.
    public func picks(_ counts: [String: Int]) -> [PackingPick] {
        items.compactMap { x in
            let n = counts[x.key] ?? x.start
            guard x.listed != nil || n > 0 else { return nil }
            return PackingPick(key: x.key, qty: Swift.max(1, n), more: x.listed != nil && x.adds(n))
        }
    }
}

public struct PackingPick: Sendable, Hashable {
    public var key: String
    public var qty: Int
    /// Raise the number of what's on the list already.
    public var more: Bool
    public init(key: String, qty: Int, more: Bool) { self.key = key; self.qty = qty; self.more = more }
    var json: JSON { ["key": .string(key), "qty": .number(Double(qty)), "more": .bool(more)] }
}

/// What takes the additions back, sent as it came.
public struct PackingUndo: Codable, Sendable, Hashable {
    public struct Added: Codable, Sendable, Hashable { public var id: Int; public var title: String }
    public struct Was: Codable, Sendable, Hashable { public var title: String; public var done: Bool }
    public struct Changed: Codable, Sendable, Hashable { public var id: Int; public var title: String; public var was: Was }
    public var added: [Added] = []
    public var changed: [Changed] = []
    var body: Body {
        ["added": .array(added.map { ["id": .number(Double($0.id)), "title": .string($0.title)] }),
         "changed": .array(changed.map { ["id": .number(Double($0.id)), "title": .string($0.title), "was": ["title": .string($0.was.title), "done": .bool($0.was.done)]] })]
    }
}

public struct PackingAdded: Codable, Sendable, Hashable {
    public var added: Int
    public var changed: Int
    public var kept: Int
    /// The items this was about, new and kept.
    public var taskIds: [Int]
    public var undo: PackingUndo
    public var tasks: [TripTask]
}

public struct PackingUndone: Codable, Sendable, Hashable {
    /// Fewer than what was added when something was packed or edited since.
    public var undone: Int
    public var tasks: [TripTask]
}

public extension TripFull {
    /// A day's part of the checklist: what's due that day, and what belongs to one of its plans and has no date of its own.
    /// On a numbered day ("#2") only the second: it has no date.
    func tasks(on day: String) -> [TripTask] {
        let plans = Set(items(on: day).filter { day.hasPrefix("#") || $0.startDate == day }.map(\.id))
        return tasks.filter { t in
            guard t.counts else { return false }
            if let due = t.dueDate { return due.prefix(10) == day }
            return t.itemId.map(plans.contains) ?? false
        }
    }

    /// The trip's length in days, or a week when it has no dates.
    var packingDays: Int { days.isEmpty ? 7 : Swift.min(days.count, PackingDetails.dayRange.upperBound) }
}

public extension Traveller {
    /// A known age, or left out of the cost split like small children are.
    var isChild: Bool { age != nil || splitOut == true }
}

public extension TravelService {
    // Test fakes have no packing for a child.
    func previewPacking(trip: Int, _ details: PackingDetails) async throws -> PackingPreview { throw APIError(status: 404, message: "Not found") }
    func addPacking(trip: Int, _ details: PackingDetails, items: [PackingPick]) async throws -> PackingAdded { throw APIError(status: 404, message: "Not found") }
    func undoPacking(trip: Int, _ undo: PackingUndo) async throws -> PackingUndone { throw APIError(status: 404, message: "Not found") }
    func setTravellerSplitOut(_ id: Int, _ out: Bool) async throws -> [Traveller] { throw APIError(status: 404, message: "Not found") }
}

extension LiveService {
    public func previewPacking(trip: Int, _ details: PackingDetails) async throws -> PackingPreview {
        try await write("POST", "/api/trips/\(trip)/packing/preview", details.body, as: PackingPreview.self)
    }
    public func addPacking(trip: Int, _ details: PackingDetails, items: [PackingPick]) async throws -> PackingAdded {
        var body = details.body
        body["items"] = .array(items.map(\.json))
        return try await write("POST", "/api/trips/\(trip)/packing", body, as: PackingAdded.self)
    }
    public func undoPacking(trip: Int, _ undo: PackingUndo) async throws -> PackingUndone { try await write("POST", "/api/trips/\(trip)/packing/undo", undo.body, as: PackingUndone.self) }
    public func setTravellerSplitOut(_ id: Int, _ out: Bool) async throws -> [Traveller] {
        try await write("PATCH", "/api/travellers/\(id)", ["split_out": .bool(out)], as: Travellers.self).travellers
    }
}
