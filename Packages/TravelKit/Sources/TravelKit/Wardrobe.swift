import Foundation

/// The trip wardrobe: a person's own clothes, with or without photos, and an outfit for each day of a trip made from
/// them, the weather and the plans. Private to that person; nobody else on the trip sees it.
public enum ClothesKind: String, Sendable, CaseIterable, Codable { case top, bottom, layer, dress, shoes, swim, accessory }

public struct WardrobeItem: Codable, Sendable, Hashable, Identifiable {
    /// What the AI noted about a photo, when it was asked to look.
    public struct Details: Codable, Sendable, Hashable {
        public var name: String?, category: String?, colour: String?
        /// light, medium or warm.
        public var warmth: String?
        public var rainproof: Bool?
        public init(name: String? = nil, category: String? = nil, colour: String? = nil, warmth: String? = nil, rainproof: Bool? = nil) {
            self.name = name; self.category = category; self.colour = colour; self.warmth = warmth; self.rainproof = rainproof
        }
    }
    public var id: Int
    public var tripId: Int?
    public var name: String
    /// Whose it is, as typed or picked; empty for anyone.
    public var person: String?
    public var category: String
    /// Kept for the next trips instead of being deleted after this one.
    public var keep: Bool?
    /// The person let the AI look at this photo.
    public var useAi: Bool?
    /// nil, or waiting, read, failed, private (the photo showed a face or a document and was deleted).
    public var aiState: String?
    public var details: Details?
    /// Where the server serves the photo, to this person only.
    public var photo: String?

    public init(id: Int, tripId: Int? = nil, name: String, person: String? = nil, category: String, keep: Bool? = nil, useAi: Bool? = nil,
                aiState: String? = nil, details: Details? = nil, photo: String? = nil) {
        self.id = id; self.tripId = tripId; self.name = name; self.person = person; self.category = category; self.keep = keep
        self.useAi = useAi; self.aiState = aiState; self.details = details; self.photo = photo
    }
    public var kind: ClothesKind { ClothesKind(rawValue: category) ?? .accessory }
    /// Waiting for the AI, or it couldn't use the photo: opening it shows that first.
    public var needsReading: Bool { ["waiting", "failed", "private"].contains(aiState) }

    /// Someone's own piece, or one for anyone.
    public func fits(_ traveller: String) -> Bool {
        func fold(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let p = fold(person ?? "")
        return p.isEmpty || p == fold(traveller)
    }
}

public struct OutfitPiece: Codable, Sendable, Hashable {
    public var name: String
    /// The person's own piece, when it is one.
    public var id: Int?
    public var kind: String?
    public init(name: String, id: Int? = nil, kind: String? = nil) { self.name = name; self.id = id; self.kind = kind }
}

public struct OutfitDay: Codable, Sendable, Hashable, Identifiable {
    public struct Weather: Codable, Sendable, Hashable {
        public var highC: Double?, lowC: Double?
        public var condition: String?
        public var precipPct: Double?
        public init(highC: Double?, lowC: Double?, condition: String? = nil, precipPct: Double? = nil) {
            self.highC = highC; self.lowC = lowC; self.condition = condition; self.precipPct = precipPct
        }
    }
    public var date: String
    public var title: String
    public var why: String
    public var items: [OutfitPiece]
    /// nil while there's no forecast for the day.
    public var weather: Weather?
    public var id: String { date }
    public init(date: String, title: String, why: String, items: [OutfitPiece], weather: Weather? = nil) {
        self.date = date; self.title = title; self.why = why; self.items = items; self.weather = weather
    }
    /// "24–30°", when both are known.
    public var degrees: String? {
        guard let lo = weather?.lowC, let hi = weather?.highC else { return nil }
        return "\(Int(lo.rounded()))–\(Int(hi.rounded()))°"
    }
}

public struct OutfitPack: Codable, Sendable, Hashable {
    public var name: String
    public var qty: Int
    public var id: Int?
    /// Already on the trip's packing list.
    public var onList: Bool
    public var packed: Bool
    public init(name: String, qty: Int, id: Int? = nil, onList: Bool = false, packed: Bool = false) {
        self.name = name; self.qty = qty; self.id = id; self.onList = onList; self.packed = packed
    }
}

/// One traveller's outfits for a trip, and what to pack for them.
public struct OutfitPlan: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var travellerId: Int
    public var traveller: String
    public var age: Int?
    /// ai, or rules when it was made without AI.
    public var source: String
    public var activities: [String]?
    public var laundryDays: Int?
    public var useWardrobe: Bool?
    public var days: [OutfitDay]
    public var pack: [OutfitPack]
    /// How many of its last additions to the packing list can still be undone.
    public var added: Int?
    /// The trip's dates changed since it was made.
    public var stale: Bool?

    public init(id: Int, travellerId: Int, traveller: String, age: Int? = nil, source: String, activities: [String]? = nil, laundryDays: Int? = nil,
                useWardrobe: Bool? = nil, days: [OutfitDay], pack: [OutfitPack], added: Int? = nil, stale: Bool? = nil) {
        self.id = id; self.travellerId = travellerId; self.traveller = traveller; self.age = age; self.source = source; self.activities = activities
        self.laundryDays = laundryDays; self.useWardrobe = useWardrobe; self.days = days; self.pack = pack; self.added = added; self.stale = stale
    }
    /// Positions in `pack` that aren't on the list yet: what can be ticked and sent.
    public var toPack: [Int] { pack.indices.filter { !pack[$0].onList } }
}

/// `GET /api/trips/:id/wardrobe`: the person's clothes and outfits, and whether their plan makes outfits.
public struct Wardrobe: Codable, Sendable, Hashable {
    public static let activities = ["walk", "park", "pool", "dinner", "hike", "snow"]
    public static let nameLimit = 60, laundry = 1...14

