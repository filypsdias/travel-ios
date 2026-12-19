import Foundation

// MARK: - Profile (server src/profile.mjs, src/pictures.mjs)

/// What to draw for a person: an uploaded photo (`url`, loaded with the account's token), one of the 18 drawn avatars
/// on a colour, or initials. `initials` and `color` always come along, so something shows while a photo loads.
public struct Picture: Codable, Sendable, Hashable {
    /// photo, avatar or initials.
    public var kind: String
    /// "/pictures/<user id>?v=…" for a photo.
    public var url: String?
    /// "a01"…"a18" for an avatar.
    public var avatar: String?
    /// The avatar's background, hex without "#" (one of `Picture.backgrounds`).
    public var bg: String?
    public var initials: String
    /// "#0a84ff", picked from the account id so it never changes.
    public var color: String?

    public init(kind: String, url: String? = nil, avatar: String? = nil, bg: String? = nil, initials: String, color: String? = nil) {
        self.kind = kind; self.url = url; self.avatar = avatar; self.bg = bg; self.initials = initials; self.color = color
    }

    /// DiceBear "notionists" (CC0 1.0, Zoish), seeds tripola-N, drawn into the app's assets as avatar-a01…a18.
    public static let avatars = (1...18).map { String(format: "a%02d", $0) }
    public static let backgrounds = ["ffd8c2", "cfe7ff", "d9f2d4", "f6d6f0", "fff0b8", "dcd6ff", "c9f0ec", "eceef2"]

    /// Initials for a name the way the server makes them: first and last word, else the first two letters.
    public static func initials(_ name: String) -> String {
        let words = name.split(whereSeparator: \.isWhitespace)
        let s = words.count > 1 ? String(words[0].prefix(1) + words[words.count - 1].prefix(1)) : String((words.first ?? "?").prefix(2))
        return s.uppercased()
    }
}

/// Someone on a trip, with their picture (trip cards, notifications).
public struct Person: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var name: String
    public var picture: Picture?
    public init(id: Int, name: String, picture: Picture? = nil) { self.id = id; self.name = name; self.picture = picture }
}

/// The profile's numbers from every trip the person is on: trips, distinct countries named in their destinations
/// (best effort, never invented) and days away (dated trips, first and last day counted, overlaps once).
public struct TravelStats: Codable, Sendable, Hashable {
    public var trips: Int
    public var countries: Int
    public var daysAway: Int
    public init(trips: Int = 0, countries: Int = 0, daysAway: Int = 0) { self.trips = trips; self.countries = countries; self.daysAway = daysAway }
}

/// GET /api/me/profile.
public struct ProfileInfo: Codable, Sendable, Hashable {
    public var user: User
    public var stats: TravelStats
    public init(user: User, stats: TravelStats) { self.user = user; self.stats = stats }
}

public enum Currencies {
    /// The currencies the server accepts for a profile and a trip (src/currency.mjs).
    public static let codes = ["USD", "EUR", "BRL", "GBP", "JPY", "CNY", "CAD", "AUD", "NZD", "CHF", "MXN", "ARS", "CLP", "COP", "PEN", "UYU", "PYG", "BOB",
                               "INR", "KRW", "SGD", "HKD", "TWD", "THB", "IDR", "MYR", "PHP", "VND", "SEK", "NOK", "DKK", "ISK", "PLN", "CZK", "HUF", "RON",
                               "TRY", "ILS", "AED", "SAR", "QAR", "EGP", "MAD", "ZAR"]
}

/// A "MM-DD" birthday as month and day, and back.
public enum Birthday {
    public static func parts(_ s: String?) -> (month: Int, day: Int)? {
        guard let s, s.count == 5, let m = Int(s.prefix(2)), let d = Int(s.suffix(2)), (1...12).contains(m), (1...31).contains(d) else { return nil }
        return (m, d)
    }
    public static func text(month: Int, day: Int) -> String { String(format: "%02d-%02d", month, day) }
    /// Days a month can have (29 for February, so a leap-day birthday fits).
    public static func days(in month: Int) -> Int { [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][max(1, min(12, month)) - 1] }
}
