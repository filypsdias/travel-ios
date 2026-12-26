import Foundation

// AI Concierge search (travel#235): a flight, stay or attraction request, checked by the person and then handed to a
// travel site in the browser. Nothing here takes payment, and opening a site is never treated as a purchase.

/// The server's switch, as `me()` last answered: kept on the phone. Off until a server says it's on.
public enum ConciergeSearchSwitch {
    static let key = "conciergeSearch"
    public static var on: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

public enum ConciergeKind: String, Codable, Sendable, Hashable, CaseIterable { case flights, hotels, attractions }

/// Empty text means "not said yet". Dates are YYYY-MM-DD.
public struct ConciergeRequest: Codable, Sendable, Hashable {
    public var kind: ConciergeKind
    public var origin = "", destination = "", depart = "", back = ""
    public var place = "", checkin = "", checkout = "", date = ""
    public var adults = 1
    public var children: [Int] = []
    public var rooms = 1
    public var cabin = "economy", bags = "carry_on"
    public var direct = false
    public var budget: Double? = nil
    public var currency = ""
    /// "total", "person" or "night": what the budget covers.
    public var budgetPer = ""

    public init(kind: ConciergeKind) { self.kind = kind }

    enum CodingKeys: String, CodingKey {
        case kind, origin, destination, depart, place, checkin, checkout, date, adults, children, rooms, cabin, bags, direct, budget, currency, budgetPer
        case back = "return"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(ConciergeKind.self, forKey: .kind)
        func text(_ k: CodingKeys) -> String { (try? c.decodeIfPresent(String.self, forKey: k)) ?? "" }
        origin = text(.origin); destination = text(.destination); depart = text(.depart); back = text(.back)
        place = text(.place); checkin = text(.checkin); checkout = text(.checkout); date = text(.date)
        adults = (try? c.decodeIfPresent(Int.self, forKey: .adults)) ?? 1
        children = (try? c.decodeIfPresent([Int].self, forKey: .children)) ?? []
        rooms = (try? c.decodeIfPresent(Int.self, forKey: .rooms)) ?? 1
        cabin = (try? c.decodeIfPresent(String.self, forKey: .cabin)) ?? "economy"
        bags = (try? c.decodeIfPresent(String.self, forKey: .bags)) ?? "carry_on"
        direct = (try? c.decodeIfPresent(Bool.self, forKey: .direct)) ?? false
        budget = try? c.decodeIfPresent(Double.self, forKey: .budget)
        currency = text(.currency)
        budgetPer = text(.budgetPer)
    }

    /// The request filled in from the trip, for the person to check. Past dates are left out. Children go in with their
    /// ages, not as adults; someone without an age counts as an adult.
    public init(kind: ConciergeKind, trip: Trip, travellers: [Traveller] = [], today: String = Fmt.today()) {
        self.init(kind: kind)
        let from = trip.startDate.flatMap { $0 >= today ? $0 : nil } ?? ""
        let to = from.isEmpty ? "" : trip.endDate.flatMap { $0 > from ? $0 : nil } ?? ""
        children = Array(travellers.compactMap(\.age).filter { $0 < 18 }.prefix(8))
        adults = min(9, max(1, (trip.travelers ?? 1) - children.count))
        currency = trip.currency ?? ""
        let where_ = trip.destinations ?? ""
        switch kind {
        case .flights: destination = where_; depart = from; back = to
        case .hotels: place = where_; checkin = from; checkout = to
        case .attractions: place = where_; date = from
        }
    }

    /// Ready to search: what the server needs is there.
    public var complete: Bool {
        func said(_ s: String) -> Bool { !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if budget != nil && budgetPer.isEmpty { return false }
        switch kind {
        case .flights: return said(origin) && said(destination) && said(depart) && (back.isEmpty || back >= depart)
        case .hotels: return said(place) && said(checkin) && checkout > checkin
        case .attractions: return said(place)
        }
    }

    /// The first day a date can be: today, the departure for a return, the night after check-in for check-out.
    public func firstDay(return isReturn: Bool = false, checkout isCheckout: Bool = false, today: String = Fmt.today()) -> String {
        if isReturn { return max(today, depart) }
        if isCheckout, let day = Fmt.date(checkin), let next = Fmt.calendar.date(byAdding: .day, value: 1, to: day) { return max(today, Fmt.ymd(next)) }
        return today
    }

    /// After the departure or check-in moves, a return or check-out left behind it moves too.
    public mutating func keepDatesInOrder(today: String = Fmt.today()) {
        if !back.isEmpty && back < depart { back = depart }
        if !checkout.isEmpty && checkout <= checkin { checkout = firstDay(checkout: true, today: today) }
    }

    public var body: Body {
        var b: Body = ["kind": .string(kind.rawValue), "adults": .number(Double(adults)), "children": .array(children.map { .number(Double($0)) }),
                       "currency": .string(currency), "budget_per": .string(budgetPer), "today": .string(Fmt.today()),
                       // This version can say what a price leaves out, so families get prices too.
                       "notes": .bool(true),
                       // And it can show a stay's or a ticket's price. Without this the server sends the travel site only.
                       "all_prices": .bool(true)]
        if let budget { b["budget"] = .number(budget) }
        switch kind {
        case .flights:
            b["origin"] = .string(origin); b["destination"] = .string(destination); b["depart"] = .string(depart); b["return"] = .string(back)
            b["cabin"] = .string(cabin); b["bags"] = .string(bags); b["direct"] = .bool(direct)
        case .hotels:
            b["place"] = .string(place); b["checkin"] = .string(checkin); b["checkout"] = .string(checkout); b["rooms"] = .number(Double(rooms))
        case .attractions:
            b["place"] = .string(place); b["date"] = .string(date)
        }
        return b
    }
}

/// Children's ages as the "Children" control keeps them: one place per child, empty until an age is chosen. Nothing is
/// guessed, because an age changes the price.
public enum ChildAges {
    public static let range = 0...17
    /// The most children the server takes in one search.
    public static let most = 8

