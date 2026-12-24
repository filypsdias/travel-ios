import Foundation

// Splitting a trip's expenses: who paid, who shares each one, and who pays whom to be even. The server
// (src/split.mjs) works out what's saved; the same sums here show each person's part before saving.
// Nothing here moves money.

public enum SplitMode: String, Codable, Sendable, Hashable, CaseIterable { case equal, shares, exact, me }

public struct ExpenseShare: Codable, Sendable, Hashable { public var travellerId: Int; public var weight: Double }

/// What one traveller paid and what their part comes to. `balance` above zero: they're owed money.
public struct SplitPerson: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var name: String
    public var userId: Int?
    /// Left out unless picked, as small children often are.
    public var splitOut: Bool
    public var paid: Double
    public var share: Double
    public var balance: Double
}

public struct SplitTransfer: Codable, Sendable, Hashable, Identifiable {
    public var from: Int
    public var to: Int
    public var amount: Double
    public var id: String { "\(from)-\(to)" }
}

/// One person paid another back, outside the app.
public struct Settlement: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var fromId: Int
    public var toId: Int
    public var amount: Double
    public var date: String
}

public struct SplitInfo: Codable, Sendable, Hashable {
    public var on: Bool
    /// How a new expense starts.
    public var mode: SplitMode
    public var people: [SplitPerson]
    public var transfers: [SplitTransfer]
    public var settlements: [Settlement]
    /// Expenses nobody paid yet: left out of the balances.
    public var unassigned: Int

    public func name(_ id: Int?) -> String { people.first { $0.id == id }?.name ?? "?" }
    public func traveller(user: Int?) -> Int? { user.flatMap { u in people.first { $0.userId == u }?.id } }
}

/// Money in whole smallest units (cents, or whole yen), so every split adds up exactly.
public enum SplitMath {
    /// Of the currencies the app takes, these have no cents (ISO 4217, as on the server).
    static let whole: Set<String> = ["JPY", "KRW", "CLP", "PYG", "VND", "ISK"]
    public static func perUnit(_ currency: String) -> Double { whole.contains(currency) ? 1 : 100 }
    public static func units(_ amount: Double, _ currency: String) -> Int { Int((amount * perUnit(currency)).rounded()) }
    public static func money(_ units: Int, _ currency: String) -> Double { Double(units) / perUnit(currency) }

    /// Each person's part, rounded down; what's left over goes to the payer when they share the expense,
    /// otherwise one each to the largest remainders.
    public static func shareOut(_ value: Int, _ parts: [ExpenseShare], payer: Int?) -> [Int: Int] {
        let total = parts.reduce(0) { $0 + $1.weight }
        guard total > 0 else { return [:] }
        let exact = parts.map { Double(value) * $0.weight / total }
        var out = exact.map { Int(($0 + 1e-9).rounded(.down)) }
        var left = value - out.reduce(0, +)
        if let own = parts.firstIndex(where: { $0.travellerId == payer }) { out[own] += left; left = 0 }
        let order = exact.indices.sorted { a, b in
            let ra = exact[a] - (exact[a] + 1e-9).rounded(.down), rb = exact[b] - (exact[b] + 1e-9).rounded(.down)
            return ra == rb ? a < b : ra > rb
        }
        var k = 0
        while left > 0 { out[order[k % order.count]] += 1; k += 1; left -= 1 }
        return Dictionary(uniqueKeysWithValues: zip(parts.map(\.travellerId), out))
    }

    /// Who pays whom, in few transfers: the biggest debt goes to the biggest credit until all are even.
    static func settleUp(_ balances: [(id: Int, units: Int)]) -> [(from: Int, to: Int, units: Int)] {
        var owed = balances.filter { $0.units > 0 }, owing = balances.filter { $0.units < 0 }.map { (id: $0.id, units: -$0.units) }
        var out: [(from: Int, to: Int, units: Int)] = []
        while let c = owed.indices.max(by: { owed[$0].units < owed[$1].units }), let d = owing.indices.max(by: { owing[$0].units < owing[$1].units }) {
            let n = min(owed[c].units, owing[d].units)
            out.append((owing[d].id, owed[c].id, n))
            owed[c].units -= n; owing[d].units -= n
            owed.removeAll { $0.units == 0 }; owing.removeAll { $0.units == 0 }
        }
        return out
    }
}

public extension Expense {
    /// Who paid and who shares it. One that was never split counts as paid by whoever added it and
    /// shared equally by everyone who isn't left out.
    func shared(in s: SplitInfo) -> (payer: Int?, parts: [ExpenseShare]) {
        switch split ?? "" {
        case "": (paidBy ?? s.traveller(user: createdBy), s.people.filter { !$0.splitOut }.map { ExpenseShare(travellerId: $0.id, weight: 1) })
        case "me": (paidBy, paidBy.map { [ExpenseShare(travellerId: $0, weight: 1)] } ?? [])
        default: (paidBy, shares ?? [])
        }
    }
    /// Each person's part, in the trip's currency.
    func parts(in s: SplitInfo, currency: String) -> [(id: Int, amount: Double)] {
        let (payer, shares) = shared(in: s)
        let out = SplitMath.shareOut(SplitMath.units(brl ?? amount, currency), shares, payer: payer)
        return s.people.compactMap { p in out[p.id].map { (p.id, SplitMath.money($0, currency)) } }
    }
}