    public var items: [WardrobeItem]
    public var max: Int?
    /// Days after the trip when a photo that isn't kept is deleted.
    public var keepDays: Int
    public var allowed: Bool
    public var plans: [OutfitPlan]
    public init(items: [WardrobeItem], max: Int? = nil, keepDays: Int = 30, allowed: Bool, plans: [OutfitPlan] = []) {
        self.items = items; self.max = max; self.keepDays = keepDays; self.allowed = allowed; self.plans = plans
    }
    public func fitting(_ traveller: String) -> [WardrobeItem] { items.filter { $0.fits(traveller) } }
    /// The first traveller who has no outfits yet, else the first one.
    public func next(_ travellers: [Traveller]) -> Traveller? {
        travellers.first { t in !plans.contains { $0.travellerId == t.id } } ?? travellers.first
    }
    /// The new version of a traveller's outfits in place of the earlier one.
    public mutating func put(_ plan: OutfitPlan) {
        if let i = plans.firstIndex(where: { $0.travellerId == plan.travellerId }) { plans[i] = plan } else { plans.append(plan) }
    }
}

/// The packing list after adding a plan's clothes to it, or taking them off again.
public struct OutfitPacked: Codable, Sendable, Hashable {
    public var added: Int?
    public var removed: Int?
    public var plan: OutfitPlan
    public var tasks: [TripTask]
    public init(added: Int? = nil, removed: Int? = nil, plan: OutfitPlan, tasks: [TripTask]) { self.added = added; self.removed = removed; self.plan = plan; self.tasks = tasks }
}

public extension TravelService {
    // Test fakes have no wardrobe.
    func wardrobe(trip: Int) async throws -> Wardrobe { throw APIError(status: 404, message: "Not found") }
    func addClothes(trip: Int, _ body: Body) async throws -> WardrobeItem { throw APIError(status: 404, message: "Not found") }
    func updateClothes(_ id: Int, _ body: Body) async throws -> WardrobeItem { throw APIError(status: 404, message: "Not found") }
    func removeClothes(_ id: Int) async throws { throw APIError(status: 404, message: "Not found") }
    func clearWardrobe() async throws { throw APIError(status: 404, message: "Not found") }
    func readClothes(_ id: Int) async throws -> WardrobeItem { throw APIError(status: 404, message: "Not found") }
    func clothesPhoto(_ path: String) async throws -> Data { throw APIError(status: 404, message: "Not found") }
    func planOutfits(trip: Int, _ body: Body) async throws -> OutfitPlan { throw APIError(status: 404, message: "Not found") }
    func anotherOutfit(trip: Int, plan: Int, date: String) async throws -> OutfitPlan { throw APIError(status: 404, message: "Not found") }
    func packOutfits(trip: Int, plan: Int, items: [Int]) async throws -> OutfitPacked { throw APIError(status: 404, message: "Not found") }
    func unpackOutfits(trip: Int, plan: Int) async throws -> OutfitPacked { throw APIError(status: 404, message: "Not found") }
    func setTravellerAge(_ id: Int, age: Int?) async throws -> [Traveller] { throw APIError(status: 404, message: "Not found") }
}

// Never through the offline cache: these are private, and removing them must leave no copy on the phone.
extension LiveService {
    struct Clothes: Decodable { var item: WardrobeItem }
    struct Outfits: Decodable { var plan: OutfitPlan }

    public func wardrobe(trip: Int) async throws -> Wardrobe { try await write("GET", "/api/trips/\(trip)/wardrobe", nil, as: Wardrobe.self) }
    public func addClothes(trip: Int, _ body: Body) async throws -> WardrobeItem { try await write("POST", "/api/trips/\(trip)/wardrobe", body, as: Clothes.self).item }
    public func updateClothes(_ id: Int, _ body: Body) async throws -> WardrobeItem { try await write("PATCH", "/api/wardrobe/\(id)", body, as: Clothes.self).item }
    public func removeClothes(_ id: Int) async throws { try await write("DELETE", "/api/wardrobe/\(id)", nil) }
    public func clearWardrobe() async throws { try await write("DELETE", "/api/wardrobe", nil) }
    public func readClothes(_ id: Int) async throws -> WardrobeItem { try await write("POST", "/api/wardrobe/\(id)/read", as: Clothes.self).item }
    public func clothesPhoto(_ path: String) async throws -> Data { try await raw(request("GET", path)) }
    public func planOutfits(trip: Int, _ body: Body) async throws -> OutfitPlan { try await write("POST", "/api/trips/\(trip)/outfits", body, as: Outfits.self).plan }
    public func anotherOutfit(trip: Int, plan: Int, date: String) async throws -> OutfitPlan {
        try await write("POST", "/api/trips/\(trip)/outfits/\(plan)/another", ["date": .string(date)], as: Outfits.self).plan
    }
    public func packOutfits(trip: Int, plan: Int, items: [Int]) async throws -> OutfitPacked {
        try await write("POST", "/api/trips/\(trip)/outfits/\(plan)/pack", ["items": .array(items.map { .number(Double($0)) })], as: OutfitPacked.self)
    }
    public func unpackOutfits(trip: Int, plan: Int) async throws -> OutfitPacked { try await write("POST", "/api/trips/\(trip)/outfits/\(plan)/unpack", as: OutfitPacked.self) }
    public func setTravellerAge(_ id: Int, age: Int?) async throws -> [Traveller] {
        try await write("PATCH", "/api/travellers/\(id)", ["age": .num(age.map(Double.init))], as: Travellers.self).travellers
    }
}
