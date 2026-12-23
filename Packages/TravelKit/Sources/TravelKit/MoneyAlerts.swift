import Foundation

/// The trip's money at a glance and this person's alerts about it (travel #109): today's spending against the day's
/// target, the dollar, and balances still open after the trip. The server works everything out; the three stay apart.
public struct MoneyAlerts: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
        case pace, rate, settle
        public var id: String { rawValue }
    }
    public struct Spent: Codable, Sendable, Hashable, Identifiable {
        public var id: String
        public var spent: Double
        public init(id: String, spent: Double) { self.id = id; self.spent = spent }
    }
    /// A balance this person is part of. `owe`: they pay; otherwise they're paid.
    public struct Mine: Codable, Sendable, Hashable {
        public var name: String
        public var amount: Double
        public var owe: Bool
        public init(name: String, amount: Double, owe: Bool) { self.name = name; self.amount = amount; self.owe = owe }
    }
    public struct Transfer: Codable, Sendable, Hashable {
        public var from: String
        public var to: String
        public var amount: Double
        public init(from: String, to: String, amount: Double) { self.from = from; self.to = to; self.amount = amount }
    }
    public struct Debts: Codable, Sendable, Hashable {
        public var on: Bool
        public var mine: [Mine]
        public var transfers: [Transfer]
        public init(on: Bool, mine: [Mine] = [], transfers: [Transfer] = []) { self.on = on; self.mine = mine; self.transfers = transfers }
    }
    /// One person's choices, for all their trips.
    public struct Prefs: Codable, Sendable, Hashable {
        public static let thresholds = [1, 2, 3, 5, 10], hours = Array(8...20)
        public var pace: Bool
        public var rate: Bool
        public var settle: Bool
        /// The smallest move of the dollar worth an alert, in percent.
        public var threshold: Int
        public var hour: Int
        public init(pace: Bool = true, rate: Bool = true, settle: Bool = true, threshold: Int = 2, hour: Int = 18) { self.pace = pace; self.rate = rate; self.settle = settle; self.threshold = threshold; self.hour = hour }

        public subscript(_ k: Kind) -> Bool {
            get { switch k { case .pace: pace; case .rate: rate; case .settle: settle } }
            set { switch k { case .pace: pace = newValue; case .rate: rate = newValue; case .settle: settle = newValue } }
        }
        public var clock: String { String(format: "%02d:00", hour) }
        public var body: Body { ["pace": .bool(pace), "rate": .bool(rate), "settle": .bool(settle), "threshold": .number(Double(threshold)), "hour": .number(Double(hour))] }
    }

    public var currency: String
    /// "no_budget", "no_dates", "before", "during" or "ended".
    public var state: String
    public var days: Int?
    public var target: Double?
    public var over: Double
    /// The whole budget is gone; `over` is then what the trip is over by, not the day.
    public var usedUp: Bool
    public var budget: Double
    public var spent: Double
    public var spentToday: Double
    public var byCategory: [Spent]
    public var expensesToday: Int
    /// Something on this trip is priced in dollars, so the rate matters.
    public var dollars: Bool
    public var debts: Debts
    public var prefs: Prefs
    /// One of this person's devices gets notifications.
    public var reachable: Bool

    public init(currency: String, state: String, days: Int? = nil, target: Double? = nil, over: Double = 0, usedUp: Bool = false, budget: Double, spent: Double, spentToday: Double = 0,
                byCategory: [Spent] = [], expensesToday: Int = 0, dollars: Bool = false, debts: Debts = Debts(on: false), prefs: Prefs = Prefs(), reachable: Bool = true) {
        self.currency = currency; self.state = state; self.days = days; self.target = target; self.over = over; self.usedUp = usedUp; self.budget = budget; self.spent = spent; self.spentToday = spentToday
        self.byCategory = byCategory; self.expensesToday = expensesToday; self.dollars = dollars; self.debts = debts; self.prefs = prefs; self.reachable = reachable
    }

    public var leftToday: Double { max(0, (target ?? 0) - spentToday) }

    /// What needs a look now, for the trip's first page; nothing else shows there.
    public func now(_ rate: MoneyRate?) -> [Kind] {
        var out: [Kind] = []
        if prefs.pace, state == "during", over > 0 { out.append(.pace) }
        if prefs.rate, state != "ended", rate?.moved(prefs.threshold) == true { out.append(.rate) }
        if prefs.settle, state == "ended", !debts.mine.isEmpty { out.append(.settle) }
        return out
    }
    /// From 90 days before the trip to 14 after: earlier or later there's nothing to look at.
    public static func near(start: String?, end: String?, today: String = Fmt.today()) -> Bool {
        guard let start, let end, let now = Fmt.date(today), let s = Fmt.daysUntil(start, now: now), let e = Fmt.daysUntil(end, now: now) else { return false }
        return s <= 90 && e >= -14
    }
}

