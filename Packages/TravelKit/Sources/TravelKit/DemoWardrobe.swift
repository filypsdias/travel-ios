import Foundation

/// The demo's wardrobe, kept in memory: a few pieces without photos, and outfits made by simple rules from the trip's
/// plans and made-up weather.
struct DemoWardrobe: Sendable {
    var items: [WardrobeItem] = [
        WardrobeItem(id: 801, tripId: 1, name: "Blue linen shirt", person: "Alex", category: "top", keep: true),
        WardrobeItem(id: 802, tripId: 1, name: "Beige shorts", person: "Alex", category: "bottom", keep: true),
        WardrobeItem(id: 803, tripId: 1, name: "Dinosaur T-shirt", person: "Theo", category: "top", keep: false),
        WardrobeItem(id: 804, tripId: 1, name: "Yellow sundress", person: "Lia", category: "dress", keep: false),
        WardrobeItem(id: 805, tripId: 1, name: "Sun hat", person: "", category: "accessory", keep: true),
        WardrobeItem(id: 806, tripId: 1, name: "Light rain jacket", person: "", category: "layer", keep: true),
    ]
    var photos: [Int: Data] = [:]
    /// Outfits by trip.
    var plans: [Int: [OutfitPlan]] = [:]
    /// How often "Try another outfit" was tapped, by plan and day.
    var variants: [String: Int] = [:]
    /// The packing items each plan added last.
    var added: [Int: [Int]] = [:]

    /// Miami in spring: warm, with a wet afternoon now and then.
    static func weather(_ n: Int) -> OutfitDay.Weather {
        n % 4 == 2 ? .init(highC: 27, lowC: 22, condition: "rain", precipPct: 70) : .init(highC: Double(28 + n % 3), lowC: Double(21 + n % 3), condition: "clear", precipPct: 10)
    }

    static func outfit(_ clothes: [WardrobeItem], wet: Bool, pool: Bool, variant: Int) -> [OutfitPiece] {
        func own(_ k: ClothesKind) -> OutfitPiece? { clothes.first { $0.kind == k }.map { OutfitPiece(name: $0.name, id: $0.id, kind: k.rawValue) } }
        var out: [OutfitPiece] = []
        if variant % 2 == 0, let dress = own(.dress) { out.append(dress) } else {
            out.append((variant % 2 == 0 ? own(.top) : nil) ?? OutfitPiece(name: "T-shirt", kind: "top"))
            out.append((variant % 2 == 0 ? own(.bottom) : nil) ?? OutfitPiece(name: variant % 2 == 0 ? "Shorts" : "Light trousers", kind: "bottom"))
        }
        if pool { out.append(own(.swim) ?? OutfitPiece(name: "Swimwear", kind: "swim")) }
        out.append(wet ? own(.layer) ?? OutfitPiece(name: "Rain jacket", kind: "layer") : own(.accessory) ?? OutfitPiece(name: "Sun hat", kind: "accessory"))
        out.append(own(.shoes) ?? OutfitPiece(name: variant % 2 == 0 ? "Comfortable shoes" : "Sandals", kind: "shoes"))
        return out
    }

    static func why(wet: Bool) -> String { wet ? "Showers are likely: take a rain jacket." : "Light clothes for the heat." }

    /// Enough of the everyday clothes for the days between washes, one of the rest.
    static func packing(_ days: [OutfitDay], laundry: Int) -> [OutfitPack] {
        let n = Swift.max(1, Swift.min(days.count, laundry)) + 1
        var seen = Set<String>(), out: [OutfitPack] = []
        for p in days.flatMap(\.items) where seen.insert(p.name).inserted {
            let daily = p.id == nil && (p.kind == "top" || p.kind == "bottom")
            out.append(OutfitPack(name: p.name, qty: daily ? n : p.kind == "swim" ? 2 : 1, id: p.id))
        }
        return out + [OutfitPack(name: "Underwear and socks", qty: n), OutfitPack(name: "Pyjamas", qty: 2)]
    }
}

public extension DemoService {
    static let noClothes = APIError(status: 404, message: "Not found")

    func wardrobe(trip: Int) async throws -> Wardrobe {
        Wardrobe(items: DemoStrings.apply(closet.items), max: 60, keepDays: 30, allowed: plans?.plan(trip: trip).covered ?? true,
                 plans: (closet.plans[trip] ?? []).map { shown($0, trip: trip) })
    }

