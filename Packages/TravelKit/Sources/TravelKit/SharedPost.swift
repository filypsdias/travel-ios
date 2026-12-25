import Foundation

/// A post someone shared to Tripola (Instagram, TikTok, YouTube…), as the server read it.
public struct SharedPost: Codable, Sendable, Hashable {
    public var url: String
    /// "instagram", "tiktok", "youtube"… or "web" for any other site.
    public var network: String
    public var author: String?
    public var text: String?

    public init(url: String, network: String, author: String? = nil, text: String? = nil) {
        self.url = url; self.network = network; self.author = author; self.text = text
    }

    /// The network's own name, or the site's address.
    public var source: String { Self.names[network]?.name ?? (URL(string: url)?.host).map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } ?? "" }

    static let names: [String: (name: String, hosts: [String])] = [
        "instagram": ("Instagram", ["instagram.com", "instagr.am"]), "tiktok": ("TikTok", ["tiktok.com"]), "youtube": ("YouTube", ["youtube.com", "youtu.be"]),
        "pinterest": ("Pinterest", ["pinterest.com", "pin.it"]), "facebook": ("Facebook", ["facebook.com", "fb.watch"]), "x": ("X", ["x.com", "twitter.com"]),
        "threads": ("Threads", ["threads.net", "threads.com"]),
    ]

    /// Whether a plan's link goes to a social media post, not to a booking.
    public static func isPost(_ url: String?) -> Bool {
        guard let host = url.flatMap({ URL(string: $0)?.host?.lowercased() }) else { return false }
        return names.values.contains { $0.hosts.contains { host == $0 || host.hasSuffix("." + $0) } }
    }

    /// The first web address in what an app shared: the link itself, or a sentence with a link in it.
    public static func link(in texts: [String?]) -> String? {
        for case let t? in texts {
            guard let r = t.range(of: #"https?://[^\s<>"']+"#, options: [.regularExpression, .caseInsensitive]) else { continue }
            return String(t[r])
        }
        return nil
    }
}

/// A place the post names, to add to a trip as an idea.
public struct PostPlace: Codable, Sendable, Hashable, Identifiable {
    /// Only on this iPhone, to tell the rows apart.
    public let id = UUID()
    public var title: String
    public var kind: ItemKind
    public var location: String?
    public var note: String?
    /// ISO country codes the place could be in; nil from a server that doesn't say.
    public var countries: [String]?
    enum CodingKeys: String, CodingKey { case title, kind, location, note, countries }

    public init(title: String, kind: ItemKind = .activity, location: String? = nil, note: String? = nil, countries: [String]? = nil) {
        self.title = title; self.kind = kind; self.location = location; self.note = note; self.countries = countries
    }

    /// The country it's in when the trip doesn't go there, for a hint. nil when either names no country.
    public func otherCountry(than trip: PostTrip?, _ locale: Locale = Fmt.locale) -> String? {
        guard let there = trip?.countries, let here = countries, !there.isEmpty, let first = here.first, !here.contains(where: there.contains) else { return nil }
        return locale.localizedString(forRegionCode: first) ?? first
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decode(String.self, forKey: .title)
        kind = (try? c.decode(ItemKind.self, forKey: .kind)) ?? .activity
        location = try c.decodeIfPresent(String.self, forKey: .location)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        countries = try? c.decodeIfPresent([String].self, forKey: .countries)
    }
    var body: JSON { .object(["title": .string(title), "kind": .string(kind.rawValue), "location": .string(location ?? ""), "note": .string(note ?? "")]) }
}

/// A trip the post can go to.
public struct PostTrip: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var title: String
    public var destinations: String?
    public var startDate: String?
    public var endDate: String?
    /// "2027-05" while only the month is known.
    public var month: String?
    public var past: Bool?
    /// ISO country codes it goes to; nil from a server that doesn't say.
    public var countries: [String]?

    public init(id: Int, title: String, destinations: String? = nil, startDate: String? = nil, endDate: String? = nil, month: String? = nil, past: Bool? = nil, countries: [String]? = nil) {
        self.id = id; self.title = title; self.destinations = destinations; self.startDate = startDate; self.endDate = endDate; self.month = month; self.past = past; self.countries = countries
    }
    public var when: String { startDate == nil && !(month ?? "").isEmpty ? Fmt.monthYear(month) : Fmt.range(startDate, endDate) }
}

/// What the server found in a post, and the trip it fits. Nothing is saved yet.
public struct PostReading: Codable, Sendable, Hashable {
    public enum Status: String, Codable, Sendable {
        case ok
        /// The page can't be opened (private, removed, sign-in needed).
        case unreadable
        /// Read, but it names no place.
        case noPlaces = "no_places"
        case aiUnavailable = "ai_unavailable"
        case aiLimit = "ai_limit"
        /// A word this version doesn't know: the person can still type the place.
        public init(from decoder: Decoder) throws { self = Status(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .aiUnavailable }
    }
    public struct NewTrip: Codable, Sendable, Hashable {
        public var title: String?
        public var destinations: String?
        public init(title: String? = nil, destinations: String? = nil) { self.title = title; self.destinations = destinations }
    }
    public var status: Status
    public var post: SharedPost
    public var places: [PostPlace]
    /// The trip that goes there, when there is one.
    public var tripId: Int?
    /// What a new trip would be called.
    public var newTrip: NewTrip?
    public var trips: [PostTrip]
    /// What a shop's page sells; nil for a post, and from a server that doesn't say.
    public var product: ShopLink?

