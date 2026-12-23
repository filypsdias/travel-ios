import Foundation

/// When a plan is: the day, and its hours when it has them.
public struct PlanTime: Codable, Sendable, Hashable {
    public var date: String
    public var from: String?
    public var to: String?
    public init(date: String, from: String? = nil, to: String? = nil) { self.date = date; self.from = from; self.to = to }

    static func minutes(_ hhmm: String) -> Int { let p = hhmm.split(separator: ":").compactMap { Int($0) }; return p.count == 2 ? p[0] * 60 + p[1] : 0 }
    static func clock(_ n: Int) -> String { String(format: "%02d:%02d", n / 60, n % 60) }
    /// Another start; the plan takes as long as it did.
    public func starting(_ start: String) -> PlanTime {
        guard let from, let to else { return PlanTime(date: date, from: start, to: to) }
        return PlanTime(date: date, from: start, to: Self.clock(min(1439, Self.minutes(start) + Self.minutes(to) - Self.minutes(from))))
    }
    var json: JSON { .object(["date": .string(date), "from": from.map(JSON.string) ?? .null, "to": to.map(JSON.string) ?? .null]) }
}

/// A plan on a day its place may be closed (travel #106), how we know, and other days it fits.
public struct ClosureWarning: Codable, Sendable, Hashable, Identifiable {
    public var itemId: Int
    public var title: String
    public var date: String
    public var from: String?
    public var to: String?
    /// "closed" or "hours" (by the map's opening hours), or "holiday" (a public holiday; the place's own hours are unknown).
    public var reason: String
    /// Open from–to that day, when the map knows.
    public var hours: [[String]]?
    public var holiday: String?
    public var website: String?
    public var checkedAt: String
    /// A booking stays where it is.
    public var booked: Bool
    public var suggestions: [PlanTime]
    /// Hidden by this person.
    public var dismissed: Bool
    public init(itemId: Int, title: String, date: String, from: String? = nil, to: String? = nil, reason: String, hours: [[String]]? = nil, holiday: String? = nil, website: String? = nil, checkedAt: String, booked: Bool = false, suggestions: [PlanTime] = [], dismissed: Bool = false) {
        self.itemId = itemId; self.title = title; self.date = date; self.from = from; self.to = to; self.reason = reason; self.hours = hours; self.holiday = holiday
        self.website = website; self.checkedAt = checkedAt; self.booked = booked; self.suggestions = suggestions; self.dismissed = dismissed
    }
    public var id: String { "\(itemId):\(date)" }
    public var time: PlanTime { PlanTime(date: date, from: from, to: to) }
    public var maybe: Bool { reason == "holiday" }
}

public struct Closures: Codable, Sendable, Hashable {
    public struct Holiday: Codable, Sendable, Hashable, Identifiable {
        public var date: String
        public var name: String
        public init(date: String, name: String) { self.date = date; self.name = name }
        public var id: String { date + name }
    }
    /// "ok", "no_dates" or "over".
    public var state: String
    public var today: String?
    public var warnings: [ClosureWarning]?
    public var holidays: [Holiday]?
    /// Countries without a holiday list.
    public var noList: [String]?
    /// Days whose holidays couldn't be read.
    public var unknownDays: Int?
    public var checkedAt: String?
    /// The lists are still being read: ask again in a moment.
    public var checking: Bool?
    public init(state: String, today: String? = nil, warnings: [ClosureWarning] = [], holidays: [Holiday] = [], noList: [String] = [], unknownDays: Int = 0, checkedAt: String? = nil, checking: Bool = false) {
        self.state = state; self.today = today; self.warnings = warnings; self.holidays = holidays; self.noList = noList; self.unknownDays = unknownDays; self.checkedAt = checkedAt; self.checking = checking
    }

    public var open: [ClosureWarning] { (warnings ?? []).filter { !$0.dismissed } }
    public var hidden: [ClosureWarning] { (warnings ?? []).filter(\.dismissed) }
    /// Something to say on the trip's first page; otherwise nothing shows.
    public var speaks: Bool { state == "ok" && !((warnings ?? []).isEmpty && (holidays ?? []).isEmpty) }
    /// From a year before the trip until the day after it.
    public static func near(start: String?, end: String?, today: String = Fmt.today()) -> Bool {
        guard let start, let now = Fmt.date(today), let s = Fmt.daysUntil(start, now: now), let e = Fmt.daysUntil(end ?? start, now: now) else { return false }
        return s <= 365 && e >= -1
    }
    /// The trip's days still to come, for the day picker.
    public func days(start: String?, end: String?) -> [String] {
        guard let start else { return [] }
        return Fmt.days(from: max(start, today ?? start), to: end ?? start)
    }
}

/// Takes the move back.
public struct ClosureMove: Codable, Sendable, Hashable {
    public var itemId: Int
    public var date: String
    public var from: String?
    public var to: String?
    public var was: PlanTime
    public init(itemId: Int, to: PlanTime, was: PlanTime) { self.itemId = itemId; date = to.date; from = to.from; self.to = to.to; self.was = was }
    func body(undo: Bool) -> Body {
        var b: Body = ["item_id": .number(Double(itemId)), "date": .string(date), "from": from.map(JSON.string) ?? .null, "to": to.map(JSON.string) ?? .null, "was": was.json]
        if undo { b["undo"] = .bool(true) }
        return b
    }
}

