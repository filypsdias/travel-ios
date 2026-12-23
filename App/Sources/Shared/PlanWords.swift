import Foundation
import TravelKit

/// Plans in the app's words: names, limits, and why something needs a plan. Same sentences as the website
/// (travel web/src/plans.ts). Prices come from the App Store and limits from the server; nothing here knows an amount.
enum PlanWords {
    static func install() { PlanNeed.words = { needed($0) } }

    static func name(_ id: String?) -> String {
        switch id {
        case PlanID.tripPass: String(localized: "Trip Pass")
        case PlanID.annual: String(localized: "Annual plan")
        case PlanID.priceWatch: String(localized: "Price Watch")
        default: String(localized: "Free plan")
        }
    }

    static func number(_ n: Int) -> String { n.formatted(.number.locale(Fmt.locale)) }

    /// "5 GB", "200 MB": round numbers, for limits.
    static func space(_ bytes: Int) -> String {
        let gb = Double(bytes) / Double(1 << 30)
        return gb >= 1 ? "\(gb.formatted(.number.precision(.fractionLength(0...1)).locale(Fmt.locale))) GB" : "\(number(Int((Double(bytes) / Double(1 << 20)).rounded()))) MB"
    }

    /// "31 December 2026" in the app's language, from the server's time stamp.
    static func date(_ iso: String?) -> String? {
        guard let iso else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        guard let d = f.date(from: iso) ?? plain.date(from: iso) ?? Fmt.date(iso) else { return nil }
        return d.formatted(.dateTime.day().month(.wide).year().locale(Fmt.locale))
    }

    /// What to say when a plan is needed or an allowance is used up; nil when nothing was refused.
    static func needed(_ n: PlanNeed) -> String? {
        guard n.code == "plan_required" || n.code == "plan_limit" else { return nil }
        switch n.feature {
        case "ai":
            let limit = number(n.limit ?? 0)
            let text: String
            if let left = n.left, left > 0 {
                text = String(localized: "This needs \(number(n.needs ?? 1)) AI requests and only \(number(left)) are left.")
            } else if n.isPaidAllowance {
                text = String(localized: "This plan's \(limit) AI requests are used up.")
            } else {
                text = String(localized: "You've used your \(limit) free AI requests.")
            }
            return date(n.resetsAt).map { text + " " + String(localized: "Starts again on \($0)") } ?? text
        case "import": return String(localized: "You've used the free booking import. A plan reads as many as its AI requests allow; adding bookings by hand stays free.")
        case "photos":
            let size = space(n.limitBytes ?? 0)
            return n.code == "plan_required" ? String(localized: "This trip's \(size) of free photo space is full.")
                : String(localized: "This trip's \(size) of photo space is full. Delete some photos to add more.")
        case "passes": return String(localized: "Boarding passes are part of a plan.")
        case "live_flights": return String(localized: "Live flight tracking is part of a plan.")
        case "review": return String(localized: "The AI trip review is part of a plan.")
        case "templates": return String(localized: "Suggested checklists are part of a plan. Adding your own items stays free.")
        case "wardrobe": return String(localized: "Outfits for each day are part of a plan. Packing by hand stays free.")
        case "offline": return String(localized: "Saving a trip for offline use is part of a plan.")
        case "price_watch": return String(localized: "Watching flight prices needs Price Watch, a monthly add-on.")
        default: return String(localized: "This is part of a plan.")
        }
    }

    /// Why a plan couldn't be bought or used: the server's short code in the app's words.
    static func text(_ error: Error) -> String {
        switch (error as? APIError)?.reason {
        case "feature_off": String(localized: "Plans aren't available yet.")
        case "not_for_sale": String(localized: "This plan isn't available yet.")
        case "trip_needed": String(localized: "Choose the trip this pass is for.")
        case "already_covered": String(localized: "This trip already has a plan.")
        case "trip_over": String(localized: "This trip is over, so a pass wouldn't add anything.")
        case "already_active": String(localized: "You already have this plan.")
        case "pass_used": String(localized: "This pass is already in use or has ended.")
        case "payment_unavailable": String(localized: "Payments aren't working right now. Nothing was charged. Try again in a few minutes.")
        case "other_account": String(localized: "This purchase belongs to another Tripola account. Sign in to that account to use it.")
        default: error.localizedDescription
        }
    }
}
