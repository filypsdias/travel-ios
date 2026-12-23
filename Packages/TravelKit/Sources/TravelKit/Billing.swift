import Foundation

// Plans: what an account or a trip has paid for, and what's left of its allowances (server src/billing.mjs, src/plans.mjs).
// A plan bought on the web or on the iPhone counts in both places, because only the server keeps it: this app hands over
// what the App Store signed and reads back what it unlocks. Prices and limits come from the server and the App Store.
// While the server's `payments` switch is off, `Me.payments` is false, `TripFull.plan` is nil, and the app shows none of it.

/// What the server sells. Its own ids; the App Store's are in `PlanProduct.appleProductId`.
public enum PlanID {
    public static let tripPass = "trip_pass", annual = "annual", priceWatch = "price_watch"
}

/// How many AI requests an allowance has, and how many are used.
public struct AIAllowance: Codable, Sendable, Hashable {
    /// free, trip_pass or annual.
    public var source: String
    public var used: Int
    public var limit: Int
    public var left: Int
    /// When a monthly allowance starts again.
    public var resetsAt: String?
    public init(source: String, used: Int, limit: Int, left: Int, resetsAt: String? = nil) {
        self.source = source; self.used = used; self.limit = limit; self.left = left; self.resetsAt = resetsAt
    }
}

/// One trip's plan, for the person looking at it (`plan` in GET /api/trips/:id).
public struct TripPlan: Codable, Sendable, Hashable {
    public struct Features: Codable, Sendable, Hashable {
        public var `import`: Bool?, offline: Bool?, liveFlights: Bool?, passes: Bool?, reminders: Bool?, templates: Bool?, review: Bool?, wardrobe: Bool?
        public init(all on: Bool) { `import` = on; offline = on; liveFlights = on; passes = on; reminders = on; templates = on; review = on; wardrobe = on }
    }
    public struct Imports: Codable, Sendable, Hashable {
        public var used: Int, limit: Int
        public init(used: Int, limit: Int) { self.used = used; self.limit = limit }
    }
    public struct Photos: Codable, Sendable, Hashable {
        public var usedBytes: Int, limitBytes: Int
        public init(usedBytes: Int, limitBytes: Int) { self.usedBytes = usedBytes; self.limitBytes = limitBytes }
    }
    /// Someone's Trip Pass or the owner's Annual plan unlocks this trip for everyone on it.
    public var covered: Bool
    /// trip_pass or annual.
    public var via: String?
    public var until: String?
    public var features: Features
    public var ownAi: Bool?
    public var ai: AIAllowance
    /// Free booking imports; nil on a paid trip, where they count as AI requests.
    public var imports: Imports?
    public var photos: Photos
    public init(covered: Bool, via: String? = nil, until: String? = nil, features: Features, ownAi: Bool? = nil, ai: AIAllowance, imports: Imports? = nil, photos: Photos) {
        self.covered = covered; self.via = via; self.until = until; self.features = features; self.ownAi = ownAi; self.ai = ai; self.imports = imports; self.photos = photos
    }
}

/// A plan the server sells. The price shown and charged on the iPhone is the App Store's, never `amountMinor`.
public struct PlanProduct: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    /// Price Watch is false until the tracker exists.
    public var available: Bool
    public var interval: String?
    public var amountMinor: Int?
    public var currency: String?
    public var appleProductId: String?
    public var ai: Int?
    public var photoBytes: Int?
    /// Days a Trip Pass keeps working after the trip ends.
    public var graceDays: Int?
    public init(id: String, available: Bool, interval: String? = nil, amountMinor: Int? = nil, currency: String? = nil, appleProductId: String? = nil, ai: Int? = nil, photoBytes: Int? = nil, graceDays: Int? = nil) {
        self.id = id; self.available = available; self.interval = interval; self.amountMinor = amountMinor; self.currency = currency
        self.appleProductId = appleProductId; self.ai = ai; self.photoBytes = photoBytes; self.graceDays = graceDays
    }
}

