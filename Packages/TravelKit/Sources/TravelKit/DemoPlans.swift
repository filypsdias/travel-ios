import Foundation

/// Plans in the demo: made-up allowances, and purchases kept in memory. The simulator buys with the StoreKit test file
/// (Tripola.storekit): no account, no money. Nothing is verified here; the real server checks every purchase (src/apple-store.mjs).
struct DemoPlans {
    var purchases: [Purchase] = []
    private var intents: [UUID: (product: String, trip: Int?)] = [:]
    static let apple = [PlanID.tripPass: "com.filypsdias.tripola.trippass", PlanID.annual: "com.filypsdias.tripola.annual", PlanID.priceWatch: "com.filypsdias.tripola.pricewatch.monthly"]
    static let photos = 5 << 30

    func covering(trip: Int) -> Purchase? { purchases.first { $0.product == PlanID.annual || ($0.product == PlanID.tripPass && $0.tripId == trip) } }

    func plan(trip: Int) -> TripPlan {
        guard let p = covering(trip: trip) else {
            return TripPlan(covered: false, features: .init(all: false), ownAi: false, ai: AIAllowance(source: "free", used: 10, limit: 10, left: 0),
                            imports: .init(used: 0, limit: 1), photos: .init(usedBytes: 48 << 20, limitBytes: 200 << 20))
        }
        let limit = p.product == PlanID.annual ? 300 : 500
        return TripPlan(covered: true, via: p.product, until: p.until, features: .init(all: true), ownAi: false,
                        ai: AIAllowance(source: p.product, used: 12, limit: limit, left: limit - 12), photos: .init(usedBytes: 48 << 20, limitBytes: Self.photos))
    }

    func aiNeed(trip: Int) -> PlanNeed? {
        let ai = plan(trip: trip).ai
        return ai.left > 0 ? nil : PlanNeed(code: "plan_limit", feature: "ai", tripId: trip, limit: ai.limit, left: 0, needs: 1, source: ai.source)
    }

    var billing: Billing {
        let annual = purchases.first { $0.product == PlanID.annual }
        return Billing(enabled: true, live: false, products: [
            PlanProduct(id: PlanID.tripPass, available: true, appleProductId: Self.apple[PlanID.tripPass], ai: 500, photoBytes: Self.photos, graceDays: 7),
            PlanProduct(id: PlanID.annual, available: true, interval: "year", appleProductId: Self.apple[PlanID.annual], ai: 300, photoBytes: Self.photos),
            PlanProduct(id: PlanID.priceWatch, available: true, interval: "month", appleProductId: Self.apple[PlanID.priceWatch]),
        ], annual: annual, ownAi: false,
           ai: annual == nil ? AIAllowance(source: "free", used: 10, limit: 10, left: 0) : AIAllowance(source: PlanID.annual, used: 12, limit: 300, left: 288), purchases: purchases)
    }

    static let renewals = [PlanID.annual: "2028-01-01T00:00:00Z", PlanID.priceWatch: "2027-02-01T00:00:00Z"]

    func quote(product: String, trip: Int?, tripEnds: String?) -> PlanQuote {
        if product == PlanID.tripPass, let trip, let p = covering(trip: trip) {
            return PlanQuote(product: product, blocked: .init(code: "already_covered", until: p.until, mine: true))
        }
        if let p = purchases.first(where: { $0.product == product && product != PlanID.tripPass }) {
            return PlanQuote(product: product, blocked: .init(code: "already_active", until: p.until, renews: p.renews))
        }
        return PlanQuote(product: product, until: product == PlanID.tripPass ? tripEnds : nil, renewsAt: Self.renewals[product])
    }

    mutating func intent(product: String, trip: Int?) -> UUID {
        let id = UUID()
        intents[id] = (product, trip)
        return id
    }

    /// A Trip Pass bought without a trip goes on one: that trip is covered, and the pass is used.
    mutating func use(_ id: Int, on trip: Trip) throws -> Billing {
        guard let i = purchases.firstIndex(where: { $0.id == id && $0.unused == true }) else { throw APIError(status: 404, message: "Not found") }
        purchases[i].tripId = trip.id; purchases[i].tripTitle = trip.title; purchases[i].unused = false
        purchases[i].until = trip.endDate.map { $0 + "T23:59:59Z" }
        return billing
    }

    /// Reads the purchase without checking it, and unlocks what its token was made for.
    mutating func take(_ jws: String, id: Int, title: String, tripEnds: String?) throws -> Billing {
        struct Payload: Decodable { var productId: String; var appAccountToken: UUID? }
        let parts = jws.split(separator: ".")
        var b64 = parts.count == 3 ? parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/") : ""
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64), let p = try? JSONDecoder().decode(Payload.self, from: data),
              let product = Self.apple.first(where: { $0.value == p.productId })?.key else { throw APIError(status: 400, message: "Bad receipt", reason: "bad_receipt") }
        let trip = p.appAccountToken.flatMap { intents[$0] }?.trip
        if !purchases.contains(where: { $0.product == product && $0.tripId == trip }) {
            purchases.append(Purchase(id: id, product: product, provider: "apple", test: true, tripId: trip, tripTitle: trip == nil ? nil : title, status: "active",
                                      until: Self.renewals[product] ?? tripEnds, renews: product != PlanID.tripPass, unused: product == PlanID.tripPass && trip == nil))
        }
        return billing
    }
}

public extension DemoService {
    func billing() async throws -> Billing { plans?.billing ?? Billing(enabled: false) }
    func billingQuote(product: String, trip: Int?) async throws -> PlanQuote? {
        plans?.quote(product: product, trip: trip, tripEnds: full.trip.endDate.map { $0 + "T23:59:59Z" })
    }
    func usePass(_ purchase: Int, trip: Int) async throws -> Billing {
        guard plans != nil else { throw APIError(status: 403, message: "Plans aren't available yet.", reason: "feature_off") }
        return try plans!.use(purchase, on: withTrip(trip) { $0.trip })
    }
    func appleIntent(product: String, trip: Int?, environment: String) async throws -> UUID {
        guard plans != nil else { throw APIError(status: 403, message: "Plans aren't available yet.", reason: "feature_off") }
        return plans!.intent(product: product, trip: trip)
    }
    func applePurchase(transaction: String, renewal: String?) async throws -> Billing {
        guard plans != nil else { throw APIError(status: 403, message: "Plans aren't available yet.", reason: "feature_off") }
        return try plans!.take(transaction, id: newId(), title: full.trip.title, tripEnds: full.trip.endDate.map { $0 + "T23:59:59Z" })
    }
}
