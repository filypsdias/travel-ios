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

/// What's still to buy, with the money to set aside for it. Money keeps each currency apart: nothing is converted.
public struct ToBuy: Sendable, Equatable {
    public struct Sum: Sendable, Equatable, Identifiable {
        public var currency: String
        public var amount: Double
        public var id: String { currency }
    }
    public var count = 0
    /// The things without a price, left out of the sums.
    public var unpriced = 0
    /// The trip's own currency first, then the others by name.
    public var sums: [Sum] = []

    /// Suggestions, bought things and private ones stay out, as they do from the trip's budget.
    public init(_ items: [ShopItem], tripCurrency: String) {
        var by: [String: Double] = [:]
        for i in items where i.counts && !i.bought && !i.isPrivate {
            count += 1
            guard let p = i.price, p > 0 else { unpriced += 1; continue }
            by[i.currency ?? tripCurrency, default: 0] += p * Double(max(1, i.qty ?? 1))
        }
        sums = by.map { Sum(currency: $0.key, amount: $0.value) }
            .sorted { ($0.currency == tripCurrency ? 0 : 1, $0.currency) < ($1.currency == tripCurrency ? 0 : 1, $1.currency) }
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