    private func photoData(_ body: Body) -> Data? {
        body["image"]?.string.flatMap { $0.split(separator: ",").last }.flatMap { Data(base64Encoded: String($0)) }
    }
    private func apply(_ body: Body, to item: inout WardrobeItem) {
        if let v = body["name"]?.string { item.name = v }
        if let v = body["person"]?.string { item.person = v }
        if let v = body["category"]?.string { item.category = v }
        if case .bool(let v)? = body["keep"] { item.keep = v }
        if let photo = photoData(body) {
            closet.photos[item.id] = photo
            item.photo = "/wardrobe/\(item.id)/photo?v=\(newId())"; item.aiState = nil; item.details = nil
        }
        if case .bool(let v)? = body["use_ai"] {
            item.useAi = v
            item.aiState = v && item.photo != nil ? (item.aiState ?? "waiting") : nil
        }
    }

    func addClothes(trip: Int, _ body: Body) async throws -> WardrobeItem {
        var item = WardrobeItem(id: newId(), tripId: trip, name: "", person: "", category: "top", keep: false)
        apply(body, to: &item)
        closet.items.append(item)
        return item
    }
    func updateClothes(_ id: Int, _ body: Body) async throws -> WardrobeItem {
        guard let i = closet.items.firstIndex(where: { $0.id == id }) else { throw Self.noClothes }
        var item = closet.items[i]
        apply(body, to: &item)
        closet.items[i] = item
        return item
    }
    func removeClothes(_ id: Int) async throws { closet.items.removeAll { $0.id == id }; closet.photos[id] = nil }
    func clearWardrobe() async throws { closet.items = []; closet.photos = [:]; closet.plans = [:]; closet.added = [:] }

    /// Pretends to look: nothing leaves the phone in the demo.
    func readClothes(_ id: Int) async throws -> WardrobeItem {
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        guard let i = closet.items.firstIndex(where: { $0.id == id }) else { throw Self.noClothes }
        closet.items[i].aiState = "read"
        closet.items[i].details = .init(name: closet.items[i].name, category: closet.items[i].category, warmth: "light", rainproof: false)
        return closet.items[i]
    }
    func clothesPhoto(_ path: String) async throws -> Data {
        guard let id = path.split(separator: "/").dropFirst().first.flatMap({ Int($0) }), let d = closet.photos[id] else { throw Self.noClothes }
        return d
    }

    func planOutfits(trip: Int, _ body: Body) async throws -> OutfitPlan {
        if let p = plans?.plan(trip: trip), !p.covered {
            // As LiveService does for a 402: offer the plans, then make them if one was bought.
            let need = PlanNeed(code: "plan_required", feature: "wardrobe", tripId: trip)
            guard let offer = PlanGate.shared.ask, await offer(need) else { throw APIError(status: 402, message: PlanNeed.words(need) ?? "Plan needed", reason: need.code, plan: need) }
        }
        try? await Task.sleep(nanoseconds: 1_100_000_000)
        let t = withTrip(trip) { $0 }
        guard let who = t.travellers.first(where: { $0.id == body["traveller_id"]?.number.map(Int.init) }) else { throw Self.noClothes }
        let dates = Fmt.days(from: t.trip.startDate, to: t.trip.endDate)
        guard !dates.isEmpty else { throw APIError(status: 400, message: "Add the trip's dates first.", reason: "no_dates") }
        let activities = (body["activities"]?.array ?? []).compactMap(\.string)
        let clothes = body["use_wardrobe"] == .bool(true) ? closet.items.filter { $0.fits(who.name) } : []
        let days = dates.enumerated().map { n, date in
            let wet = DemoWardrobe.weather(n).condition == "rain"
            let plan = t.items.first { $0.startDate == date && $0.kind == .activity && $0.status != .idea }?.title
            return OutfitDay(date: date, title: plan ?? (n == 0 || n == dates.count - 1 ? "Travel day" : "Easy day"), why: DemoWardrobe.why(wet: wet),
                             items: DemoWardrobe.outfit(clothes, wet: wet, pool: activities.contains("pool") && n % 3 == 1, variant: 0), weather: DemoWardrobe.weather(n))
        }
        let laundry = Int(body["laundry_days"]?.number ?? 5)
        let old = closet.plans[trip]?.first { $0.travellerId == who.id }
        let plan = OutfitPlan(id: old?.id ?? newId(), travellerId: who.id, traveller: who.name, age: who.age, source: body["ai"] == .bool(false) ? "rules" : "ai",
                              activities: activities, laundryDays: laundry, useWardrobe: !clothes.isEmpty, days: days, pack: DemoWardrobe.packing(days, laundry: laundry))
        closet.plans[trip] = (closet.plans[trip] ?? []).filter { $0.travellerId != who.id } + [plan]
        return shown(plan, trip: trip)
    }