    /// More children start without an age; fewer drop from the end.
    public static func resized(_ ages: [Int?], to n: Int) -> [Int?] {
        let n = max(0, n)
        return ages.count >= n ? Array(ages.prefix(n)) : ages + Array(repeating: nil, count: n - ages.count)
    }
    /// Every age, or nil while one is missing.
    public static func chosen(_ ages: [Int?]) -> [Int]? {
        let all = ages.compactMap { $0 }
        return all.count == ages.count ? all : nil
    }
    /// Ages read from a sentence or an older answer: one over 17 is asked for again.
    public static func asked(_ ages: [Int]) -> [Int?] { ages.prefix(most).map { range.contains($0) ? $0 : nil } }
}

/// One price from the server's price provider (travel#239): a flight, a stay or a ticket. The app shows what arrives and
/// never makes one up. The fields after `checkedAt` depend on the kind and are missing from older servers.
public struct ConciergeOffer: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var seller: String
    public var total: Double
    public var currency: String
    public var url: String
    public var checkedAt: String
    /// A stay: the price of one night, and how many there are.
    public var perNight: Double? = nil
    public var nights: Int? = nil
    public var stars: Int? = nil
    /// Out of 5, as Google shows it.
    public var rating: Double? = nil
    public var reviews: Int? = nil
    /// A ticket: the lowest price for one adult, from the place itself (`official`) or a seller, or for a guided tour.
    public var from: Bool? = nil
    public var official: Bool? = nil
    public var tour: Bool? = nil

    /// This stay's or ticket's own page. Only a secure web address is opened.
    public var link: URL? { URL(string: url).flatMap { $0.scheme == "https" ? $0 : nil } }
    /// When the price was read: an ISO 8601 time with milliseconds, as the server writes it.
    public var checkedDate: Date? { try? Date(checkedAt, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }
}

/// The travel site's search, filled in with the request. `leftOut` is what the address can't carry.
public struct ConciergeHandoff: Codable, Sendable, Hashable {
    public var site: String
    public var host: String
    public var url: String
    public var leftOut: [String]

    public init(site: String, host: String, url: String, leftOut: [String]) {
        self.site = site; self.host = host; self.url = url; self.leftOut = leftOut
    }

    /// Only a secure web address is opened.
    public var link: URL? { URL(string: url).flatMap { $0.scheme == "https" ? $0 : nil } }
}

public struct ConciergeResult: Codable, Sendable, Hashable {
    public var offers: [ConciergeOffer]
    public var source: String?
    public var handoff: ConciergeHandoff
    /// A price provider covers this search but didn't answer: the travel site's link still works.
    public var pricesUnavailable: Bool? = nil
    /// What to know about the prices: "children_as_adults" and "bags_extra" for flights; "over_budget", "taxes_extra",
    /// "one_room" and "people_on_site" for stays; "from_price" and "in_dollars" for tickets.
    public var priceNotes: [String]? = nil
    /// Why there are none, when the provider wasn't asked: "too_many_seats".
    public var noPriceReason: String? = nil
    /// What was searched, with the airports' codes.
    public var request: ConciergeRequest? = nil

    /// What to say without prices.
    public enum NoPrices: Sendable { case tooMany, unavailable, noneFound, notCovered }
    public var noPrices: NoPrices? {
        if !offers.isEmpty { return nil }
        if noPriceReason == "too_many_seats" { return .tooMany }
        if pricesUnavailable == true { return .unavailable }
        return source == nil ? .notCovered : .noneFound
    }
}

public struct ConciergeReading: Codable, Sendable, Hashable { public var request: ConciergeRequest }
