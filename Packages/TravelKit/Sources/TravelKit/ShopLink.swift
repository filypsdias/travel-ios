import Foundation

/// A thing for sale, as the server read it from a shop's page: a link shared to Tripola, or pasted in Add to shopping.
public struct ShopLink: Codable, Sendable, Hashable {
    public var url: String?
    public var title: String?
    public var store: String?
    public var price: Double?
    public var currency: String?

    public init(url: String? = nil, title: String? = nil, store: String? = nil, price: Double? = nil, currency: String? = nil) {
        self.url = url; self.title = title; self.store = store; self.price = price; self.currency = currency
    }

    /// What was typed or pasted, when it's a whole web address and nothing else.
    public static func address(_ typed: String) -> String? {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let link = SharedPost.link(in: [t]), link == t, let host = URL(string: t)?.host, host.contains("."), !host.hasSuffix(".") else { return nil }
        return t
    }
}

extension ShopItem {
    /// Its price times how many, in the trip's currency; nil without a price or a rate.
    public func cost(in rates: TripRates) -> Double? { cost(or: rates.to).flatMap { rates.convert($0.amount, from: $0.currency) } }
    /// Without a price it counts for nothing, so its row says so.
    public var isPriced: Bool { (price ?? 0) > 0 }
}

/// What's still to buy, and the money to set aside for it in the trip's currency.
public struct ToBuy: Sendable, Equatable {
    public var count = 0
    /// The things without a price, left out of the sums.
    public var unpriced = 0
    /// In the trip's currency, without what's in `unconverted`.
    public var total = 0.0
    /// No rate for these right now, so they aren't in `total`.
    public var unconverted: [CurrencySum] = []

    /// Suggestions, bought things and private ones stay out, as they do from the trip's budget.
    public init(_ items: [ShopItem], rates: TripRates) {
        let open = items.filter { $0.counts && !$0.bought && !$0.isPrivate }
        let costs = open.compactMap { $0.cost(or: rates.to) }
        let t = rates.total(costs)
        count = open.count; unpriced = open.count - costs.count
        total = t.amount; unconverted = t.unconverted
    }
}

extension LiveService {
    public func previewLink(_ url: String) async throws -> ShopLink {
        try await write("POST", "/api/shopping/preview", ["url": .string(url)], as: ShopLink.self)
    }
}

extension DemoService {
    static let demoProduct = ShopLink(url: "https://shop.example.com/p/travel-pillow", title: "Travel pillow", store: "Example Shop", price: 24.95, currency: "USD")

    public func previewLink(_ url: String) async throws -> ShopLink {
        try await Task.sleep(for: .seconds(0.4))
        guard url.contains("/p/") else { throw APIError(status: 502, message: "The store didn't answer. Type the name and price instead.") }
        var p = Self.demoProduct; p.url = url
        return p
    }
}
