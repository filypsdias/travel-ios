import Foundation

public enum SpotKind: String, Codable, Sendable, CaseIterable { case cafe, food, sights, museum, park, play, shop }

/// What to look for near the stay or a plan (#148). The name is matched on the Tripola server, not by the map service.
public struct PlaceSearch: Sendable, Hashable {
    public var kind: SpotKind
    public var name: String
    public var date: String
    /// The plan to look near; nil for the stay.
    public var near: Int?
    /// Only places known to be open at the free time that day.
    public var open: Bool
    /// Three times as far.
    public var wide: Bool
    public init(kind: SpotKind = .cafe, name: String = "", date: String, near: Int? = nil, open: Bool = false, wide: Bool = false) {
        self.kind = kind; self.name = name; self.date = date; self.near = near; self.open = open; self.wide = wide
    }

    var query: [URLQueryItem] {
        var q = [URLQueryItem(name: "kind", value: kind.rawValue), URLQueryItem(name: "date", value: date)]
        if !name.isEmpty { q.append(URLQueryItem(name: "name", value: name)) }
        if let near { q.append(URLQueryItem(name: "item", value: String(near))) }
        if open { q.append(URLQueryItem(name: "open", value: "1")) }
        if wide { q.append(URLQueryItem(name: "wide", value: "1")) }
        return q
    }
}

public extension TravelService {
    func findPlaces(trip: Int, _ search: PlaceSearch) async throws -> FamilyPlaces { throw APIError(status: 404, message: "Not found") }
}

extension LiveService {
    /// Never through the offline cache: it's a search, not part of the trip.
    public func findPlaces(trip: Int, _ search: PlaceSearch) async throws -> FamilyPlaces {
        var url = URLComponents()
        url.path = "/api/trips/\(trip)/family/places"
        url.queryItems = search.query
        // URLComponents leaves "+" alone, and a server reads it as a space.
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return try await write("GET", url.string ?? url.path, nil, as: FamilyPlaces.self)
    }
}

public extension TripFull {
    /// The day's plans with a time, first to last. Stays, cars and notes don't fill the day.
    func timed(on day: String) -> [Item] {
        items.filter { $0.startDate == day && $0.startTime != nil && $0.status != .cancelled && ![.note, .hotel, .car].contains($0.kind) }.sorted { $0.startTime! < $1.startTime! }
    }
    /// The plan a new one from `from` to `to` overlaps, and the first one after it. A plan without an end counts as an hour.
    func around(_ from: String, _ to: String, on day: String) -> (over: Item?, next: Item?) {
        let plans = timed(on: day), a = DemoFamily.mins(from), b = DemoFamily.mins(to)
        return (plans.first { DemoFamily.mins($0.startTime!) < b && end($0) > a }, plans.first { DemoFamily.mins($0.startTime!) >= b })
    }
    private func end(_ i: Item) -> Int {
        if let d = i.endDate, d != i.startDate { return 1440 }
        let s = DemoFamily.mins(i.startTime!), e = i.endTime.map(DemoFamily.mins) ?? 0
        return e > s ? e : s + 60
    }
}

/// OpenStreetMap opening hours ("Mo-Fr 10:00-26:00; PH off") in the app's language. What it can't read stays as written.
public enum OSMHours {
    public struct Words: Sendable {
        public var always, closed, holidays: String
        public init(always: String, closed: String, holidays: String) { self.always = always; self.closed = closed; self.holidays = holidays }
    }
    static let days = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

    /// `weekday` names a day from 0 (Monday); `time` words "09:00".
    public static func text(_ raw: String, _ words: Words, weekday: (Int) -> String, time: (String) -> String) -> String {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s == "24/7" { return words.always }
        var out: [String] = []
        for rule in s.split(separator: ";").map({ $0.trimmingCharacters(in: .whitespaces) }) where !rule.isEmpty {
            var names: [String] = [], rest = Substring(rule)
            while let d = day(&rest, words, weekday) {
                names.append(d)
                let after = rest.drop { $0 == " " }
                guard after.first == "," else { break }
                rest = after.dropFirst().drop { $0 == " " }
            }
            guard let hours = span(rest.trimmingCharacters(in: .whitespaces), words, time) else { return s }
            out.append(names.isEmpty ? hours : names.joined(separator: ", ") + " " + hours)
        }
        return out.joined(separator: " · ")
    }

    private static func day(_ s: inout Substring, _ words: Words, _ weekday: (Int) -> String) -> String? {
        if s.hasPrefix("PH") { s = s.dropFirst(2); return words.holidays }
        guard let a = days.firstIndex(of: String(s.prefix(2))) else { return nil }
        s = s.dropFirst(2)
        guard s.first == "-", let b = days.firstIndex(of: String(s.dropFirst().prefix(2))) else { return weekday(a) }
        s = s.dropFirst(3)
        return weekday(a) + "–" + weekday(b)
    }

    private static func span(_ s: String, _ words: Words, _ time: (String) -> String) -> String? {
        if ["off", "closed"].contains(s.lowercased()) { return words.closed }
        if s == "24/7" || s == "00:00-24:00" { return words.always }
        var out: [String] = []
        for part in s.split(separator: ",") {
            let ends = part.trimmingCharacters(in: .whitespaces).split(separator: "-", omittingEmptySubsequences: false).map { $0.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) } }
            guard ends.count == 2, ends.allSatisfy({ $0.count == 2 && (0...48).contains($0[0] ?? -1) && (0..<60).contains($0[1] ?? -1) }) else { return nil }
            out.append(ends.map { time(String(format: "%02d:%02d", $0[0]! % 24, $0[1]!)) }.joined(separator: "–"))
        }
        return out.isEmpty ? nil : out.joined(separator: ", ")
    }
}
