import Foundation

// Settling a balance with Pix (travel #2): the person's own key, and the code the one who owes pays in their bank app.
// Nothing here moves money. Neither the key nor the code is kept on the phone: both are asked for each time.

public struct PixKey: Codable, Sendable, Hashable {
    /// The server refuses a CPF or CNPJ, so there's no such kind.
    public enum Kind: String, Codable, Sendable, CaseIterable { case phone, email, random }
    public var kind: Kind
    public var key: String
    /// The name at the bank: whoever pays compares it before confirming.
    public var name: String
    public init(kind: Kind, key: String, name: String) { self.kind = kind; self.key = key; self.name = name }
}

public struct PixPay: Codable, Sendable, Hashable {
    public enum State: String, Codable, Sendable { case ready, noKey = "no_key", noAccount = "no_account" }
    public var from: Int
    public var to: Int
    public var amount: Double
    /// I'm the one who's owed: the code is mine to show.
    public var mine: Bool
    public var state: State
    public var recipient: String?
    /// Masked. The whole key is only inside the code.
    public var key: String?
    public var code: String?
}

public extension LiveService {
    private struct Box<T: Codable>: Codable { var pix: T? }
    func pixKey() async throws -> PixKey? { try await fresh("/api/me/pix", Box<PixKey>.self).pix }
    func savePixKey(_ key: PixKey) async throws -> PixKey? {
        try await write("PUT", "/api/me/pix", ["kind": .string(key.kind.rawValue), "key": .string(key.key), "name": .string(key.name)], as: Box<PixKey>.self).pix
    }
    func deletePixKey() async throws { try await write("DELETE", "/api/me/pix") }
    func pixPay(trip: Int, from: Int, to: Int) async throws -> PixPay {
        guard let p = try await fresh("/api/trips/\(trip)/pix?from=\(from)&to=\(to)", Box<PixPay>.self).pix else { throw APIError(status: 0, message: Fmt.text("No answer from the server.")) }
        return p
    }
    /// Read now or not at all: an old payment code must never come back from the phone's saved copies.
    private func fresh<T: Decodable>(_ path: String, _ type: T.Type) async throws -> T {
        var req = request("GET", path)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        do { return try Coders.decoder.decode(T.self, from: try await raw(req)) } catch is URLError { throw APIError.offline }
    }
}

extension DemoService {
    public func pixKey() async throws -> PixKey? { myPixKey }
    public func savePixKey(_ key: PixKey) async throws -> PixKey? { myPixKey = key; return key }
    public func deletePixKey() async throws { myPixKey = nil }
    /// The other person has a made-up key, and the code says it's a demo, so no bank app takes it.
    public func pixPay(trip: Int, from: Int, to: Int) async throws -> PixPay {
        guard let info = demoBudget().split, let x = info.transfers.first(where: { $0.from == from && $0.to == to }) else { throw APIError(status: 409, message: Fmt.text("This balance is already settled. Don't send another transfer."), reason: "balance_changed", amount: 0) }
        let mine = info.people.first { $0.id == to }?.userId == 1
        if mine, myPixKey == nil { return PixPay(from: from, to: to, amount: x.amount, mine: true, state: .noKey) }
        return PixPay(from: from, to: to, amount: x.amount, mine: mine, state: .ready, recipient: mine ? myPixKey?.name : info.name(to), key: mine ? "•••" : "m•••@example.com",
                      code: "TRIPOLA-DEMO-NOT-A-REAL-PIX-\(Int((x.amount * 100).rounded()))")
    }
}
