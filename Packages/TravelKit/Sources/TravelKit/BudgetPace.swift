import Foundation

/// What's left of the trip's budget and for how many days: the website's own sums (web/src/trip/money.ts), so both agree.
public struct BudgetPace: Sendable, Equatable {
    public var budget: Double
    public var spent: Double
    /// What the shopping list still needs, in the trip's currency: it isn't spent yet, but it's no longer free.
    public var toBuy: Double
    /// Booked plans that aren't expenses yet, in the trip's currency: no longer free either.
    public var booked: Double
    /// Days what's left has to last: the whole trip before it starts, the rest of it (today included) during, nil after or without dates.
    public var days: Int?
    public var ended: Bool

    public init(_ b: BudgetData, start: String?, end: String?, today: String = Fmt.today(), toBuy: Double = 0) {
        budget = b.totalBudget ?? 0; spent = b.totalSpent ?? 0; self.toBuy = toBuy; booked = b.bookedTotal
        ended = false
        guard let start, let end, !start.isEmpty, !end.isEmpty else { return }
        ended = today > end
        if !ended { let n = Fmt.days(from: max(today, start), to: end).count; days = n > 0 ? n : nil }
    }
    public var isSet: Bool { budget > 0 }
    public func left(after cost: Double = 0) -> Double { ((budget - spent - booked - toBuy - cost) * 100).rounded() / 100 }
    public func perDay(after cost: Double = 0) -> Double? { days.map { max(0, left(after: cost)) / Double($0) } }
    /// A round step for trying costs out: 10 when about 1,200 is left, 1,000 when it's 150,000 yen.
    public var step: Double { pow(10, max(0, floor(log10(max(scale, 20) / 20)))) }
    /// Where the slider ends. Bigger costs can still be typed.
    public var top: Double { max(step * 20, (scale * 1.25 / step).rounded(.up) * step) }
    /// How far past the budget, 0 when it isn't.
    public var over: Double { max(0, -left()) }
    /// The drawing's parts, spent, booked and still to buy, as shares of the budget. Together never more than the whole bar:
    /// the amounts beside it say how far over it is.
    public var bar: (spent: Double, booked: Double, toBuy: Double) {
        guard isSet else { return (0, 0, 0) }
        let s = min(1, max(0, spent / budget)), b = min(1 - s, max(0, booked / budget))
        return (s, b, min(1 - s - b, max(0, toBuy / budget)))
    }
    private var scale: Double { max(left(), budget / 4) }
}

/// A cost somebody tried out. It never reaches the server.
public struct CostTest: Codable, Sendable, Hashable, Identifiable {
    public var id = UUID()
    public var what: String
    public var cost: Double
    public var left: Double
    public init(what: String, cost: Double, left: Double) { self.what = what; self.cost = cost; self.left = left }
}

/// A booked plan with a price that isn't an expense yet.
public struct BudgetOffer: Codable, Sendable, Hashable {
    public var id: Int
    public var price: Double?
    public var currency: String?
    /// In the trip's currency; nil without an exchange rate right now.
    public var converted: Double?
}

extension BudgetData {
    /// What the booked plans that aren't expenses yet come to.
    public var bookedTotal: Double { (offers ?? []).reduce(0) { $0 + ($1.converted ?? 0) } }
    /// Amounts without an exchange rate, on the shopping list and in the booked plans: shown, never added.
    public func uncounted(with toBuy: ToBuy) -> [CurrencySum] {
        var sums = toBuy.unconverted
        for o in offers ?? [] where o.converted == nil {
            guard let price = o.price, let currency = o.currency else { continue }
            if let i = sums.firstIndex(where: { $0.currency == currency }) { sums[i].amount += price } else { sums.append(CurrencySum(currency: currency, amount: price)) }
        }
        return sums
    }
    public var categorySum: Double { categories.reduce(0) { $0 + ($1.budget ?? 0) } }
    /// The limit for the whole trip, when somebody set one. A server that doesn't say which it is sends only the total:
    /// then it's a limit of its own unless it's just the categories added up.
    public var tripLimit: Double? {
        if let overall { return overall > 0 ? overall : nil }
        guard let t = totalBudget, t > 0, categorySum == 0 || abs(t - categorySum) >= 0.005 else { return nil }
        return t
    }
    /// Only limits per category: their sum is what the trip counts with.
    public var categoriesOnly: Bool { tripLimit == nil && categorySum > 0 }
    /// What to send to change the whole trip's limit. The server keeps only what it's sent, so every category's goes too.
    public func limits(total: Double) -> Body {
        var body: Body = ["total": .number(total)]
        for c in categories { if let b = c.budget, b > 0 { body[c.id] = .number(b) } }
        return body
    }
}

/// The trip's limit as it's being typed. Nothing is saved until the person says so.
public struct BudgetDraft: Sendable, Equatable {
    public var text: String
    /// The categories' sum, when it's what supplies the total now; the field then starts empty, so it isn't replaced by accident.
    public let fromCategories: Double?
    public init(_ b: BudgetData?) {
        text = Amount.input(b?.tripLimit)
        fromCategories = b.flatMap { $0.categoriesOnly ? $0.categorySum : nil }
    }
    /// What can be saved: an amount of at least a cent.
    public var total: Double? { Amount.parse(text).flatMap { $0 >= 0.01 && $0.isFinite ? $0 : nil } }
    /// Something is typed and it isn't an amount to save.
    public var invalid: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty && total == nil }
    /// What the preview counts with: the amount typed, or the categories' sum while nothing is.
    public var preview: Double? { total ?? (invalid ? nil : fromCategories) }
}
