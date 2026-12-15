import Foundation

// The AI Concierge in the demo: a ready Shopping goal with ranked outlets and suggestions, and new goals that
// "search" for a few seconds before their places appear. Places are real Miami spots; scores, reasons, prices
// and weights are made up.

extension DemoService {
    public func addGoal(trip: Int, _ body: Body) async throws -> Goal {
        let kind = GoalKind(rawValue: body["kind"]?.string ?? "") ?? .custom
        let id = newId()
        let prefs = DemoData.prefs(body["prefs"]?.object ?? [:], kind: kind)
        let title = body["title"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? DemoData.goalTitle(kind)
        var g = Goal(id: id, tripId: trip, kind: kind, title: title, prompt: body["prompt"]?.string ?? "", prefs: prefs, lang: "en", status: .working,
                     step: "Finding places on the map…", origin: DemoData.hotel, rankedBy: nil, totals: GoalTotals(bagKg: Double(prefs.bags) * 23),
                     guidance: kind == .shopping ? DemoData.guidance : nil, attribution: "© OpenStreetMap contributors", places: [])
        g.status = body["search"] == .bool(false) ? .new : .working
        goalStarted[id] = Date()
        full.goals = (full.goals ?? []) + [g]
        return g
    }

    public func goal(_ id: Int) async throws -> Goal {
        try advance(id)
        guard let g = full.goals?.first(where: { $0.id == id }) else { throw APIError(status: 404, message: "Goal not found.") }
        return g
    }

    public func updateGoal(_ id: Int, _ body: Body) async throws -> Goal {
        try mutateGoal(id) { g in
            if let v = body["title"]?.string, !v.isEmpty { g.title = v }
            if let v = body["prompt"]?.string { g.prompt = v }
            if let p = body["prefs"]?.object { g.prefs = DemoData.prefs(p, kind: g.kind) }
        }
        DemoService.retotal(&full)
        return try await goal(id)
    }

    public func deleteGoal(_ id: Int) async throws -> GoalsLeft {
        full.goals?.removeAll { $0.id == id }
        full.shopping?.removeAll { $0.goalId == id && $0.ai == .pending }
        full.tasks.removeAll { $0.goalId == id && $0.ai == .pending }
        return GoalsLeft(goals: full.goals ?? [], shopping: visibleShopping, tasks: visibleTasks)
    }

    public func searchGoal(_ id: Int, widen: Bool) async throws -> Goal {
        try mutateGoal(id) { g in
            g.status = .working; g.step = "Finding places on the map…"; g.error = nil
            if widen { g.prefs.radiusKm = min(80, g.prefs.radiusKm * 2) }
        }
        goalStarted[id] = Date()
        return try await goal(id)
    }

    public func setGoalPlace(goal: Int, place: Int, dismissed: Bool) async throws -> GoalChange {
        try mutateGoal(goal) { g in
            guard let i = g.places?.firstIndex(where: { $0.id == place }) else { return }
            g.places?[i].dismissed = dismissed
        }
        return GoalChange(goal: try await self.goal(goal), shopping: visibleShopping, tasks: visibleTasks)
    }

    public func scheduleGoalPlace(goal: Int, place: Int, date: String?, time: String?) async throws -> GoalScheduled {
        guard let g = full.goals?.first(where: { $0.id == goal }), let p = g.places?.first(where: { $0.id == place }) else { throw APIError(status: 404, message: "Place not found.") }
        let food = g.kind == .food || ["restaurant", "cafe", "fast_food"].contains(p.category ?? "")
        let item = Item(id: newId(), kind: food ? .food : .activity, status: .idea, title: p.name, startDate: date, startTime: time, address: p.address,
                        notes: "\(g.title): \(p.reasons.joined(separator: " · "))\nFound by the AI Concierge · © OpenStreetMap contributors", lat: p.lat, lng: p.lng)
        full.items.append(item)
        try mutateGoal(goal) { g in
            guard let i = g.places?.firstIndex(where: { $0.id == place }) else { return }
            g.places?[i].itemId = item.id; g.places?[i].dismissed = false
        }
        return GoalScheduled(goal: try await self.goal(goal), item: item)
    }

    public func addShopList(trip: Int, name: String) async throws -> [ShopList] {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { throw APIError(status: 400, message: "Give the list a name.") }
        if (full.shopLists ?? []).contains(where: { $0.name.lowercased() == n.lowercased() }) { throw APIError(status: 409, message: "There's already a list with that name.") }
        full.shopLists = (full.shopLists ?? []) + [ShopList(id: newId(), tripId: trip, name: n, sort: (full.shopLists?.count ?? 0) + 1)]
        return full.shopLists ?? []
    }
    public func renameShopList(_ id: Int, name: String) async throws -> [ShopList] {
        if let i = full.shopLists?.firstIndex(where: { $0.id == id }) { full.shopLists?[i].name = name }
        return full.shopLists ?? []
    }
    public func deleteShopList(_ id: Int) async throws -> ShopListsChange {
        full.shopLists?.removeAll { $0.id == id }
        for i in (full.shopping ?? []).indices where full.shopping?[i].listId == id { full.shopping?[i].listId = nil }
        return ShopListsChange(shopLists: full.shopLists ?? [], shopping: visibleShopping)
    }

    // MARK: helpers

    var visibleShopping: [ShopItem] { (full.shopping ?? []).filter { $0.ai != .dismissed } }
    var visibleTasks: [TripTask] { full.tasks.filter { $0.ai != .dismissed } }

    func mutateGoal(_ id: Int, _ f: (inout Goal) -> Void) throws {
        guard let i = full.goals?.firstIndex(where: { $0.id == id }) else { throw APIError(status: 404, message: "Goal not found.") }
        f(&full.goals![i])
    }

    /// A searching goal moves on with time: the map search, the AI ranking, then the places and suggestions.
    func advance(_ id: Int) throws {
        guard let start = goalStarted[id], let g = full.goals?.first(where: { $0.id == id }), g.status == .working else { return }
        let t = Date().timeIntervalSince(start)
        if t < 1.6 { return }
        if t < 3.4 { try mutateGoal(id) { $0.step = "Ranking the places with AI…" }; return }
        goalStarted[id] = nil
        let kept = g.places ?? []
        var places = DemoData.places(for: g.kind, goal: id, prefs: g.prefs, nextId: { self.newId() })
        // Searching again keeps what was already added to a day or dismissed.
        for i in places.indices {
            if let old = kept.first(where: { $0.name == places[i].name }) { places[i].itemId = old.itemId; places[i].dismissed = old.dismissed }
        }
        try mutateGoal(id) { g in
            g.status = .ready; g.step = nil; g.places = places; g.rankedBy = "ai"; g.searchedAt = Fmt.ymd(Date())
            g.note = DemoData.note(g.kind)
        }
        // New suggestions replace the ones nobody decided on.
        full.shopping?.removeAll { $0.goalId == id && $0.ai == .pending }
        full.tasks.removeAll { $0.goalId == id && $0.ai == .pending }
        for s in DemoData.suggestions(for: g.kind, goal: id, nextId: { self.newId() }) {
            if !(full.shopping ?? []).contains(where: { $0.goalId == id && $0.title == s.title }) { full.shopping = (full.shopping ?? []) + [s] }
        }
        for t in DemoData.taskSuggestions(for: g.kind, goal: id, nextId: { self.newId() }) {
            if !full.tasks.contains(where: { $0.goalId == id && $0.title == t.title }) { full.tasks.append(t) }
        }
        DemoService.retotal(&full)
    }

    /// Each goal's totals from its suggestions, as the server works them out.
    static func retotal(_ t: inout TripFull) {
        guard var goals = t.goals else { return }
        for i in goals.indices {
            let id = goals[i].id
            let rows = (t.shopping ?? []).filter { $0.goalId == id && !$0.isPrivate }
            let acc = rows.filter { $0.ai == .accepted }
            func sum(_ cur: String) -> Double { (acc.filter { $0.currency == cur }.reduce(0) { $0 + ($1.price ?? 0) * Double($1.qty ?? 1) } * 100).rounded() / 100 }
            let tasks = t.tasks.filter { $0.goalId == id && !$0.isPrivate }
            goals[i].totals = GoalTotals(pendingItems: rows.filter { $0.ai == .pending }.count, acceptedItems: acc.count,
                                         pendingTasks: tasks.filter { $0.ai == .pending }.count, acceptedTasks: tasks.filter { $0.ai == .accepted }.count,
                                         usd: sum("USD"), brl: sum("BRL"),
                                         weightKg: (acc.reduce(0) { $0 + ($1.weightKg ?? 0) * Double($1.qty ?? 1) } * 10).rounded() / 10,
                                         bagKg: Double(goals[i].prefs.bags) * 23)
        }
        t.goals = goals
    }
}

extension DemoData {
    /// The family's hotel in Brickell: the goals measure distances from here.
    static let hotel = GoalOrigin(lat: 25.7617, lng: -80.1918, label: "Brickell Bay Suites", from: "hotel")