/// The split part of the expense form.
public struct SplitDraft: Sendable, Equatable {
    public enum Problem: Sendable { case needPayer, needPeople, mustAdd }

    public var paidBy: Int?
    public var mode: SplitMode
    public var picks: Set<Int>
    public var weights: [Int: Double]
    /// As typed.
    public var exact: [Int: String]

    /// A new expense starts as paid by me and split the trip's usual way, with the children left out; an old one as it was saved.
    public init(_ s: SplitInfo, me: Int?, expense: Expense? = nil) {
        let usual = Set(s.people.filter { !$0.splitOut }.map(\.id))
        picks = usual
        weights = Dictionary(uniqueKeysWithValues: s.people.map { ($0.id, $0.splitOut ? 0 : 1) })
        exact = [:]
        guard let e = expense else {
            paidBy = s.traveller(user: me) ?? s.people.first?.id
            mode = s.mode
            return
        }
        guard let saved = SplitMode(rawValue: e.split ?? "") else {
            paidBy = e.shared(in: s).payer
            mode = .equal
            return
        }
        paidBy = e.paidBy
        mode = saved
        let shares = e.shares ?? []
        switch saved {
        case .equal: picks = Set(shares.map(\.travellerId))
        case .shares: weights = Dictionary(uniqueKeysWithValues: s.people.map { p in (p.id, shares.first { $0.travellerId == p.id }?.weight ?? 0) })
        case .exact: exact = Dictionary(shares.map { ($0.travellerId, Amount.input($0.weight)) }, uniquingKeysWith: { a, _ in a })
        case .me: break
        }
    }

    /// Who's in it, in a fixed order, so leftover cents always land on the same person.
    public var shares: [ExpenseShare] {
        switch mode {
        case .equal: picks.sorted().map { ExpenseShare(travellerId: $0, weight: 1) }
        case .shares: weights.filter { $0.value > 0 }.sorted { $0.key < $1.key }.map { ExpenseShare(travellerId: $0.key, weight: $0.value) }
        case .exact: exact.compactMapValues { Amount.parse($0) }.filter { $0.value > 0 }.sorted { $0.key < $1.key }.map { ExpenseShare(travellerId: $0.key, weight: $0.value) }
        case .me: paidBy.map { [ExpenseShare(travellerId: $0, weight: 1)] } ?? []
        }
    }

    /// Each person's part of `amount`.
    public func parts(_ amount: Double, _ currency: String) -> [Int: Double] {
        if mode == .exact { return Dictionary(uniqueKeysWithValues: shares.map { ($0.travellerId, $0.weight) }) }
        return SplitMath.shareOut(SplitMath.units(amount, currency), shares, payer: paidBy).mapValues { SplitMath.money($0, currency) }
    }

    /// Typed amounts: what's still to assign (below zero: too much).
    public func left(_ amount: Double, _ currency: String) -> Double {
        SplitMath.money(SplitMath.units(amount, currency) - shares.reduce(0) { $0 + SplitMath.units($1.weight, currency) }, currency)
    }

    public func problem(_ amount: Double, _ currency: String) -> Problem? {
        if paidBy == nil { return .needPayer }
        if shares.isEmpty { return .needPeople }
        return mode == .exact && left(amount, currency) != 0 ? .mustAdd : nil
    }

    /// What the server takes with the expense.
    public var body: Body {
        ["paid_by": paidBy.map { .number(Double($0)) } ?? .null, "split": .string(mode.rawValue),
         "shares": .array(mode == .me ? [] : shares.map { ["traveller_id": .number(Double($0.travellerId)), "weight": .number($0.weight)] })]
    }
}

public extension LiveService {
    func updateExpense(_ id: Int, _ body: Body) async throws -> BudgetData { try await write("PATCH", "/api/expenses/\(id)", body, as: BudgetData.self) }
    func addSettlement(trip: Int, _ body: Body) async throws -> BudgetData { try await write("POST", "/api/trips/\(trip)/settlements", body, as: BudgetData.self) }
    func deleteSettlement(_ id: Int) async throws -> BudgetData { try await write("DELETE", "/api/settlements/\(id)", nil, as: BudgetData.self) }
}

// MARK: - Demo

/// The demo trip's split: on, with the children left out.
struct DemoSplit {
    var on = true
    var mode = SplitMode.equal
    var settlements: [Settlement] = []

