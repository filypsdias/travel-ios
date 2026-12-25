import Foundation

// Airports and places found by name (`/api/airports`, `/api/places`): one search for every form that needs one.

public struct AirportHit: Codable, Sendable, Hashable, Identifiable {
    public var code: String
    public var city: String
    public var name: String
    /// ISO 3166, "BR".
    public var country: String?
    public var id: String { code }
    public init(code: String, city: String, name: String, country: String? = nil) { self.code = code; self.city = city; self.name = name; self.country = country }

    /// "BSB · Brasília", for a field.
    public var label: String { "\(code) · \(city)" }
    /// "Presidente Juscelino Kubitschek · Brazil", under the city in the list.
    public func detail(_ locale: Locale = Fmt.locale) -> String {
        [name, country.flatMap { locale.localizedString(forRegionCode: $0) } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

public struct AirportSearch: Codable, Sendable, Hashable {
    public var airports: [AirportHit]
    /// The one airport the words name ("munich" is MUC); nil when there's none, or it could be several places.
    public var match: AirportHit?
    public init(airports: [AirportHit], match: AirportHit? = nil) { self.airports = airports; self.match = match }
}

public struct PlaceHit: Codable, Sendable, Hashable, Identifiable {
    public var name: String
    public var region: String?
    public var id: String { "\(name)|\(region ?? "")" }
    public init(name: String, region: String? = nil) { self.name = name; self.region = region }

    /// With its region and country, so a travel site can tell two cities apart.
    public var value: String { (region ?? "").isEmpty ? name : "\(name), \(region!)" }
}

extension LiveService {
    static func search(_ path: String, _ query: String) -> String {
        var url = URLComponents()
        url.path = path
        url.queryItems = [URLQueryItem(name: "q", value: query)]
        // A plus sign is a space to the server unless it's written out.
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return url.string ?? path
    }
    public func airports(_ query: String) async throws -> AirportSearch {
        try await write("GET", Self.search("/api/airports", query), nil, as: AirportSearch.self)
    }
    public func places(_ query: String) async throws -> [PlaceHit] {
        struct Found: Decodable { var places: [PlaceHit] }
        var seen = Set<PlaceHit>()
        return try await write("GET", Self.search("/api/places", query), nil, as: Found.self).places.filter { seen.insert($0).inserted }
    }
}

extension DemoService {
    /// A few real airports: the demo has no list and asks nobody.
    static let airportList: [AirportHit] = [
        .init(code: "BSB", city: "Brasília", name: "Presidente Juscelino Kubitschek", country: "BR"), .init(code: "GRU", city: "São Paulo", name: "Guarulhos", country: "BR"),
        .init(code: "CGH", city: "São Paulo", name: "Congonhas", country: "BR"), .init(code: "GIG", city: "Rio de Janeiro", name: "Galeão", country: "BR"),
        .init(code: "LIS", city: "Lisbon", name: "Humberto Delgado", country: "PT"), .init(code: "OPO", city: "Porto", name: "Francisco Sá Carneiro", country: "PT"),
        .init(code: "MIA", city: "Miami", name: "Miami International", country: "US"), .init(code: "MCO", city: "Orlando", name: "Orlando International", country: "US"),
        .init(code: "JFK", city: "New York", name: "John F. Kennedy", country: "US"), .init(code: "MUC", city: "Munich", name: "Munich", country: "DE"),
        .init(code: "HND", city: "Tokyo", name: "Haneda", country: "JP"),
    ]
    static func plain(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }

    public func airports(_ query: String) async throws -> AirportSearch {
        let q = Self.plain(query)
        guard q.count >= 2 else { return AirportSearch(airports: []) }
        let found = Self.airportList.filter { a in a.code.lowercased() == q || Self.plain(a.city).hasPrefix(q) || Self.plain(a.name).hasPrefix(q) }
        let named = Self.airportList.filter { $0.code.lowercased() == q || Self.plain($0.city) == q }
        // A trip's "Miami, USA" names the airport of its first part.
        let first = Self.plain(query.split(separator: ",").first.map(String.init) ?? "")
        return AirportSearch(airports: found, match: named.first ?? Self.airportList.first { Self.plain($0.city) == first })
    }
    public func places(_ query: String) async throws -> [PlaceHit] {
        let q = Self.plain(query)
        guard q.count >= 2 else { return [] }
        return [PlaceHit(name: "Miami", region: "Florida, United States"), PlaceHit(name: "Miami Beach", region: "Florida, United States"),
                PlaceHit(name: "Orlando", region: "Florida, United States"), PlaceHit(name: "Lisbon", region: "Portugal")].filter { Self.plain($0.name).hasPrefix(q) }
    }
    public func flightSearch(_ request: ConciergeRequest) async throws -> ConciergeResult { try await conciergeSearch(trip: full.trip.id, request: request) }
}
