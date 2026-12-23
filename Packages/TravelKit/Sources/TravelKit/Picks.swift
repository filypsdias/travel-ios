import Foundation

public enum PickList: String, Codable, Sendable, CaseIterable, Identifiable { case todo, packing, shopping; public var id: String { rawValue } }

/// Something that went on a list from the suggestions, to take it back.
public struct Picked: Codable, Sendable, Hashable {
    public var list: PickList
    public var id: Int
    public var title: String
    public init(list: PickList, id: Int, title: String) { self.list = list; self.id = id; self.title = title }
}

/// A suggested task as the person left it (travel #97). Nothing is on a list until they add it.
public struct TaskPick: Codable, Sendable, Hashable, Identifiable {
    /// Its action in the message.
    public var ai: Int
    public var on = true
    public var list: PickList
    public var title: String
    public var due: String?
    public var onlyMe = false
    public var added: Picked?
    public var id: Int { ai }
    public var name: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// What to send: the suggestion's own details with the person's changes on top.
    public func body(_ action: AIAction?) -> JSON {
        var b: Body = [:]
        if list == .shopping { b = action?.item?.object ?? [:] } else if let due { b["due_date"] = .string(due) }
        if let notes = (action?.task ?? action?.item)?["notes"] { b["notes"] = notes }
        b["list"] = .string(list.rawValue); b["title"] = .string(name); b["private"] = .bool(onlyMe)
        return .object(b)
    }
}

extension Array where Element == TaskPick {
    public init(suggested actions: [AIAction]) {
        self = actions.enumerated().compactMap { i, a in
            switch a.type {
            case "add_task": TaskPick(ai: i, list: a.task?["list"]?.string == "packing" ? .packing : .todo, title: a.task?["title"]?.string ?? "", due: a.task?["due_date"]?.string)
            case "add_shopping": TaskPick(ai: i, list: .shopping, title: a.item?["title"]?.string ?? "")
            default: nil
            }
        }
    }
    public var chosen: [TaskPick] { filter { $0.on && $0.added == nil && !$0.name.isEmpty } }

    /// After adding: each one sent becomes what it was saved as. One that was on the list already stays here, unticked.
    public mutating func mark(sent: [TaskPick], added: [Picked]) {
        var pool = added
        for p in sent {
            guard let i = firstIndex(where: { $0.ai == p.ai }) else { continue }
            if let n = pool.firstIndex(where: { $0.list == p.list && $0.title == p.name }) { self[i].added = pool.remove(at: n) } else { self[i].on = false }
        }
    }
    /// After an undo: back to suggestions, except what stayed on its list.
    public mutating func unmark(_ sent: [Picked], left: [Picked]) {
        for i in indices { if let a = self[i].added, sent.contains(a), !left.contains(where: { $0.list == a.list && $0.id == a.id }) { self[i].added = nil } }
    }
}

public struct PicksAdded: Codable, Sendable {
    public struct Kept: Codable, Sendable, Hashable { public var list: PickList; public var title: String }
    public var added: [Picked]
    /// On the list already, so not added again.
    public var kept: [Kept]
}
public struct PicksUndone: Codable, Sendable {
    public var undone: Int
    /// Ticked, bought or changed since, so still there.
    public var left: [Picked]
}

extension LiveService {
    public func addPicks(trip: Int, _ items: [JSON]) async throws -> PicksAdded { try await write("POST", "/api/trips/\(trip)/picks", ["items": .array(items)], as: PicksAdded.self) }
    public func undoPicks(trip: Int, _ added: [Picked]) async throws -> PicksUndone {
        let rows = added.map { JSON.object(["list": .string($0.list.rawValue), "id": .number(Double($0.id)), "title": .string($0.title)]) }
        return try await write("POST", "/api/trips/\(trip)/picks/undo", ["added": .array(rows)], as: PicksUndone.self)
    }
}

extension DemoService {
    public func addPicks(trip: Int, _ items: [JSON]) async throws -> PicksAdded {
        var out = PicksAdded(added: [], kept: [])
        for x in items {
            guard let list = PickList(rawValue: x["list"]?.string ?? ""), let title = x["title"]?.string else { continue }
            let full = try await self.trip(trip)
            let have = list == .shopping ? (full.shopping ?? []).map(\.title) : full.tasks.filter { $0.list.rawValue == list.rawValue }.map(\.title)
            if have.contains(where: { $0.caseInsensitiveCompare(title) == .orderedSame }) { out.kept.append(.init(list: list, title: title)); continue }
            let id = list == .shopping ? try await addShopping(trip: trip, x.object ?? [:]).last { $0.title == title }?.id : try await addTask(trip: trip, x.object ?? [:]).last { $0.title == title }?.id
            if let id { out.added.append(Picked(list: list, id: id, title: title)) }
        }
        return out
    }
    public func undoPicks(trip: Int, _ added: [Picked]) async throws -> PicksUndone {
        let full = try await self.trip(trip)
        var out = PicksUndone(undone: 0, left: [])
        for x in added {
            let same = x.list == .shopping ? (full.shopping ?? []).contains { $0.id == x.id && $0.title == x.title && !$0.bought } : full.tasks.contains { $0.id == x.id && $0.title == x.title && !$0.done }
            guard same else { out.left.append(x); continue }
            if x.list == .shopping { _ = try await deleteShopping(x.id) } else { _ = try await deleteTask(x.id) }
            out.undone += 1
        }
        return out
    }
}