/// Moved (with its way back), or why not and what would fit.
public struct ClosureMoved: Codable, Sendable, Hashable {
    public struct Clash: Codable, Sendable, Hashable {
        public var title: String
        public var from: String?
        public var booked: Bool
        public init(title: String, from: String?, booked: Bool) { self.title = title; self.from = from; self.booked = booked }
    }
    public var moved: Bool
    public var undo: ClosureMove?
    /// "clash", "closed" or "hours".
    public var reason: String?
    public var hours: [[String]]?
    public var clash: Clash?
    public var options: [PlanTime]?
    public init(moved: Bool, undo: ClosureMove? = nil, reason: String? = nil, hours: [[String]]? = nil, clash: Clash? = nil, options: [PlanTime]? = nil) {
        self.moved = moved; self.undo = undo; self.reason = reason; self.hours = hours; self.clash = clash; self.options = options
    }
}

public extension TravelService {
    func closures(trip: Int) async throws -> Closures { throw APIError(status: 404, message: "Not found") }
    func moveForClosure(trip: Int, _ move: ClosureMove, undo: Bool) async throws -> ClosureMoved { throw APIError(status: 404, message: "Not found") }
    func hideClosure(trip: Int, _ w: ClosureWarning, _ on: Bool) async throws { throw APIError(status: 404, message: "Not found") }
}

private struct ClosuresBox: Codable, Sendable { var closures: Closures }

extension LiveService {
    public func closures(trip: Int) async throws -> Closures { try await fresh("/api/trips/\(trip)/closures", ClosuresBox.self).closures }
    public func moveForClosure(trip: Int, _ move: ClosureMove, undo: Bool) async throws -> ClosureMoved { try await write("POST", "/api/trips/\(trip)/closures/move", move.body(undo: undo), as: ClosureMoved.self) }
    public func hideClosure(trip: Int, _ w: ClosureWarning, _ on: Bool) async throws {
        try await write("POST", "/api/trips/\(trip)/closures/dismiss", ["item_id": .number(Double(w.itemId)), "date": .string(w.date), "reason": .string(w.reason), "on": .bool(on)])
    }
}

extension DemoService {
    /// UI tests (-closures): made-up hours and a made-up holiday. The demo trip has none otherwise.
    public func closures(trip: Int) async throws -> Closures {
        guard closureSample else { return Closures(state: "ok") }
        let day = Fmt.today(today), source = day + " 08:00:00"
        var list: [ClosureWarning] = []
        func add(_ id: Int, on date: String, _ reason: String, hours: [[String]]? = nil, holiday: String? = nil, site: String? = nil, other: [PlanTime] = []) {
            guard let i = full.items.first(where: { $0.id == id && $0.startDate == date }) else { return }
            let booked = i.status == .booked || i.confirmation?.isEmpty == false
            list.append(ClosureWarning(itemId: id, title: i.title, date: date, from: i.startTime, to: i.endTime, reason: reason, hours: hours, holiday: holiday, website: site, checkedAt: source, booked: booked, suggestions: booked ? [] : other, dismissed: closuresHidden.contains("\(id):\(date)")))
        }
        add(4, on: "2027-04-23", "closed", site: "https://www.example.com/museum", other: [PlanTime(date: "2027-04-27", from: "10:00")])
        add(7, on: "2027-04-24", "holiday", holiday: "Founders' Day")
        return Closures(state: "ok", today: day, warnings: list, holidays: [.init(date: "2027-04-24", name: "Founders' Day")], checkedAt: source)
    }
    public func moveForClosure(trip: Int, _ move: ClosureMove, undo: Bool) async throws -> ClosureMoved {
        guard let n = full.items.firstIndex(where: { $0.id == move.itemId }) else { throw APIError(status: 404, message: "Not found") }
        if !undo, let from = move.from,
           let hit = full.items.first(where: { $0.id != move.itemId && $0.startDate == move.date && $0.startTime != nil && abs(PlanTime.minutes($0.startTime!) - PlanTime.minutes(from)) < 60 }) {
            return ClosureMoved(moved: false, reason: "clash", clash: .init(title: hit.title, from: hit.startTime, booked: hit.status == .booked), options: [PlanTime(date: move.date, from: "14:00"), PlanTime(date: "2027-04-27", from: "10:00")])
        }
        full.items[n].startDate = move.date; full.items[n].startTime = move.from; full.items[n].endTime = move.to
        return ClosureMoved(moved: true, undo: undo ? nil : ClosureMove(itemId: move.itemId, to: move.was, was: PlanTime(date: move.date, from: move.from, to: move.to)))
    }
    public func hideClosure(trip: Int, _ w: ClosureWarning, _ on: Bool) async throws { if on { closuresHidden.insert(w.id) } else { closuresHidden.remove(w.id) } }
}