    static let guidance = GoalGuidance(
        title: "Customs and baggage",
        disclaimer: "General pointers only. The official pages have the current limits and rules.",
        links: [GuidanceLink(label: "Receita Federal: traveller's allowance", url: "https://www.gov.br/receitafederal/pt-br/assuntos/aduana-e-comercio-exterior/manuais/viajantes"),
                GuidanceLink(label: "e-DBV: declare goods online", url: "https://www.edbv.receita.fazenda.gov.br"),
                GuidanceLink(label: "Your airline's baggage rules", url: "https://www.google.com/search?q=airline+baggage+allowance")])

    static func goalTitle(_ k: GoalKind) -> String {
        ["shopping": "Shopping", "food": "Food", "kids": "With the kids", "sights": "Sightseeing", "outdoors": "Outdoors", "custom": "Goal"][k.rawValue] ?? "Goal"
    }

    static func prefs(_ p: [String: JSON], kind: GoalKind) -> GoalPrefs {
        let list: (String) -> [String] = { key in
            if case .array(let a)? = p[key] { return a.compactMap(\.string) }
            return (p[key]?.string ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return GoalPrefs(budgetBrl: p["budget_brl"]?.number, radiusKm: p["radius_km"]?.number ?? (kind == .shopping ? 25 : 5),
                         kidFriendly: p["kid_friendly"] != .bool(false), types: list("types"), stores: list("stores"),
                         mustHaves: p["must_haves"]?.string ?? "", bags: kind == .shopping ? Int(p["bags"]?.number ?? 1) : 0)
    }

    static func note(_ k: GoalKind) -> String {
        switch k {
        case .shopping: "Outlets first for the best prices on kids' clothes and sneakers; malls near the hotel for a quick trip."
        case .food: "Ranked by how close they are, a kids' menu or space for a stroller, and a likely price under the budget."
        default: "Ranked by how well they fit the goal, the distance from the hotel and opening hours."
        }
    }

    static func km(_ lat: Double, _ lng: Double) -> Double {
        let r = 6371.0, dLat = (lat - hotel.lat) * .pi / 180, dLng = (lng - hotel.lng) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(hotel.lat * .pi / 180) * cos(lat * .pi / 180) * sin(dLng / 2) * sin(dLng / 2)
        return (r * 2 * atan2(sqrt(a), sqrt(1 - a)) * 10).rounded() / 10
    }

    typealias Spot = (name: String, category: String, lat: Double, lng: Double, address: String, hours: String, site: String, price: Int?, fit: Int, reasons: [String])

    static let outlets: [Spot] = [
        ("Dolphin Mall", "mall", 25.7880, -80.3810, "11401 NW 12th St, Miami", "Mo-Sa 10:00-21:30; Su 11:00-20:00", "https://www.shopdolphinmall.com", 2, 94,
         ["Outlet prices on Nike, Carter's and Levi's", "Family restrooms and stroller rental", "Electronics at Best Buy next door"]),
        ("Sawgrass Mills", "mall", 26.1517, -80.3214, "12801 W Sunrise Blvd, Sunrise", "Mo-Sa 10:00-21:00; Su 11:00-20:00", "https://www.simon.com/mall/sawgrass-mills", 2, 90,
         ["Biggest outlet in Florida: most of the list in one trip", "Kids' brands: Carter's, OshKosh, Gap Kids", "A long drive: plan a whole morning"]),
        ("Aventura Mall", "mall", 25.9566, -80.1424, "19501 Biscayne Blvd, Aventura", "Mo-Sa 10:00-21:30; Su 12:00-20:00", "https://aventuramall.com", 3, 81,
         ["Apple Store and Target in one place", "Indoor slide and play area for the kids", "Pricier than the outlets"]),
        ("Brickell City Centre", "mall", 25.7670, -80.1932, "701 S Miami Ave, Miami", "Mo-Sa 10:00-21:30; Su 12:00-19:00", "https://www.brickellcitycentre.com", 3, 76,
         ["A five-minute walk from the hotel", "Saks Off 5th for discounted brands", "Good for a quick evening trip"]),
        ("Target Miami Midtown", "department_store", 25.8050, -80.1960, "3401 N Miami Ave, Miami", "Mo-Su 08:00-22:00", "https://www.target.com", 1, 72,
         ["Cheap baby basics: bodysuits, wipes, snacks", "Car seats and travel strollers", "Open late, easy parking"]),
        ("Bayside Marketplace", "mall", 25.7784, -80.1868, "401 Biscayne Blvd, Miami", "Mo-Th 10:00-22:00; Fr-Su 10:00-23:00", "https://www.baysidemarketplace.com", 2, 61,
         ["Souvenirs by the water", "Boat tours from the same pier", "Few of the brands on the list"]),
        ("Best Buy Dolphin", "electronics", 25.7867, -80.3787, "11253 NW 12th St, Miami", "Mo-Sa 10:00-21:00; Su 11:00-19:00", "https://www.bestbuy.com", 2, 58,
         ["Headphones, tablets and chargers", "Ask for the US/Brazil plug check", "Prices before tax"]),
    ]

    static let restaurants: [Spot] = [
        ("La Sandwicherie Brickell", "restaurant", 25.7625, -80.1930, "1201 Brickell Ave, Miami", "Mo-Su 08:00-22:00", "https://lasandwicherie.com", 1, 93,
         ["Two minutes from the hotel", "Quick, simple food the kids like", "About R$ 120 for four"]),
        ("Versailles Restaurant", "restaurant", 25.7655, -80.2532, "3555 SW 8th St, Miami", "Mo-Su 08:00-01:00", "https://versaillesrestaurant.com", 2, 89,
         ["Cuban classics, a Miami must", "Kids' menu and high chairs", "Busy at lunch: go before noon"]),
        ("Pinch Kitchen", "restaurant", 25.8390, -80.1830, "8601 Biscayne Blvd, Miami", "Tu-Su 11:00-22:00", "https://pinchmiami.com", 2, 82,
         ["Fresh, light dishes", "Space for a stroller", "Around R$ 250 for the family"]),
        ("Shake Shack Brickell", "fast_food", 25.7680, -80.1925, "1111 SW 1st Ave, Miami", "Mo-Su 11:00-23:00", "https://shakeshack.com", 1, 78,
         ["Burgers and shakes near the hotel", "Fast when the kids are tired", "Open late"]),
        ("Fresh Kitchen Brickell", "restaurant", 25.7640, -80.1935, "1250 S Miami Ave, Miami", "Mo-Su 10:30-21:00", "https://eatfreshkitchen.com", 1, 74,
         ["Build-your-own bowls", "Gluten-free and vegetarian options", "Counter service"]),
        ("Joe's Stone Crab", "restaurant", 25.7686, -80.1350, "11 Washington Ave, Miami Beach", "Mo-Su 11:30-22:00", "https://joesstonecrab.com", 4, 55,
         ["Famous stone crabs", "Kids' menu", "Above the budget per meal"]),
    ]

    static let parks: [Spot] = [
        ("Frost Science Aquarium", "museum", 25.7853, -80.1885, "1101 Biscayne Blvd, Miami", "Mo-Su 10:00-18:00", "https://www.frostscience.org", 2, 91,
         ["Sharks and touch tanks for toddlers", "All indoors: good on hot days", "Book ahead on weekends"]),
        ("Margaret Pace Park", "park", 25.7909, -80.1866, "1745 N Bayshore Dr, Miami", "Mo-Su 06:00-23:00", "https://www.miamigov.com", nil, 86,
         ["Shaded playground on the bay", "Free", "Easy for a stroller"]),
        ("Jungle Island", "attraction", 25.7848, -80.1735, "1111 Parrot Jungle Trail, Miami", "Mo-Su 10:00-17:00", "https://www.jungleisland.com", 3, 79,
         ["Animals up close", "Shows timed around nap time", "Ticket prices add up for four"]),
        ("South Pointe Park", "park", 25.7651, -80.1340, "1 Washington Ave, Miami Beach", "Mo-Su 06:00-22:00", "https://www.miamibeachfl.gov", nil, 75,
         ["Splash pad and playground", "Beach and pier next to it", "Parking fills up early"]),
        ("Miami Children's Museum", "museum", 25.7849, -80.1726, "980 MacArthur Cswy, Miami", "Mo-Su 10:00-17:00", "https://www.miamichildrensmuseum.org", 2, 73,
         ["Hands-on play for small kids", "Indoor, air-conditioned", "Already an idea on day 5"]),
    ]

    static func places(for kind: GoalKind, goal: Int, prefs: GoalPrefs, nextId: () -> Int) -> [GoalPlace] {
        let spots = kind == .shopping ? outlets : kind == .food ? restaurants : parks
        return spots.enumerated().map { i, s in
            GoalPlace(id: nextId(), goalId: goal, name: s.name, category: s.category, brand: nil, lat: s.lat, lng: s.lng, address: s.address, hours: s.hours, website: s.site,
                      distanceKm: km(s.lat, s.lng), priceLevel: s.price, fit: s.fit, reasons: s.reasons, rank: i + 1, itemId: nil, dismissed: false)
        }
    }

    static func suggestions(for kind: GoalKind, goal: Int, nextId: () -> Int) -> [ShopItem] {
        guard kind == .shopping else { return [] }
        func s(_ title: String, _ store: String, _ price: Double, _ qty: Int, _ kg: Double, _ why: String) -> ShopItem {
            ShopItem(id: nextId(), title: title, url: nil, store: store, price: price, currency: "USD", qty: qty, who: nil, notes: nil, bought: false,
                     goalId: goal, ai: .pending, aiWhy: why, weightKg: kg)
        }
        return [s("Carter's bodysuits, 5-pack", "Dolphin Mall", 22, 2, 0.4, "Baby clothes are about half the price at the Carter's outlet"),
                s("Nike Revolution 7 (kids)", "Sawgrass Mills", 45, 2, 0.6, "Kids' sneakers on your list; the Nike Factory Store has two sizes up"),
                s("AirPods Pro 2", "Aventura Mall", 199, 1, 0.1, "Electronics on your list, and much cheaper than in Brazil"),
                s("Levi's 501 jeans", "Dolphin Mall", 39, 2, 0.7, "Outlet price, often 2 for 1")]
    }

    static func taskSuggestions(for kind: GoalKind, goal: Int, nextId: () -> Int) -> [TripTask] {
        func t(_ title: String, _ why: String) -> TripTask {
            TripTask(id: nextId(), list: .todo, title: title, done: false, goalId: goal, ai: .pending, aiWhy: why)
        }
        switch kind {
        case .shopping: return [t("Add an extra 23 kg bag with the airline", "You planned one extra bag; it's cheaper online than at the airport"),
                                t("Get the Dolphin Mall coupon book", "Free at the guest services desk: extra discounts at the outlets")]
        case .food: return [t("Book a table at Versailles for Saturday lunch", "It fills up at weekends; booking skips the queue")]
        default: return []
        }
    }

    /// The demo trip's ready Shopping goal: ranked outlets, one accepted item, and suggestions waiting for a decision.
    static func addConcierge(_ t: inout TripFull) {
        let id = 300
        var n = 3000
        let next = { () -> Int in n += 1; return n }
        let prefs = GoalPrefs(budgetBrl: 6000, radiusKm: 40, kidFriendly: true, types: ["mall", "department_store", "electronics"], stores: ["Nike", "Carter's", "Apple"],
                              mustHaves: "Baby clothes, kids' sneakers, AirPods", bags: 1)
        let goal = Goal(id: id, tripId: t.trip.id, kind: .shopping, title: "Shopping",
                        prompt: "Baby clothes, sneakers and electronics at the outlets, at good prices", prefs: prefs, lang: "en", status: .ready,
                        origin: hotel, note: note(.shopping), rankedBy: "ai", searchedAt: "2026-12-14", totals: GoalTotals(),
                        guidance: guidance, attribution: "© OpenStreetMap contributors", places: places(for: .shopping, goal: id, prefs: prefs, nextId: next))
        t.goals = [goal]
        t.shopLists = [ShopList(id: 80, tripId: t.trip.id, name: "Grandma's list", sort: 1)]
        t.shopping = (t.shopping ?? []) + [
            ShopItem(id: 63, title: "Nike Air Max (kids)", url: nil, store: "Dolphin Mall", price: 80, currency: "USD", qty: 2, who: "Theo", notes: nil, bought: false,
                     goalId: id, ai: .accepted, aiWhy: "Kids' sneakers on your list, at the Nike Factory Store", weightKg: 0.8),
            ShopItem(id: 64, title: "Coach bag", url: nil, store: "Sawgrass Mills", price: 150, currency: "USD", qty: 1, who: "Rosa", notes: nil, bought: false, listId: 80, weightKg: 0.7),
        ] + suggestions(for: .shopping, goal: id, nextId: next)
        t.tasks += taskSuggestions(for: .shopping, goal: id, nextId: next)
        DemoService.retotal(&t)
    }
}
