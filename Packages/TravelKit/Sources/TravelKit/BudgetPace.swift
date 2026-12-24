import Foundation

/// What's left of the trip's budget and for how many days: the website's own sums (web/src/trip/money.ts), so both agree.
public struct BudgetPace: Sendable, Equatable {
    public var budget: Double
    public var spent: Double
    /// What the shopping list still needs, in the trip's currency: it isn't spent yet, but it's no longer free.
    public var toBuy: Double
    /// Days what's left has to last: the whole trip before it starts, the rest of it (today included) during, nil after or without dates.
    public var days: Int?
    public var ended: Bool

    public init(_ b: BudgetData, start: String?, end: String?, today: String = Fmt.today(), toBuy: Double = 0) {
        budget = b.totalBudget ?? 0; spent = b.totalSpent ?? 0; self.toBuy = toBuy
        ended = false
        guard let start, let end, !start.isEmpty, !end.isEmpty else { return }
        ended = today > end
        if !ended { let n = Fmt.days(from: max(today, start), to: end).count; days = n > 0 ? n : nil }
    }
    public var isSet: Bool { budget > 0 }
    public func left(after cost: Double = 0) -> Double { ((budget - spent - toBuy - cost) * 100).rounded() / 100 }
    public func perDay(after cost: Double = 0) -> Double? { days.map { max(0, left(after: cost)) / Double($0) } }
    /// A round step for trying costs out: 10 when about 1,200 is left, 1,000 when it's 150,000 yen.
    public var step: Double { pow(10, max(0, floor(log10(max(scale, 20) / 20)))) }
    /// Where the slider ends. Bigger costs can still be typed.
    public var top: Double { max(step * 20, (scale * 1.25 / step).rounded(.up) * step) }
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

/// A booked plan with a price that isn't an expense yet. Only counted here, so its details aren't read.
public struct BudgetOffer: Codable, Sendable, Hashable { public var id: Int }
