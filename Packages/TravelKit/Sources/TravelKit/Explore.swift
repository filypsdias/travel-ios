import Foundation

/// Explore flights (travel#242): where to go from an origin, without a destination yet. No fares are searched.
public struct ExploreQuery: Codable, Equatable, Sendable {
    public var origin: String
    public var occasion: String?
    public var interests: [String]?
    /// yyyy-MM-dd, the day to spend away (never a date of birth).
    public var day: String?
    /// The travel dates, when they're known.
    public var depart: String?
    public var back: String?

    enum CodingKeys: String, CodingKey { case origin, occasion, interests, day, depart, back = "return" }

    public init(origin: String, occasion: String? = nil, interests: [String] = [], day: String? = nil, depart: String = "", back: String = "") {
        self.origin = origin.trimmingCharacters(in: .whitespacesAndNewlines)
        self.occasion = occasion
        self.interests = interests.isEmpty ? nil : Array(interests.prefix(6))
        self.day = day
        self.depart = depart.isEmpty ? nil : depart
        self.back = depart.isEmpty || back.isEmpty ? nil : back
    }
}

public struct ExploreIdea: Codable, Equatable, Sendable, Identifiable {
    public var city: String
    public var country: String?
    public var why: String?
    public var when: String?
    /// Its airport, when we know it: its flights are searched here.
    public var code: String?
    public var id: String { "\(city)|\(country ?? "")" }

    public init(city: String, country: String? = nil, why: String? = nil, when: String? = nil, code: String? = nil) {
        self.city = city; self.country = country; self.why = why; self.when = when; self.code = code
    }

    /// An outside search for this route. Passengers, bags and fares are checked there, not by Tripola.
    public func searchURL(from origin: String, depart: String? = nil, back: String? = nil, language: String) -> URL? {
        let dates = depart.map { " on \($0)" + (back.map { " through \($0)" } ?? " one way") } ?? ""
        var c = URLComponents(string: "https://www.google.com/travel/flights")
        c?.queryItems = [URLQueryItem(name: "q", value: "Flights from \(origin) to \([city, country].compactMap { $0 }.joined(separator: ", "))\(dates)"), URLQueryItem(name: "hl", value: language)]
        return c?.url
    }
}

struct ExploreReply: Decodable { var ideas: [ExploreIdea] }
