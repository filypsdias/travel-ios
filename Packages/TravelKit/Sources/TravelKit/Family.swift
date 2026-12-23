import Foundation

/// A nap or break, the same time on every day of the trip: one traveller's, or everyone's (no traveller).
public struct RestTime: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var travellerId: Int?
    public var from: String
    public var to: String
    /// Kept free: plans that overlap it are pointed out.
    public var protect: Bool
    public init(id: Int, travellerId: Int? = nil, from: String, to: String, protect: Bool = true) {
        self.id = id; self.travellerId = travellerId; self.from = from; self.to = to; self.protect = protect
    }
}

/// A plan that overlaps a rest time, with a new time to review when it isn't a booking and there's room.
public struct RestConflict: Codable, Sendable, Hashable, Identifiable {
    public var date: String
    public var itemId: Int
    public var title: String
    public var restIds: [Int]
    public var from: String
    public var to: String?
    public var booked: Bool
    public var newFrom: String?
    public var newTo: String?
    public var id: Int { itemId }

    public init(date: String, itemId: Int, title: String, restIds: [Int], from: String, to: String?, booked: Bool, newFrom: String? = nil, newTo: String? = nil) {
        self.date = date; self.itemId = itemId; self.title = title; self.restIds = restIds; self.from = from; self.to = to
        self.booked = booked; self.newFrom = newFrom; self.newTo = newTo
    }

    public var move: PlanMove? { newFrom.map { PlanMove(itemId: itemId, from: $0, to: newTo, was: .init(from: from, to: to)) } }
}

public struct FamilyTimes: Codable, Sendable, Hashable {
    public var rests: [RestTime]
    public var conflicts: [RestConflict]
    public init(rests: [RestTime] = [], conflicts: [RestConflict] = []) { self.rests = rests; self.conflicts = conflicts }
}

/// A plan's new time and the one it replaces: the server changes nothing if somebody changed the plan meanwhile.
public struct PlanMove: Codable, Sendable, Hashable {
    public struct Times: Codable, Sendable, Hashable {
        public var from: String?
        public var to: String?
        public init(from: String?, to: String?) { self.from = from; self.to = to }
    }
    public var itemId: Int
    public var from: String?
    public var to: String?
    public var was: Times
    public init(itemId: Int, from: String?, to: String?, was: Times) { self.itemId = itemId; self.from = from; self.to = to; self.was = was }

    var json: JSON {
        ["item_id": .number(Double(itemId)), "from": .text(from), "to": .text(to), "was": ["from": .text(was.from), "to": .text(was.to)]]
    }
}

public enum PlaceNeed: String, Codable, Sendable, CaseIterable { case stroller, changing, kidsMenu = "kids_menu" }
public enum FamilyKind: String, Codable, Sendable, CaseIterable { case food, play, park, museum }

/// What OpenStreetMap says about a place. No tag is "unknown", never a guess.
public enum Access: String, Codable, Sendable {
    case yes, limited, no, unknown
    public init(from decoder: Decoder) throws { self = Access(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown }
}

public struct FamilyPlace: Codable, Sendable, Hashable, Identifiable {
    public struct Facts: Codable, Sendable, Hashable {
        public var stroller: Access
        public var changing: Access
        public var kidsMenu: Access
        public init(stroller: Access, changing: Access, kidsMenu: Access) { self.stroller = stroller; self.changing = changing; self.kidsMenu = kidsMenu }
        public subscript(_ need: PlaceNeed) -> Access {
            switch need { case .stroller: stroller; case .changing: changing; case .kidsMenu: kidsMenu }
        }
    }
    public var osm: String
    public var name: String
    public var category: String
    public var address: String?
    public var website: String?
    public var hours: String?
    public var lat: Double
    public var lng: Double
    public var distanceKm: Double
    public var walkMin: Int
    public var facts: Facts
    /// Everything that was asked for is on the map.
    public var confirmed: Bool
    public var closed: Bool?
    public var openUntil: String?
    /// A free time that day, after the rest and inside the opening hours.
    public var at: String?
    public var atEnd: String?
    public var id: String { osm }

    public var isFood: Bool { category == "restaurant" || category == "cafe" }

    /// The plan the server is asked to add.
    public func plan(on date: String) -> Body {
        ["kind": .string(isFood ? "food" : "activity"), "name": .string(name), "lat": .number(lat), "lng": .number(lng), "address": .string(address ?? ""), "website": .string(website ?? ""),
         "hours": .string(hours ?? ""), "date": .string(date), "from": .text(at), "to": .text(atEnd)]
    }
}

public struct FamilyPlaces: Codable, Sendable, Hashable {
    public enum Order: String, Sendable, CaseIterable { case best, near, late }
    public var near: String
    public var places: [FamilyPlace]
    /// How many more there are where the map doesn't say.
    public var unconfirmed: Int