    func anotherOutfit(trip: Int, plan: Int, date: String) async throws -> OutfitPlan {
        try? await Task.sleep(nanoseconds: 700_000_000)
        guard let i = closet.plans[trip]?.firstIndex(where: { $0.id == plan }), var p = closet.plans[trip]?[i], let d = p.days.firstIndex(where: { $0.date == date }) else { throw Self.noClothes }
        let key = "\(plan)-\(date)", n = (closet.variants[key] ?? 0) + 1
        closet.variants[key] = n
        let clothes = p.useWardrobe == true ? closet.items.filter { $0.fits(p.traveller) } : []
        p.days[d].items = DemoWardrobe.outfit(clothes, wet: p.days[d].weather?.condition == "rain", pool: p.days[d].items.contains { $0.kind == "swim" }, variant: n)
        p.pack = DemoWardrobe.packing(p.days, laundry: p.laundryDays ?? 5)
        closet.plans[trip]?[i] = p
        return shown(p, trip: trip)
    }

    func packOutfits(trip: Int, plan: Int, items: [Int]) async throws -> OutfitPacked {
        guard let p = closet.plans[trip]?.first(where: { $0.id == plan }) else { throw Self.noClothes }
        let now = shown(p, trip: trip)
        let picks = now.pack.indices.filter { items.contains($0) && !now.pack[$0].onList }
        let new = picks.map { TripTask(id: newId(), list: .packing, title: "\(now.pack[$0].name)\(now.pack[$0].qty > 1 ? " ×\(now.pack[$0].qty)" : "") · \(p.traveller)", done: false, category: DemoData.packCategory(now.pack[$0].name)) }
        let tasks = withTrip(trip) { t in t.tasks += new; Self.retotal(&t); return t.tasks.filter { $0.ai != .dismissed } }
        closet.added[plan] = new.map(\.id)
        return OutfitPacked(added: new.count, plan: shown(p, trip: trip), tasks: DemoStrings.apply(tasks))
    }

    func unpackOutfits(trip: Int, plan: Int) async throws -> OutfitPacked {
        guard let p = closet.plans[trip]?.first(where: { $0.id == plan }) else { throw Self.noClothes }
        let ids = Set(closet.added[plan] ?? [])
        closet.added[plan] = nil
        let (tasks, removed) = withTrip(trip) { t in
            let before = t.tasks.count
            t.tasks.removeAll { ids.contains($0.id) && !$0.done }
            Self.retotal(&t)
            return (t.tasks.filter { $0.ai != .dismissed }, before - t.tasks.count)
        }
        return OutfitPacked(removed: removed, plan: shown(p, trip: trip), tasks: DemoStrings.apply(tasks))
    }

    func setTravellerAge(_ id: Int, age: Int?) async throws -> [Traveller] {
        if let i = full.travellers.firstIndex(where: { $0.id == id }) { full.travellers[i].age = age }
        return full.travellers
    }

    /// Which of its pieces are on the packing list now.
    private func shown(_ plan: OutfitPlan, trip: Int) -> OutfitPlan {
        var p = plan
        let tasks = withTrip(trip) { $0.tasks.filter { $0.list == .packing && $0.counts } }
        for i in p.pack.indices {
            let base = p.pack[i].name + (p.pack[i].qty > 1 ? " ×\(p.pack[i].qty)" : "")
            let on = tasks.first { $0.title == base || $0.title == "\(base) · \(p.traveller)" }
            p.pack[i].onList = on != nil; p.pack[i].packed = on?.done ?? false
        }
        let ids = Set(closet.added[plan.id] ?? [])
        p.added = tasks.filter { ids.contains($0.id) && !$0.done }.count
        return DemoStrings.apply(p)
    }
}