/// Banco Central do Brasil's dollar, and how it moved since the quote before.
public struct MoneyRate: Codable, Sendable, Hashable {
    /// "fresh", "stale" or "unavailable".
    public var state: String
    public var rate: Double?
    public var quoted: String?
    public var previous: Double?
    public var previousQuoted: String?
    /// In percent, up or down.
    public var change: Double?
    public init(state: String, rate: Double? = nil, quoted: String? = nil, previous: Double? = nil, previousQuoted: String? = nil, change: Double? = nil) {
        self.state = state; self.rate = rate; self.quoted = quoted; self.previous = previous; self.previousQuoted = previousQuoted; self.change = change
    }
    public var fresh: Bool { state == "fresh" }
    /// A move the person asked to hear about. An old quote says nothing about today.
    public func moved(_ threshold: Int) -> Bool { fresh && abs(change ?? 0) >= Double(threshold) }
}

public extension TravelService {
    func moneyAlerts(trip: Int) async throws -> MoneyAlerts { throw APIError(status: 404, message: "Not found") }
    func moneyRate(trip: Int) async throws -> MoneyRate { throw APIError(status: 404, message: "Not found") }
    func saveMoneyAlerts(_ body: Body) async throws -> MoneyAlerts.Prefs { throw APIError(status: 404, message: "Not found") }
}

private struct MoneyBox: Codable, Sendable { var money: MoneyAlerts }
private struct RateBox: Codable, Sendable { var rate: MoneyRate }
private struct PrefsBox: Codable, Sendable { var prefs: MoneyAlerts.Prefs }

extension LiveService {
    public func moneyAlerts(trip: Int) async throws -> MoneyAlerts { try await fresh("/api/trips/\(trip)/money-alerts", MoneyBox.self).money }
    public func moneyRate(trip: Int) async throws -> MoneyRate { try await fresh("/api/trips/\(trip)/money-alerts/rate", RateBox.self).rate }
    public func saveMoneyAlerts(_ body: Body) async throws -> MoneyAlerts.Prefs { try await write("PUT", "/api/me/money-alerts", body, as: PrefsBox.self).prefs }
}

extension DemoService {
    public func moneyAlerts(trip: Int) async throws -> MoneyAlerts {
        let b = demoBudget(), cur = b.currency ?? "BRL"
        let split = b.split, me = split?.traveller(user: user.id)
        let debts = MoneyAlerts.Debts(on: split?.on == true,
                                      mine: (split?.transfers ?? []).filter { $0.from == me || $0.to == me }.map { .init(name: split!.name($0.from == me ? $0.to : $0.from), amount: $0.amount, owe: $0.from == me) },
                                      transfers: (split?.transfers ?? []).map { .init(from: split!.name($0.from), to: split!.name($0.to), amount: $0.amount) })
        // UI tests (-moneyAlerts): a made-up day over its target.
        if moneySample {
            return MoneyAlerts(currency: cur, state: "during", days: 6, target: 450, over: 320, budget: 54_000, spent: 52_070, spentToday: 770,
                               byCategory: [.init(id: "food", spent: 620), .init(id: "transport", spent: 150)], expensesToday: 3, dollars: true, debts: debts, prefs: moneyPrefs)
        }
        let now = Fmt.today(today), p = BudgetPace(b, start: full.trip.startDate, end: full.trip.endDate, today: now)
        let during = (full.trip.startDate ?? "9") <= now
        let spentNow = b.expenses.filter { $0.date == now }, spentToday = spentNow.reduce(0) { $0 + ($1.brl ?? $1.amount) }
        var cats: [String: Double] = [:]
        for e in spentNow { cats[e.category, default: 0] += e.brl ?? e.amount }
        let target = p.days.map { max(0, ((p.left() + (during ? spentToday : 0)) / Double($0) * 100).rounded() / 100) }
        let state = !p.isSet ? "no_budget" : p.ended ? "ended" : p.days == nil ? "no_dates" : during ? "during" : "before"
        let used = p.isSet && p.left() < 0
        return MoneyAlerts(currency: cur, state: state, days: p.days, target: target, over: used ? -p.left() : state == "during" ? max(0, spentToday - (target ?? 0)) : 0, usedUp: used,
                           budget: p.budget, spent: p.spent, spentToday: spentToday, byCategory: cats.map { .init(id: $0.key, spent: $0.value) }.sorted { $0.spent > $1.spent }, expensesToday: spentNow.count,
                           dollars: cur == "BRL" && b.expenses.contains { $0.currency == "USD" }, debts: debts, prefs: moneyPrefs)
    }
    public func moneyRate(trip: Int) async throws -> MoneyRate {
        let day = { (n: Int) in Fmt.today(self.today.addingTimeInterval(-Double(n) * 86_400)) }
        return moneySample ? MoneyRate(state: "fresh", rate: 5.42, quoted: day(0), previous: 5.28, previousQuoted: day(1), change: 2.65)
            : MoneyRate(state: "fresh", rate: 5.42, quoted: day(0), previous: 5.39, previousQuoted: day(1), change: 0.56)
    }
    public func saveMoneyAlerts(_ body: Body) async throws -> MoneyAlerts.Prefs {
        for k in MoneyAlerts.Kind.allCases { if case .bool(let on)? = body[k.rawValue] { moneyPrefs[k] = on } }
        if let n = body["threshold"]?.number { moneyPrefs.threshold = Int(n) }
        if let n = body["hour"]?.number { moneyPrefs.hour = Int(n) }
        return moneyPrefs
    }
}