    /// The same sums as the server's balances().
    func info(_ expenses: [Expense], _ people: [Traveller], currency: String) -> SplitInfo {
        var s = SplitInfo(on: on, mode: mode, people: people.map { SplitPerson(id: $0.id, name: $0.name, userId: $0.userId, splitOut: $0.splitOut == true, paid: 0, share: 0, balance: 0) },
                          transfers: [], settlements: settlements, unassigned: 0)
        var paid: [Int: Int] = [:], share: [Int: Int] = [:], moved: [Int: Int] = [:]
        for e in expenses {
            let (payer, parts) = e.shared(in: s)
            guard let payer, !parts.isEmpty else { s.unassigned += 1; continue }
            let units = SplitMath.units(e.brl ?? e.amount, currency)
            paid[payer, default: 0] += units
            for (id, n) in SplitMath.shareOut(units, parts, payer: payer) { share[id, default: 0] += n }
        }
        for x in settlements { let n = SplitMath.units(x.amount, currency); moved[x.fromId, default: 0] += n; moved[x.toId, default: 0] -= n }
        let balances = s.people.map { p in (id: p.id, units: (paid[p.id] ?? 0) - (share[p.id] ?? 0) + (moved[p.id] ?? 0)) }
        for i in s.people.indices {
            let id = s.people[i].id
            s.people[i].paid = SplitMath.money(paid[id] ?? 0, currency)
            s.people[i].share = SplitMath.money(share[id] ?? 0, currency)
            s.people[i].balance = SplitMath.money(balances[i].units, currency)
        }
        s.transfers = SplitMath.settleUp(balances).map { SplitTransfer(from: $0.from, to: $0.to, amount: SplitMath.money($0.units, currency)) }
        return s
    }
}

extension DemoService {
    /// The budget with who owes whom worked out again.
    func demoBudget() -> BudgetData {
        var b = budgetData
        b.split = split.info(b.expenses, full.travellers, currency: b.currency ?? "BRL")
        return DemoStrings.apply(b)
    }
    /// Card and cash purchases abroad pay IOF, as on the server; without a rate nothing is saved.
    static func money(_ body: Body, _ rates: TripRates) throws -> (amount: Double, currency: String, total: Double) {
        let amount = body["amount"]?.number ?? 0, cur = body["currency"]?.string ?? rates.to
        guard let total = rates.convert(amount, from: cur, iof: body["payment"]?.string != "other") else {
            throw APIError(status: 502, message: "No exchange rate for \(cur) right now.", reason: "no_rate")
        }
        return (amount, cur, total)
    }
    static func splitting(_ e: inout Expense, _ body: Body) {
        guard let how = body["split"]?.string else { return }
        e.split = how
        e.paidBy = body["paid_by"]?.number.map(Int.init)
        e.shares = (body["shares"]?.array ?? []).compactMap { s in s["traveller_id"]?.number.map { ExpenseShare(travellerId: Int($0), weight: s["weight"]?.number ?? 1) } }
    }
    func count(_ e: Expense, _ sign: Double) {
        let v = (e.brl ?? e.amount) * sign
        if let i = budgetData.categories.firstIndex(where: { $0.id == e.category }) { budgetData.categories[i].spent += v }
        budgetData.totalSpent = (budgetData.totalSpent ?? 0) + v
    }

    public func updateExpense(_ id: Int, _ body: Body) async throws -> BudgetData {
        guard let i = budgetData.expenses.firstIndex(where: { $0.id == id }) else { throw APIError(status: 404, message: "Expense not found.") }
        var e = budgetData.expenses[i]
        count(e, -1)
        if let t = body["title"]?.string { e.title = t }
        if let c = body["category"]?.string { e.category = c }
        if let d = body["date"]?.string { e.date = d }
        if let p = body["payment"]?.string { e.payment = p }
        if body["amount"] != nil {
            let m = try Self.money(body, full.exchange)
            if m.amount != e.amount || m.currency != e.currency { e.amount = m.amount; e.currency = m.currency; e.brl = m.total }
        }
        Self.splitting(&e, body)
        budgetData.expenses[i] = e
        count(e, 1)
        return demoBudget()
    }
    public func addSettlement(trip: Int, _ body: Body) async throws -> BudgetData {
        if let seen = body["expected"]?.number {
            let due = demoBudget().split?.transfers.first { Double($0.from) == body["from_id"]?.number && Double($0.to) == body["to_id"]?.number }?.amount ?? 0
            if abs(due - seen) > 0.004 { throw APIError(status: 409, message: Fmt.text("This balance is already settled. Don't send another transfer."), reason: "balance_changed", amount: due) }
        }
        split.settlements.insert(Settlement(id: newId(), fromId: Int(body["from_id"]?.number ?? 0), toId: Int(body["to_id"]?.number ?? 0), amount: body["amount"]?.number ?? 0,
                                            date: body["date"]?.string ?? Fmt.ymd(today)), at: 0)
        return demoBudget()
    }
    public func deleteSettlement(_ id: Int) async throws -> BudgetData { split.settlements.removeAll { $0.id == id }; return demoBudget() }
}