public struct Purchase: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var product: String
    /// stripe (the web), apple, or grant (a gift from us).
    public var provider: String
    /// Made with test money.
    public var test: Bool?
    public var tripId: Int?
    public var tripTitle: String?
    /// active, ended or refunded.
    public var status: String
    public var purchasedAt: String?
    public var until: String?
    public var renews: Bool?
    /// A Trip Pass that isn't on a trip yet.
    public var unused: Bool?
    public init(id: Int, product: String, provider: String, test: Bool? = nil, tripId: Int? = nil, tripTitle: String? = nil, status: String, purchasedAt: String? = nil, until: String? = nil, renews: Bool? = nil, unused: Bool? = nil) {
        self.id = id; self.product = product; self.provider = provider; self.test = test; self.tripId = tripId; self.tripTitle = tripTitle
        self.status = status; self.purchasedAt = purchasedAt; self.until = until; self.renews = renews; self.unused = unused
    }
    public var isActive: Bool { status == "active" }
    /// Renews through the App Store, so only the person can cancel it, in the iPhone's Settings.
    public var renewsWithApple: Bool { provider == "apple" && renews == true }
}

/// GET /api/billing: the person's plans, what's for sale and what each includes. Only `enabled: false` while payments are off.
public struct Billing: Codable, Sendable, Hashable {
    public var enabled: Bool
    /// Real payments are on. Until then only test purchases (App Store sandbox, TestFlight) are taken.
    public var live: Bool?
    public var products: [PlanProduct]?
    public var annual: Purchase?
    public var ownAi: Bool?
    public var ai: AIAllowance?
    public var purchases: [Purchase]?
    public init(enabled: Bool, live: Bool? = nil, products: [PlanProduct]? = nil, annual: Purchase? = nil, ownAi: Bool? = nil, ai: AIAllowance? = nil, purchases: [Purchase]? = nil) {
        self.enabled = enabled; self.live = live; self.products = products; self.annual = annual; self.ownAi = ownAi; self.ai = ai; self.purchases = purchases
    }
    /// A plan that can be bought in the app: on sale, with an App Store id.
    public func onSale(_ id: String) -> PlanProduct? { products?.first { $0.id == id && $0.available && !($0.appleProductId ?? "").isEmpty } }
    public var unusedPass: Purchase? { purchases?.first { $0.unused == true } }
}

/// GET /api/billing/quote: when a plan would end or renew, or why it can't (or needn't) be bought. Its price isn't read:
/// on the iPhone the App Store's counts.
public struct PlanQuote: Codable, Sendable, Hashable {
    public struct Blocked: Codable, Sendable, Hashable {
        /// already_covered, already_active, trip_over, trip_needed or not_for_sale.
        public var code: String
        public var until: String?
        public var renews: Bool?
        /// The person's own plan covers the trip.
        public var mine: Bool?
        /// The name of the person on the trip whose plan covers it.
        public var by: String?
        public init(code: String, until: String? = nil, renews: Bool? = nil, mine: Bool? = nil, by: String? = nil) {
            self.code = code; self.until = until; self.renews = renews; self.mine = mine; self.by = by
        }
    }
    public var product: String
    /// The last day of a Trip Pass.
    public var until: String?
    public var renewsAt: String?
    public var blocked: Blocked?
    public init(product: String, until: String? = nil, renewsAt: String? = nil, blocked: Blocked? = nil) {
        self.product = product; self.until = until; self.renewsAt = renewsAt; self.blocked = blocked
    }
}