    /// The server's order is the best fit. Closing after midnight counts as later than any evening.
    public func list(unsure: Bool, by order: Order) -> [FamilyPlace] {
        let shown = places.filter { unsure || $0.confirmed }
        func late(_ p: FamilyPlace) -> String { p.openUntil.map { $0 < "05:00" ? "3" + $0 : $0 } ?? "" }
        switch order {
        case .best: return shown
        case .near: return shown.sorted { $0.distanceKm < $1.distanceKm }
        case .late: return shown.sorted { late($0) > late($1) }
        }
    }
}

/// A day's plans and rest times, one list by the hour.
public enum DayEntry: Hashable, Identifiable, Sendable {
    case plan(Item), rest(RestTime)
    public var id: String { switch self { case .plan(let i): "plan-\(i.id)"; case .rest(let r): "rest-\(r.id)" } }
}

public extension TripFull {
    /// Rest times go between the plans by their time; numbered days (a trip without dates) don't have them.
    func timeline(on day: String) -> [DayEntry] {
        let plans = items(on: day).map(DayEntry.plan)
        guard !day.hasPrefix("#"), let rests = family?.rests, !rests.isEmpty else { return plans }
        var out = plans
        for r in rests.sorted(by: { $0.from < $1.from }) {
            let i = out.firstIndex { e in
                switch e {
                case .plan(let p): p.startDate == day && (p.startTime ?? "99") > r.from
                case .rest(let o): o.from > r.from
                }
            }
            out.insert(.rest(r), at: i ?? out.count)
        }
        return out
    }

    func conflicts(on day: String) -> [RestConflict] { family?.conflicts.filter { $0.date == day } ?? [] }

    /// The day with the picked moves made: what's shown before anything changes.
    func timeline(on day: String, moving picked: [RestConflict]) -> [DayEntry] {
        var after = self
        for c in picked {
            guard let new = c.newFrom, let i = after.items.firstIndex(where: { $0.id == c.itemId }) else { continue }
            after.items[i].startTime = new; after.items[i].endTime = c.newTo
        }
        return after.timeline(on: day)
    }

    /// Whose rest it is; nil for everyone's.
    func resting(_ r: RestTime) -> Traveller? { r.travellerId.flatMap { id in travellers.first { $0.id == id } } }
}

public extension TravelService {
    // Test fakes have no family times.
    func setRest(trip: Int, _ body: Body) async throws -> FamilyTimes { throw APIError(status: 404, message: "Not found") }
    func removeRest(trip: Int, id: Int) async throws -> FamilyTimes { throw APIError(status: 404, message: "Not found") }
    func movePlans(trip: Int, _ moves: [PlanMove]) async throws -> [PlanMove] { throw APIError(status: 404, message: "Not found") }
    func familyPlaces(trip: Int, kind: FamilyKind, needs: [PlaceNeed], date: String?, near: Int?) async throws -> FamilyPlaces { throw APIError(status: 404, message: "Not found") }
    func addFamilyPlace(trip: Int, _ body: Body) async throws -> Item { throw APIError(status: 404, message: "Not found") }
}

extension LiveService {
    struct Family: Decodable { var family: FamilyTimes }
    struct Moved: Decodable { var undo: [PlanMove] }
    struct AddedPlace: Decodable { var item: Item }

    public func setRest(trip: Int, _ body: Body) async throws -> FamilyTimes { try await write("PUT", "/api/trips/\(trip)/family/rests", body, as: Family.self).family }
    public func removeRest(trip: Int, id: Int) async throws -> FamilyTimes { try await write("DELETE", "/api/trips/\(trip)/family/rests/\(id)", nil, as: Family.self).family }
    public func movePlans(trip: Int, _ moves: [PlanMove]) async throws -> [PlanMove] {
        try await write("POST", "/api/trips/\(trip)/family/moves", ["moves": .array(moves.map(\.json))], as: Moved.self).undo
    }
    /// Never through the offline cache: it's a search, not part of the trip.
    public func familyPlaces(trip: Int, kind: FamilyKind, needs: [PlaceNeed], date: String?, near: Int?) async throws -> FamilyPlaces {
        var q = "kind=\(kind.rawValue)&needs=\(needs.map(\.rawValue).joined(separator: ","))"
        if let date { q += "&date=\(date)" }
        if let near { q += "&item=\(near)" }
        return try await write("GET", "/api/trips/\(trip)/family/places?\(q)", nil, as: FamilyPlaces.self)
    }
    public func addFamilyPlace(trip: Int, _ body: Body) async throws -> Item { try await write("POST", "/api/trips/\(trip)/family/places", body, as: AddedPlace.self).item }
}
