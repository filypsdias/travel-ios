import Foundation

/// An amount in one currency.
public struct CurrencySum: Codable, Sendable, Hashable, Identifiable {
    public var currency: String
    public var amount: Double
    public var id: String { currency }
    public init(currency: String, amount: Double) { self.currency = currency; self.amount = amount }
}

/// What one unit of each currency is worth in the trip's (`to`). A currency without a known rate isn't there, and an
/// amount in it is never added to a total: it's listed as it is. The same rule as the server's budget and the website.
public struct TripRates: Codable, Sendable, Hashable {
    public var to: String
    public var quoted: String?
    public var rates: [String: Double]
    /// Brazil's tax on purchases abroad: only on trips kept in reais.
    public static let iof = 0.035

    public init(to: String, quoted: String? = nil, rates: [String: Double] = [:]) { self.to = to; self.quoted = quoted; self.rates = rates }

    /// What one unit of `currency` is worth, without IOF; nil when it isn't known.
    public func rate(_ currency: String) -> Double? { currency == to ? 1 : rates[currency].flatMap { $0 > 0 ? $0 : nil } }

    /// The trip's currency and every one with a known rate: what an expense can be in.
    public var currencies: [String] { [to] + Currencies.codes.filter { $0 != to && rate($0) != nil } }

    /// In the trip's currency, or nil without a rate (never a guess, never 1). `iof` only counts on a trip in reais.
    public func convert(_ amount: Double, from currency: String, iof: Bool = true) -> Double? {
        guard currency != to else { return Self.round(amount, to) }
        guard let r = rate(currency) else { return nil }
        return Self.round(amount * r * (iof && to == "BRL" ? 1 + Self.iof : 1), to)
    }

    public struct Total: Sendable, Hashable {
        /// In the trip's currency, without what's in `unconverted`.
        public var amount = 0.0
        /// No rate for these right now, so they aren't in `amount`.
        public var unconverted: [CurrencySum] = []
        public init() {}
    }
    /// Amounts in any currencies added up in the trip's: each currency's sum first, then converted, as the server does.
    public func total(_ amounts: [CurrencySum], iof: Bool = true) -> Total {
        var by: [String: Double] = [:], t = Total()
        for a in amounts { by[a.currency, default: 0] += a.amount }
        for (currency, sum) in by.sorted(by: { $0.key < $1.key }) {
            if let v = convert(sum, from: currency, iof: iof) { t.amount += v } else { t.unconverted.append(CurrencySum(currency: currency, amount: Self.round(sum, currency))) }
        }
        t.amount = Self.round(t.amount, to)
        return t
    }

    static func round(_ v: Double, _ currency: String) -> Double { let n = SplitMath.perUnit(currency); return (v * n).rounded() / n }
}

extension TripFull {
    /// The rates into the trip's currency. A server without `rates` only sends the dollar in reais, which says nothing
    /// about a trip in another currency.
    public var exchange: TripRates {
        let cur = trip.currency ?? rates?.to ?? Fmt.currency
        if let rates, rates.to == cur { return rates }
        guard cur == "BRL", let fx else { return TripRates(to: cur) }
        return TripRates(to: cur, quoted: fx.quoted, rates: ["USD": fx.rate])
    }
    /// The shared things still to buy, in the trip's currency.
    public var toBuy: ToBuy { ToBuy(shopping ?? [], rates: exchange) }
    /// What a shopping goal's accepted things cost, bought ones too, in the trip's currency.
    public func cost(goal: Int) -> TripRates.Total {
        let x = exchange
        return x.total((shopping ?? []).filter { $0.goalId == goal && $0.ai == .accepted && !$0.isPrivate }.compactMap { $0.cost(or: x.to) })
    }
}

extension ShopItem {
    /// Its price times how many, or nil without a price.
    public func cost(or tripCurrency: String) -> CurrencySum? {
        guard let price, price > 0 else { return nil }
        return CurrencySum(currency: currency ?? tripCurrency, amount: price * Double(max(1, qty ?? 1)))
    }
}

extension DemoData {
    /// The family trip's rates into reais: its dollar, and the planner's made-up rates for the others.
    static let rates = TripRates(to: "BRL", quoted: "2026-12-14", rates: DemoPlanner.usdRates.filter { $0.key != "BRL" }.mapValues { 5.42 / $0 })
}