    public init(status: Status, post: SharedPost, places: [PostPlace], tripId: Int?, newTrip: NewTrip?, trips: [PostTrip], product: ShopLink? = nil) {
        self.product = product
        self.status = status; self.post = post; self.places = places; self.tripId = tripId; self.newTrip = newTrip; self.trips = trips
    }
}

/// Where the confirmed places go.
public enum PostTarget: Sendable, Hashable {
    case trip(Int)
    case new(title: String, destinations: String)
}

public struct PostSaved: Codable, Sendable, Hashable {
    public var tripId: Int
    public var title: String
    /// Whether a new trip was made for it.
    public var created: Bool?
    public var added: Int
    /// Places this trip already had from the same post.
    public var already: Int?

    public init(tripId: Int, title: String, created: Bool?, added: Int, already: Int?) {
        self.tripId = tripId; self.title = title; self.created = created; self.added = added; self.already = already
    }
}

extension LiveService {
    public func readPost(url: String, text: String?, note: String?, useAI: Bool) async throws -> PostReading {
        var body: Body = ["url": .string(url)]
        if let text, !text.isEmpty { body["text"] = .string(text) }
        if let note, !note.isEmpty { body["note"] = .string(note) }
        if !useAI { body["ai"] = false }
        return try await write("POST", "/api/shared-posts/read", body, as: PostReading.self)
    }

    public func savePost(url: String, places: [PostPlace], to target: PostTarget, key: String) async throws -> PostSaved {
        var body: Body = ["url": .string(url), "places": .array(places.map(\.body)), "key": .string(key)]
        switch target {
        case .trip(let id): body["trip_id"] = .number(Double(id))
        case .new(let title, let destinations): body["new_trip"] = .object(["title": .string(title), "destinations": .string(destinations)])
        }
        return try await write("POST", "/api/shared-posts", body, as: PostSaved.self)
    }
}

extension DemoService {
    /// A made-up post about New York. The demo has no trip there, so it suggests a new one.
    public func readPost(url: String, text: String?, note: String?, useAI: Bool) async throws -> PostReading {
        try await Task.sleep(for: .seconds(0.8))
        let today = Fmt.ymd(self.today)
        let all = try await trips().filter { $0.role != .viewer }.map { t in
            PostTrip(id: t.id, title: t.title, destinations: t.destinations, startDate: t.startDate, endDate: t.endDate, past: (t.endDate ?? t.startDate ?? "9999") < today)
        }
        let trips = all.filter { $0.past != true } + all.filter { $0.past == true }
        // A shop's page, for the UI tests: something to buy.
        if url.contains("/p/travel-pillow") {
            return PostReading(status: .noPlaces, post: SharedPost(url: url, network: "web", text: Self.demoProduct.title), places: [PostPlace(title: "shop.example.com", kind: .note)], tripId: nil, newTrip: nil, trips: trips, product: Self.demoProduct)
        }
        // A post without a caption, for the UI tests: only the post itself to keep.
        if url.contains("/no-caption"), note == nil {
            return PostReading(status: .noPlaces, post: SharedPost(url: url, network: "instagram", author: "Mia Carter"), places: [PostPlace(title: "Instagram · Mia Carter", kind: .note)], tripId: nil, newTrip: nil, trips: trips)
        }
        let post = SharedPost(url: url, network: "instagram", author: "Mia Carter", text: "Two days in New York: the Statue of Liberty, a walk through the Oculus and pizza in Brooklyn 🗽")
        guard useAI else { return PostReading(status: .aiUnavailable, post: post, places: note.map { [PostPlace(title: $0)] } ?? [], tripId: nil, newTrip: nil, trips: trips) }
        // A post about one place, for the UI tests.
        if url.contains("/one-place") {
            return PostReading(status: .ok, post: post, places: [PostPlace(title: "Juliana's Pizza", kind: .food, location: "Brooklyn, New York, USA")], tripId: nil, newTrip: nil, trips: trips)
        }
        return PostReading(status: .ok, post: post, places: [
            PostPlace(title: "Statue of Liberty", location: "Liberty Island, New York, USA"),
            PostPlace(title: "Oculus", location: "Lower Manhattan, New York, USA"),
            PostPlace(title: "Juliana's Pizza", kind: .food, location: "Brooklyn, New York, USA"),
        ], tripId: nil, newTrip: .init(title: "New York", destinations: "New York, USA"), trips: trips)
    }

    public func savePost(url: String, places: [PostPlace], to target: PostTarget, key: String) async throws -> PostSaved {
        switch target {
        case .trip(let id):
            let title = try await trip(id).trip.title
            // Added plans are kept on the demo's main trip only, as addItem does.
            if id == full.trip.id {
                for p in places { _ = try await addItem(trip: id, ["title": .string(p.title), "kind": .string(p.kind.rawValue), "status": "idea", "location": .text(p.location)]) }
            }
            return PostSaved(tripId: id, title: title, created: false, added: places.count, already: 0)
        case .new(let title, let destinations):
            let id = newId()
            let items = places.map { Item(id: newId(), kind: $0.kind, status: .idea, title: $0.title, location: $0.location) }
            planned[id] = TripFull(trip: Trip(id: id, title: title, destinations: destinations, role: .owner), members: Array(full.members.prefix(1)), items: items,
                                   photos: [], travellers: [], tasks: [], shopping: [], passes: [], fx: full.fx)
            return PostSaved(tripId: id, title: title, created: true, added: places.count, already: 0)
        }
    }
}
