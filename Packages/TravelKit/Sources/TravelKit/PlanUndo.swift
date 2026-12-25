import Foundation

/// How to take back a plan Ask AI added or changed, only while no later edit would be lost.
public struct PlanUndo: Codable, Sendable, Hashable {
    public var id: Int
    /// The changed fields as they were; nil when the plan was new, so taking it back deletes it.
    public var was: [String: JSON]?
    /// What has to be unchanged. A change only writes its own fields back, so only those count. Taking back a new plan
    /// deletes it, so any edit counts: the time of the last one.
    public var now: [String: JSON]

    /// nil when the app can't tell what was there before (a field only a newer server knows).
    public init?(_ action: AIAction, before: Item?, after: Item) {
        id = after.id
        switch action.type {
        case "add_plan":
            now = after.fields(["updated_at"])
        case "update_plan":
            let keys = Array((action.changes?.object ?? [:]).keys)
            guard let before, before.id == after.id, !keys.isEmpty, keys.allSatisfy(Item.asked.contains) else { return nil }
            was = before.fields(keys); now = after.fields(keys)
        default: return nil
        }
    }

    public func possible(in items: [Item]) -> Bool {
        // Without the time of the last edit, there's no telling what a new plan would take with it.
        if was == nil, now["updated_at"]?.string == nil { return false }
        return items.first { $0.id == id }.map { $0.fields(Array(now.keys)) == now } ?? false
    }
}

extension Item {
    /// What Ask AI may set, by the server's names.
    static let asked: Set<String> = ["kind", "status", "title", "start_date", "start_time", "end_date", "end_time", "location", "address", "confirmation", "url", "notes", "price", "currency"]
    func fields(_ keys: [String]) -> [String: JSON] {
        Dictionary(uniqueKeysWithValues: Set(keys).map { ($0, field($0)) })
    }
    private func field(_ key: String) -> JSON {
        switch key {
        case "kind": .string(kind.rawValue)
        case "status": .string(status.rawValue)
        case "title": .string(title)
        case "start_date": .text(startDate)
        case "start_time": .text(startTime)
        case "end_date": .text(endDate)
        case "end_time": .text(endTime)
        case "location": .text(location)
        case "address": .text(address)
        case "confirmation": .text(confirmation)
        case "url": .text(url)
        case "notes": .text(notes)
        case "price": .num(price)
        case "currency": .text(currency)
        case "updated_at": .text(updatedAt)
        default: .null
        }
    }
}

extension TravelService {
    /// Checks the plan as it is now, because someone else may have changed it since it was shown. False when it stays.
    /// Never against the phone's saved copy, which can be older than that change.
    @discardableResult public func undo(_ u: PlanUndo, trip: Int) async throws -> Bool {
        guard u.possible(in: try await freshTrip(trip).items) else { return false }
        if let was = u.was { _ = try await updateItem(u.id, was) } else { try await deleteItem(u.id) }
        return true
    }
}