/// Why something needs a plan: the body of a 402, or a trip whose plans the person wants to see.
public struct PlanNeed: Codable, Sendable, Hashable {
    /// plan_required (the free plan doesn't include it) or plan_limit (an allowance is used up); nil when nothing was refused.
    public var code: String?
    /// ai, import, photos, passes, live_flights, review, templates, offline.
    public var feature: String?
    public var tripId: Int?
    public var limit: Int?
    public var left: Int?
    public var needs: Int?
    public var source: String?
    public var resetsAt: String?
    public var limitBytes: Int?
    public init(code: String? = nil, feature: String? = nil, tripId: Int? = nil, limit: Int? = nil, left: Int? = nil, needs: Int? = nil, source: String? = nil, resetsAt: String? = nil, limitBytes: Int? = nil) {
        self.code = code; self.feature = feature; self.tripId = tripId; self.limit = limit; self.left = left; self.needs = needs; self.source = source; self.resetsAt = resetsAt; self.limitBytes = limitBytes
    }
    /// The trip's own plan ran out, so another pass wouldn't help it.
    public var isPaidAllowance: Bool { source == PlanID.tripPass || source == PlanID.annual }
    /// The refusal in the app's words. The app sets it; unset, the server's English message is shown.
    nonisolated(unsafe) public static var words: (PlanNeed) -> String? = { _ in nil }

    static func read(_ data: Data, status: Int) -> PlanNeed? {
        guard status == 402, let need = try? Coders.decoder.decode(PlanNeed.self, from: data), need.code == "plan_required" || need.code == "plan_limit" else { return nil }
        return need
    }
}

/// Offers the plans when something is refused for want of one. The app sets `ask` (it shows the plans sheet), which
/// answers true once the person has bought or put a plan in place; LiveService then does what was asked.
public final class PlanGate: @unchecked Sendable {
    public static let shared = PlanGate()
    private let lock = NSLock()
    private var _ask: (@Sendable (PlanNeed) async -> Bool)?
    public var ask: (@Sendable (PlanNeed) async -> Bool)? {
        get { lock.lock(); defer { lock.unlock() }; return _ask }
        set { lock.lock(); _ask = newValue; lock.unlock() }
    }
}

public extension TravelService {
    // Test fakes sell nothing.
    func billing() async throws -> Billing { Billing(enabled: false) }
    func billingQuote(product: String, trip: Int?) async throws -> PlanQuote? { nil }
    func usePass(_ purchase: Int, trip: Int) async throws -> Billing { throw APIError(status: 404, message: "Not found") }
    func appleIntent(product: String, trip: Int?, environment: String) async throws -> UUID { throw APIError(status: 404, message: "Not found") }
    func applePurchase(transaction: String, renewal: String?) async throws -> Billing { throw APIError(status: 404, message: "Not found") }
}

extension LiveService {
    public func billing() async throws -> Billing { try await write("GET", "/api/billing", nil, as: Billing.self) } // never an old copy

    public func billingQuote(product: String, trip: Int?) async throws -> PlanQuote? {
        let query = "product=\(product)" + (trip.map { "&trip_id=\($0)" } ?? "")
        // A server without this route: the review leaves the dates out, and paying is still checked by the server.
        do { return try await write("GET", "/api/billing/quote?\(query)", nil, as: PlanQuote.self) } catch let e as APIError where e.status == 404 { return nil }
    }

    public func usePass(_ purchase: Int, trip: Int) async throws -> Billing {
        try await write("POST", "/api/billing/passes/\(purchase)", ["trip_id": .number(Double(trip))], as: Billing.self)
    }

    /// Before paying: the token the App Store puts in the purchase, so the server knows whose it is and for which trip.
    public func appleIntent(product: String, trip: Int?, environment: String) async throws -> UUID {
        struct Token: Decodable { var token: String }
        var body: Body = ["product": .string(product), "environment": .string(environment)]
        if let trip { body["trip_id"] = .number(Double(trip)) }
        let t = try await write("POST", "/api/billing/apple/intent", body, as: Token.self)
        guard let id = UUID(uuidString: t.token) else { throw APIError(status: 500, message: Fmt.text("No answer from the server.")) }
        return id
    }

    /// Hands over what the App Store signed (JWS). The server checks the signature itself.
    public func applePurchase(transaction: String, renewal: String?) async throws -> Billing {
        var body: Body = ["transaction": .string(transaction)]
        if let renewal { body["renewal"] = .string(renewal) }
        return try await write("POST", "/api/billing/apple", body, as: Billing.self)
    }
}
