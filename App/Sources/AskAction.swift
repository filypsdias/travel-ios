import Foundation
import TravelKit

/// What an Ask AI suggestion would do, as people read it: names and dates, never a plan's number or "2027-04-16".
extension AIAction {
    func title(in items: [Item]) -> String {
        switch type {
        case "add_plan":
            let kind = plan?["kind"]?.string.flatMap(ItemKind.init(rawValue:)) ?? .activity
            // German capitalises nouns; the other languages read the type in lower case mid-sentence.
            let word = Fmt.locale.language.languageCode?.identifier == "de" ? kind.label : kind.label.lowercased()
            return String(localized: "Add \(word): \(plan?["title"]?.string ?? "")")
        case "update_plan":
            let name = items.first { $0.id == id }?.title ?? String(localized: "ask.aPlan", defaultValue: "a plan", comment: "Inside “Change …”, when the plan's name isn't known")
            return String(localized: "Change \(name)")
        case "add_task":
            let name = task?["title"]?.string ?? ""
            return task?["list"]?.string == "packing" ? String(localized: "Add to packing: \(name)") : String(localized: "Add to to-dos: \(name)")
        case "add_shopping": return String(localized: "Add to shopping: \(item?["title"]?.string ?? "")")
        default: return type
        }
    }

    /// When, where and how much for a new plan; each changed field for a change.
    var detail: String {
        switch type {
        case "add_plan":
            let when = [plan?["start_date"]?.string.map(Self.day), plan?["start_time"]?.string].compactMap { $0 }.joined(separator: " ")
            let price = plan?["price"]?.number.map { Fmt.money($0, plan?["currency"]?.string ?? Fmt.currency) }
            return [when, plan?["location"]?.string, price].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        case "update_plan":
            return (changes?.object ?? [:]).sorted { Self.place($0.key) < Self.place($1.key) }
                .map { "\(Self.name($0.key)): \(Self.shown($0.key, $0.value))" }.joined(separator: " · ")
        default: return ""
        }
    }

    private static let order = ["title", "kind", "status", "start_date", "start_time", "end_date", "end_time", "location", "address", "price", "currency"]
    private static func place(_ key: String) -> Int { order.firstIndex(of: key) ?? order.count }
    private static func day(_ s: String) -> String { let d = Fmt.weekdayDate(s); return d.isEmpty ? s : d }

    private static func shown(_ key: String, _ value: JSON) -> String {
        if let n = value.number { return n.formatted(.number.locale(Fmt.locale)) }
        guard let s = value.string, !s.isEmpty else { return "—" }
        switch key {
        case "start_date", "end_date": return day(s)
        case "status": return ItemStatus(rawValue: s)?.label ?? s
        case "kind": return ItemKind(rawValue: s)?.label ?? s
        default: return String(s.prefix(60))
        }
    }

    private static func name(_ key: String) -> String {
        switch key {
        case "start_date": String(localized: "ask.field.start_date", defaultValue: "date")
        case "start_time": String(localized: "ask.field.start_time", defaultValue: "time")
        case "end_date": String(localized: "ask.field.end_date", defaultValue: "end")
        case "end_time": String(localized: "ask.field.end_time", defaultValue: "end time")
        case "status": String(localized: "ask.field.status", defaultValue: "status")
        case "title": String(localized: "ask.field.title", defaultValue: "name")
        case "location": String(localized: "ask.field.location", defaultValue: "place")
        case "address": String(localized: "ask.field.address", defaultValue: "address")
        case "notes": String(localized: "ask.field.notes", defaultValue: "notes")
        case "price": String(localized: "ask.field.price", defaultValue: "price")
        case "currency": String(localized: "ask.field.currency", defaultValue: "currency")
        case "url": String(localized: "ask.field.url", defaultValue: "link")
        case "kind": String(localized: "ask.field.kind", defaultValue: "type")
        case "confirmation": String(localized: "ask.field.confirmation", defaultValue: "reference")
        default: key
        }
    }
}
