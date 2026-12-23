import Foundation

/// Price Watch in the demo: only for the UI tests (-plans, -priceWatch), because the demo never has plans on sale by itself.
/// The prices are made up and stay in memory.
struct DemoPriceWatch: Sendable {
    var watches: [PriceWatch] = []
    static let limit = 3
    static let addOn = Purchase(id: 901, product: PlanID.priceWatch, provider: "apple", test: true, status: "active", until: "2027-02-01T00:00:00Z", renews: true)
    static let cities = ["BSB": "Brasília", "LIS": "Lisbon", "GRU": "São Paulo", "NRT": "Tokyo", "MIA": "Miami", "FCO": "Rome", "JFK": "New York", "CDG": "Paris"]

    init(today: Date, sample: Bool) {
        guard sample else { return }
        func day(_ n: Int) -> String { Fmt.ymd(today.addingTimeInterval(Double(n) * 86400)) }
        func at(_ hoursAgo: Double) -> String { Self.stamp(today.addingTimeInterval(-hoursAgo * 3600)) }
        let totals: [Double] = [5890, 5840, 5920, 5710, 5710, 5640, 5580, 5620, 5490, 5310, 5360, 5240, 5180, 5090]
        let history = totals.enumerated().map { i, t in
            PriceWatch.Check(at: at(Double(totals.count - 1 - i) * 24 + 2), total: t, airline: "Sample Air", depart: day(120), return: day(130), bagsIncluded: false, url: "https://example.com/fare")
        }
        watches = [
            PriceWatch(id: 951, from: "BSB", to: "LIS", fromCity: "Brasília", toCity: "Lisbon", depart: day(120), return: day(130), adults: 2, childAges: [2], bags: 1,
                       target: 5200, currency: "BRL", email: true, state: "ok", last: history.last, history: history),
            PriceWatch(id: 952, from: "GRU", to: "NRT", fromCity: "São Paulo", toCity: "Tokyo", depart: day(200), return: day(215), flex: 3, target: 6000, currency: "BRL", state: "stale",
                       last: .init(at: at(75), total: 6480, airline: "Sample Air", depart: day(201), return: day(216), bagsIncluded: true), history: [.init(at: at(99), total: 6540), .init(at: at(75), total: 6480)]),
        ]
    }

    static func stamp(_ d: Date) -> String { ISO8601DateFormatter().string(from: d) }
    var active: Int { watches.count { $0.isActive } }
    func index(_ id: Int) throws -> Int {
        guard let i = watches.firstIndex(where: { $0.id == id }) else { throw APIError(status: 404, message: "Not found") }
        return i
    }
}

public extension DemoService {
    private var hasFares: Bool { plans?.purchases.contains { $0.product == PlanID.priceWatch && $0.isActive } == true }

    func priceWatches() async throws -> PriceWatches {
        var list = fares.watches
        for i in list.indices { list[i].history = nil; if !hasFares, list[i].isActive { list[i].state = "paused" } }
        return PriceWatches(available: plans != nil, subscribed: hasFares, limit: DemoPriceWatch.limit, active: fares.active, currencies: ["BRL", "USD", "EUR", "GBP", "JPY"], canPush: false, watches: DemoStrings.apply(list))
    }
    func priceWatch(_ id: Int) async throws -> PriceWatch { DemoStrings.apply(fares.watches[try fares.index(id)]) }

    func addPriceWatch(_ body: Body) async throws -> PriceWatch {
        guard hasFares else { throw APIError(status: 402, message: "Price Watch is needed", reason: "plan_required") }
        var w = PriceWatch(id: newId(), from: "", to: "", depart: "", target: 0, currency: "USD")
        try write(body, on: &w)
        w.status = fares.active < DemoPriceWatch.limit ? "active" : "draft"
        w.state = w.isActive ? "pending" : "draft"
        fares.watches.append(w)
        return w
    }
    func savePriceWatch(_ id: Int, _ body: Body) async throws -> PriceWatch {
        let i = try fares.index(id), old = fares.watches[i]
        try write(body, on: &fares.watches[i])
        let w = fares.watches[i]
        if w.route != old.route || w.depart != old.depart || w.return != old.return || w.flex != old.flex || w.adults != old.adults || w.childAges != old.childAges || w.bags != old.bags || w.currency != old.currency {
            fares.watches[i].history = []; fares.watches[i].last = nil
            if w.isActive { fares.watches[i].state = "pending" }
        }
        return try await priceWatch(id)
    }
    func stopPriceWatch(_ id: Int) async throws -> PriceWatch {
        let i = try fares.index(id)
        fares.watches[i].status = "stopped"; fares.watches[i].state = "stopped"; fares.watches[i].mutedUntil = nil
        return try await priceWatch(id)
    }
    func startPriceWatch(_ id: Int) async throws -> PriceWatch {
        let i = try fares.index(id)
        guard fares.active < DemoPriceWatch.limit else { throw APIError(status: 409, message: "3 routes are already active.", reason: "watch_limit") }
        fares.watches[i].status = "active"; fares.watches[i].state = fares.watches[i].last == nil ? "pending" : "ok"
        return try await priceWatch(id)
    }
    func mutePriceWatch(_ id: Int, on: Bool) async throws -> PriceWatch {
        fares.watches[try fares.index(id)].mutedUntil = on ? DemoPriceWatch.stamp(Date().addingTimeInterval(86400)) : nil
        return try await priceWatch(id)
    }
    func deletePriceWatch(_ id: Int) async throws { fares.watches.remove(at: try fares.index(id)) }

    private func write(_ body: Body, on w: inout PriceWatch) throws {
        func whole(_ k: String) -> Int? { body[k]?.number.map { Int($0) } }
        if let v = body["from"]?.string { w.from = v; w.fromCity = DemoPriceWatch.cities[v] }
        if let v = body["to"]?.string { w.to = v; w.toCity = DemoPriceWatch.cities[v] }
        // The demo knows a few airports only, so a wrong code is refused like on the server.
        if body["from"] != nil, w.fromCity == nil { throw APIError(status: 400, message: "Choose an airport.", reason: "bad_watch", field: "from") }
        if body["to"] != nil, w.toCity == nil { throw APIError(status: 400, message: "Choose an airport.", reason: "bad_watch", field: "to") }
        if let v = body["depart"]?.string { w.depart = v }
        if let v = body["return"] { w.return = v.string }
        if let v = whole("flex") { w.flex = v }
        if let v = whole("adults") { w.adults = v }
        if let v = body["child_ages"]?.array { w.childAges = v.compactMap { $0.number.map { Int($0) } } }
        if let v = whole("bags") { w.bags = v }
        if let v = body["target"]?.number { w.target = v }
        if let v = body["currency"]?.string { w.currency = v }
        if case .bool(let v)? = body["alert_target"] { w.alertTarget = v }
        if case .bool(let v)? = body["alert_drop"] { w.alertDrop = v }
        if let v = whole("drop_percent") { w.dropPercent = v }
        if case .bool(let v)? = body["push"] { w.push = v }
        if case .bool(let v)? = body["email"] { w.email = v }
    }
}
