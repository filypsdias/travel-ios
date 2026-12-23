import Foundation

/// A place to look up on POST /api/places/info: its name and area as the planner wrote them, and where it is when known.
public struct PlaceQuery: Codable, Sendable, Hashable {
    public var name: String
    public var area: String
    public var lat: Double?
    public var lng: Double?
    public init(name: String, area: String = "", lat: Double? = nil, lng: Double? = nil) { self.name = name; self.area = area; self.lat = lat; self.lng = lng }

    /// The key a looked-up place is kept under on the phone.
    public var key: String { "\(name.lowercased())|\(area.lowercased())" }
}

/// What the server found for a place: a photo (with its credit), the rating and number of reviews, the price level,
/// links and opening hours. Ratings only ever come from here (Google Places when the server has it); the free
/// lookup (Wikipedia) has photos and a summary but no stars.
public struct PlaceInfo: Codable, Sendable, Hashable {
    public var name: String
    public var area: String?
    /// An https URL, or a path on the Tripola server ("/api/places/photo?…") loaded with the device token.
    public var photo: String?
    public var photoCredit: String?
    /// 1 to 5.
    public var rating: Double?
    /// Whose score it is: "google", or "demo" for the demo's made-up ones; nil from an older server.
    public var ratingSource: String?
    public var reviews: Int?
    /// 0 (free) to 4 ($$$$).
    public var priceLevel: Int?
    public var website: String?
    public var phone: String?
    public var address: String?
    public var lat: Double?
    public var lng: Double?
    public var googleMapsUrl: String?
    public var wikiUrl: String?
    public var summary: String?
    /// One line per day ("Monday: 9:00 AM – 5:00 PM"), as the server words them.
    public var openHours: [String]

    public init(name: String, area: String? = nil, photo: String? = nil, photoCredit: String? = nil, rating: Double? = nil, reviews: Int? = nil,
                priceLevel: Int? = nil, website: String? = nil, phone: String? = nil, address: String? = nil, lat: Double? = nil, lng: Double? = nil,
                googleMapsUrl: String? = nil, wikiUrl: String? = nil, summary: String? = nil, openHours: [String] = [], ratingSource: String? = nil) {
        self.name = name; self.area = area; self.photo = photo; self.photoCredit = photoCredit; self.rating = rating; self.reviews = reviews
        self.priceLevel = priceLevel; self.website = website; self.phone = phone; self.address = address; self.lat = lat; self.lng = lng
        self.googleMapsUrl = googleMapsUrl; self.wikiUrl = wikiUrl; self.summary = summary; self.openHours = openHours; self.ratingSource = ratingSource
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func s(_ k: CodingKeys) -> String? { ((try? c.decodeIfPresent(String.self, forKey: k)) ?? nil).flatMap { $0.isEmpty ? nil : $0 } }
        func d(_ k: CodingKeys) -> Double? { (try? c.decodeIfPresent(Double.self, forKey: k)) ?? nil }
        name = s(.name) ?? ""
        area = s(.area); photo = s(.photo); photoCredit = s(.photoCredit)
        rating = d(.rating).flatMap { (1...5).contains($0) ? $0 : nil }
        ratingSource = rating == nil ? nil : s(.ratingSource)
        reviews = d(.reviews).flatMap { $0 >= 0 ? Int($0) : nil }
        priceLevel = d(.priceLevel).flatMap { (0...4).contains($0) ? Int($0) : nil }
        website = s(.website); phone = s(.phone); address = s(.address)
        lat = d(.lat); lng = d(.lng)
        googleMapsUrl = s(.googleMapsUrl); wikiUrl = s(.wikiUrl); summary = s(.summary)
        // A list of lines, or one string with a line per day.
        if let list = (try? c.decodeIfPresent([String].self, forKey: .openHours)) ?? nil { openHours = list.filter { !$0.isEmpty } }
        else { openHours = s(.openHours)?.split(separator: "\n").map(String.init) ?? [] }
    }

    /// Something worth a card beyond the plain row.
    public var hasDetails: Bool { photo != nil || rating != nil || website != nil || wikiUrl != nil || summary != nil }
    /// "$$" for a price level of 2; nil when unknown or free.
    public var priceSymbols: String? { priceLevel.flatMap { $0 > 0 ? String(repeating: "$", count: $0) : nil } }
    /// "4.6", in the given locale.
    public func ratingText(_ locale: Locale = .current) -> String? {
        rating.map { $0.formatted(.number.precision(.fractionLength(1)).locale(locale)) }
    }
}

/// The answer of POST /api/places/info: where it came from ("google" or "wiki") and one entry per place asked, in order.
public struct PlacesInfo: Codable, Sendable, Hashable {
    public var source: String?
    public var places: [PlaceInfo?]
    public init(source: String?, places: [PlaceInfo?]) { self.source = source; self.places = places }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = (try? c.decodeIfPresent(String.self, forKey: .source)) ?? nil
        places = ((try? c.decodeIfPresent([Failable].self, forKey: .places)) ?? nil)?.map(\.p) ?? []
    }

    struct Failable: Decodable {
        var p: PlaceInfo?
        init(from decoder: Decoder) throws { p = try? PlaceInfo(from: decoder) }
    }

    /// Each query's answer by its key; a place the server left out (or null) is simply missing.
    public func byKey(_ queries: [PlaceQuery]) -> [String: PlaceInfo] {
        var out: [String: PlaceInfo] = [:]
        for (q, p) in zip(queries, places) { if let p { out[q.key] = p } }
        return out
    }
}
