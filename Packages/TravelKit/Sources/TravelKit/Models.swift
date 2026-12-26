import Foundation

// Shapes returned by the Travel server (src/*.mjs). Keys arrive in snake_case and are decoded with
// .convertFromSnakeCase. Anything the server may leave out is optional, so a new server field or a
// missing one never breaks the app.

public enum Role: String, Codable, Sendable, CaseIterable { case owner, editor, viewer }

public enum ItemKind: String, Codable, Sendable, CaseIterable {
    case flight, hotel, activity, food, transport, car, note
    public var label: String {
        switch self {
        case .flight: Fmt.text("Flight"); case .hotel: Fmt.text("Stay"); case .activity: Fmt.text("Activity"); case .food: Fmt.text("Food")
        case .transport: Fmt.text("Transport"); case .car: Fmt.text("Car"); case .note: Fmt.text("Note")
        }
    }
    public var symbol: String {
        switch self {
        case .flight: "airplane"; case .hotel: "bed.double.fill"; case .activity: "ticket.fill"; case .food: "fork.knife"
        case .transport: "car.rear.road.lane"; case .car: "car.fill"; case .note: "note.text"
        }
    }
    /// Bookings tab shows everything except plain notes.
    public var isBooking: Bool { self != .note }
}

public enum ItemStatus: String, Codable, Sendable, CaseIterable {
    case idea, planned, booked, done, cancelled
    public var label: String { Fmt.text(rawValue.capitalized) }
}

public struct User: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var email: String
    public var name: String
    public var isAdmin: Bool?
    public var hasPassword: Bool?
    /// `false` until the "Confirm your email" link is opened. Older servers leave it out (`nil`: nothing to confirm).
    public var emailVerified: Bool?
    /// Signs in with Apple (the account is linked to an Apple ID). Older servers leave it out.
    public var apple: Bool?
    /// Signs in with Google (at least one Google account is linked). Older servers leave it out.
    public var google: Bool?
    /// AI features are on (the person agreed to send trip details to the AI provider). Older servers leave it out.
    public var aiConsent: Bool?
    public var aiConsentAt: String?
    /// Profile (server 287b577+): when the account was made, where home is, the currency new trips start in,
    /// a birthday as "MM-DD" and what to draw for the person. Older servers leave them out.
    public var createdAt: String? = nil
    public var homeCity: String? = nil
    public var homeAirport: String? = nil
    /// The city of `homeAirport` ("Brasília"), on GET /api/me/profile.
    public var homeAirportCity: String? = nil
    public var currency: String? = nil
    public var birthday: String? = nil
    public var picture: Picture? = nil
    /// The language picked in the app ("" or nil: follow the phone). The server writes emails, notifications and AI replies in it.
    public var lang: String? = nil
}

public struct Me: Codable, Sendable {
    public var user: User
    public var timezone: String?
    /// Plans are on sale. Off (or a server without them), the app shows nothing about plans.
    public var payments: Bool? = nil
    /// The server keeps passports, visas and the like. Off, or missing, the app neither shows nor offers them.
    public var identityDocuments: Bool? = nil
    /// Price Watch can be used here: it's on sale and the server has a price provider.
    public var priceWatch: Bool? = nil
    /// The server reads social posts: the in-app import and Share → Tripola work.
    public var sharedPosts: Bool? = nil
    /// AI Concierge search is switched on (travel#235).
    public var conciergeSearch: Bool? = nil
}

/// The server's switch for identity documents, as `me()` last answered: kept on the phone, so it also holds offline.
/// Off until a server says it's on.
public enum IdentityDocs {
    static let key = "identityDocuments"
    public static var on: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

public struct DocWarnings: Codable, Sendable, Hashable { public var bad: Int; public var warn: Int }

public struct PhotoURLs: Codable, Sendable, Hashable { public var thumb: String?; public var display: String?; public var original: String? }

public struct TripSummary: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var title: String
    public var destinations: String?
    public var startDate: String?
    public var endDate: String?
    public var travelers: Int?
    public var role: Role?
    public var itemCount: Int?
    public var photoCount: Int?
    public var memberCount: Int?
    public var cover: PhotoURLs?
    public var docWarnings: DocWarnings?
    public var suggestions: Int?
    /// Wallet pass extras (server 6088f05+). Older servers leave them out, so each is optional.
    /// Up to four member names, owner first.
    public var members: [String]?
    public var bookedCount: Int?
    public var todoOpen: Int?
    public var route: TripRoute?
    /// Where the cover comes from: "auto" (a landmark photo picked from the trip's name), "picked", "photo" (one of the trip's own) or "none".
    public var headerMode: String?
    public var headerCredit: HeaderCredit?
    /// The end-of-trip review: "ready", "failed", or left out while there is none (server 1203019+).
    public var reviewStatus: String?
    /// "2027-05" for a trip planned for a month whose dates aren't set yet.
    public var month: String? = nil
    /// The first four people on the trip with their pictures (server 287b577+).
    public var people: [Person]? = nil
}

/// The trip's route on its pass: the first flight's airports, else home to the first destination.
public struct TripRoute: Codable, Sendable, Hashable {
    public var from: String
    public var to: String?
    public var fromCity: String?
    public var toCity: String?
    public init(from: String, to: String?, fromCity: String?, toCity: String?) {
        self.from = from; self.to = to; self.fromCity = fromCity; self.toCity = toCity
    }

    public static let home = "BSB"
    static let cities: [String: String] = [
        "BSB": "Brasília", "GRU": "São Paulo", "CGH": "São Paulo", "GIG": "Rio de Janeiro", "SDU": "Rio de Janeiro", "LIS": "Lisbon", "OPO": "Porto",
        "MIA": "Miami", "MCO": "Orlando", "JFK": "New York", "ATL": "Atlanta", "IAD": "Washington", "SSA": "Salvador", "REC": "Recife", "FOR": "Fortaleza",
        "FLN": "Florianópolis", "POA": "Porto Alegre", "CNF": "Belo Horizonte", "MAD": "Madrid", "CDG": "Paris", "LHR": "London", "FCO": "Rome", "EZE": "Buenos Aires",
    ]
    static let codes: [String: String] = [
        "brasilia": "BSB", "sao paulo": "GRU", "rio de janeiro": "GIG", "rio": "GIG", "lisbon": "LIS", "lisboa": "LIS", "porto": "OPO", "miami": "MIA",
        "orlando": "MCO", "new york": "JFK", "atlanta": "ATL", "washington": "IAD", "salvador": "SSA", "recife": "REC", "fortaleza": "FOR",
        "florianopolis": "FLN", "porto alegre": "POA", "belo horizonte": "CNF", "madrid": "MAD", "paris": "CDG", "london": "LHR", "rome": "FCO",
        "buenos aires": "EZE",
    ]

    /// The city name an airport code stands for, if it's one we know.
    public static func city(_ code: String?) -> String? { code.flatMap { cities[$0.uppercased()] } }

    /// A route from a trip's destinations, for servers that don't send one: home to the first destination.
    public static func guess(destinations: String?, title: String = "") -> TripRoute {
        let first = (destinations ?? "").split(whereSeparator: { ",;·/&".contains($0) }).first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        let name = first.isEmpty ? title : first
        let plain = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        var to = codes[plain]
        if to == nil, let key = codes.keys.sorted(by: { $0.count > $1.count }).first(where: { plain.hasPrefix($0) }) { to = codes[key] }
        if to == nil {
            let letters = plain.filter { $0.isLetter }
            if letters.count >= 3 { to = String(letters.prefix(3)).uppercased() }
        }
        return TripRoute(from: home, to: to, fromCity: cities[home], toCity: first.isEmpty ? city(to) : first)
    }
}

extension TripSummary {
    /// The route to draw: the server's, filled in from the destinations where it's missing.
    public var passRoute: TripRoute {
        let guess = TripRoute.guess(destinations: destinations, title: title)
        guard var r = route else { return guess }
        if r.from.isEmpty { r.from = TripRoute.home }
        if r.fromCity?.isEmpty ?? true { r.fromCity = TripRoute.city(r.from) ?? r.from }
        if r.to?.isEmpty ?? true { r.to = guess.to }
        if r.toCity?.isEmpty ?? true { r.toCity = TripRoute.city(r.to) ?? guess.toCity }
        return r
    }
}

public struct Trip: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var title: String
    public var destinations: String?
    public var startDate: String?
    public var endDate: String?
    public var travelers: Int?
    public var notes: String?
    public var coverPhotoId: Int?
    public var cover: PhotoURLs?
    public var role: Role?
    public var updatedAt: String?
    public var headerMode: String?
    public var headerCredit: HeaderCredit?
    /// "2027-05" for a trip planned for a month whose dates aren't set yet (start date empty).
    public var month: String? = nil
    /// The trip's currency (ISO 4217): budget, expenses and shopping totals are in it. Nil from older servers.
    public var currency: String? = nil
    /// When the checklist was last suggested by AI (nil: never, so the app suggests once on opening it). Nil from older servers.
    public var checklistAiAt: String? = nil
    /// The cities the server reads in `destinations`, without the country ("Porto, Portugal" is one). Nil from older servers.
    public var cities: [String]? = nil
    /// The cover follows the trip's name until the owner picks one (nil while the server is still looking).
    public var headerIsAutomatic: Bool { headerMode == nil || headerMode == "auto" || headerMode == "none" }
}

// MARK: Trip photo (src/headers.mjs)

/// Who took the cover photo, shown under the trip's title (Wikimedia Commons asks for it).
public struct HeaderCredit: Codable, Sendable, Hashable {
    public var file: String
    public var title: String?
    public var artist: String?
    public var license: String?
    public var page: String?
    public var source: String?
    public init(file: String, title: String? = nil, artist: String? = nil, license: String? = nil, page: String? = nil, source: String? = "Wikimedia Commons") {
        self.file = file; self.title = title; self.artist = artist; self.license = license; self.page = page; self.source = source
    }
    /// "Photo: Jane Doe · CC BY-SA 4.0 · Wikimedia Commons"
    public var line: String { "Photo: " + [artist, license, source ?? "Wikimedia Commons"].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ") }
}

/// A landscape photo the owner can put on the trip.
public struct HeaderOption: Codable, Sendable, Hashable, Identifiable {
    public var file: String
    public var title: String?
    public var artist: String?
    public var license: String?
    public var page: String?
    public var preview: String?
    public var width: Int?
    public var height: Int?
    public var id: String { file }
    public init(file: String, title: String? = nil, artist: String? = nil, license: String? = nil, page: String? = nil, preview: String? = nil, width: Int? = nil, height: Int? = nil) {
        self.file = file; self.title = title; self.artist = artist; self.license = license; self.page = page; self.preview = preview; self.width = width; self.height = height
    }
}

public struct HeaderOptions: Codable, Sendable, Hashable {
    /// What was searched: the owner's words, or the trip's place when they typed nothing.
    public var query: String
    public var options: [HeaderOption]
    public init(query: String, options: [HeaderOption]) { self.query = query; self.options = options }
}

public struct Member: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var email: String
    public var name: String
    public var role: Role
    public var addedAt: String?
    public var hasPassword: Bool?
    public var picture: Picture? = nil
}

public struct Item: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var tripId: Int?
    public var kind: ItemKind
    public var status: ItemStatus
    public var title: String
    public var startDate: String?
    public var startTime: String?
    public var startTz: String?
    public var endDate: String?
    public var endTime: String?
    public var endTz: String?
    /// Day number (1 = the trip's first day) for a plan made before the trip had dates; nil once it has a date.
    public var day: Int?
    public var location: String?
    public var address: String?
    public var confirmation: String?
    public var url: String?
    public var notes: String?
    public var price: Double?
    public var currency: String?
    public var lat: Double?
    public var lng: Double?
    public var details: JSON?
    /// Moves with every edit, but not when the server finds the place on the map.
    public var updatedAt: String?

    public init(id: Int, kind: ItemKind, status: ItemStatus, title: String, startDate: String? = nil, startTime: String? = nil, endDate: String? = nil, endTime: String? = nil,
                location: String? = nil, address: String? = nil, confirmation: String? = nil, notes: String? = nil, price: Double? = nil, currency: String? = nil, lat: Double? = nil, lng: Double? = nil) {
        self.id = id; self.kind = kind; self.status = status; self.title = title; self.startDate = startDate; self.startTime = startTime
        self.endDate = endDate; self.endTime = endTime; self.location = location; self.address = address; self.confirmation = confirmation
        self.notes = notes; self.price = price; self.currency = currency; self.lat = lat; self.lng = lng
    }
}

public struct Photo: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var caption: String?
    public var takenAt: String?
    public var width: Int?
    public var height: Int?
    public var urls: PhotoURLs?
}

public enum DocKind: String, Codable, Sendable, CaseIterable {
    case passport, visa, insurance, other
    /// Shows who somebody is: only while the server's switch is on.
    public var isIdentity: Bool { self == .passport || self == .visa }
    /// The kinds a person can add.
    public static var offered: [DocKind] { allCases.filter { IdentityDocs.on || !$0.isIdentity } }
    public var label: String { switch self { case .passport: Fmt.text("Passport"); case .visa: Fmt.text("Visa"); case .insurance: Fmt.text("Travel insurance"); case .other: Fmt.text("Document") } }
    public var symbol: String { switch self { case .passport: "person.text.rectangle.fill"; case .visa: "checkmark.seal.fill"; case .insurance: "cross.case.fill"; case .other: "doc.fill" } }
}

public enum DocStatus: String, Codable, Sendable, CaseIterable {
    case have, todo, applied
    public var label: String { switch self { case .have: Fmt.text("Have it"); case .todo: Fmt.text("To get"); case .applied: Fmt.text("Applied") } }
}

public struct DocWarning: Codable, Sendable, Hashable { public var level: String; public var text: String }
public struct DocFile: Codable, Sendable, Hashable { public var name: String; public var type: String; public var size: Int; public var url: String }

public struct Document: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var travellerId: Int?
    public var kind: DocKind
    public var label: String?
    public var status: DocStatus
    public var expires: String?
    public var notes: String?
    public var file: DocFile?
    public var warnings: [DocWarning]?
    public var title: String { (label?.isEmpty == false ? label : nil) ?? kind.label }
    /// Still as the trip made it: to get, with no name, date, notes or file.
    public var untouched: Bool {
        status == .todo && (label ?? "").isEmpty && (expires ?? "").isEmpty && (notes ?? "").isEmpty && file == nil
    }
}

public struct Traveller: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var name: String
    public var sort: Int?
    public var userId: Int?
    /// In years, for the outfits and packing quantities; nil for an adult.
    public var age: Int?
    /// Left out of the cost split, as small children often are.
    public var splitOut: Bool?
    public var documents: [Document]

    public init(id: Int, name: String, sort: Int? = nil, userId: Int? = nil, age: Int? = nil, splitOut: Bool? = nil, documents: [Document]) {
        self.id = id; self.name = name; self.sort = sort; self.userId = userId; self.age = age; self.splitOut = splitOut; self.documents = documents
    }

    enum CodingKeys: String, CodingKey { case id, name, sort, userId, age, splitOut, documents }
    /// The server leaves identity documents out while they're off; a trip saved on the phone before that still has them.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        sort = try c.decodeIfPresent(Int.self, forKey: .sort)
        userId = try c.decodeIfPresent(Int.self, forKey: .userId)
        age = try c.decodeIfPresent(Int.self, forKey: .age)
        splitOut = try c.decodeIfPresent(Bool.self, forKey: .splitOut)
        documents = try c.decode([Document].self, forKey: .documents).filter { IdentityDocs.on || !$0.kind.isIdentity }
    }
}

public enum TaskList: String, Codable, Sendable, CaseIterable { case todo, packing }

public struct TripTask: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var tripId: Int?
    public var itemId: Int?
    public var itemTitle: String?
    public var list: TaskList
    public var title: String
    public var notes: String?
    public var dueDate: String?
    public var remindDate: String?
    public var remindTime: String?
    public var remindTz: String?
    public var done: Bool
    public var sort: Int?
    /// Only the person who added it sees it (viewers' own items, or an owner's "Only me").
    public var `private`: Bool?
    public var isPrivate: Bool { `private` ?? false }
    /// Suggested by the AI Concierge for this goal.
    public var goalId: Int?
    /// nil for things people added; "pending", "accepted" or "dismissed" for the Concierge's suggestions.
    public var ai: AIMark?
    /// Why the Concierge suggested it.
    public var aiWhy: String?
    /// A packing item's kind (`PackCategory`), worked out by the server or chosen by someone. Nil for to-dos and from older servers.
    public var category: String? = nil
    /// A suggestion nobody has accepted yet: shown apart, and left out of the counts.
    public var isSuggestion: Bool { ai == .pending }
    public var counts: Bool { ai == nil || ai == .accepted }
}

/// What `POST /api/trips/:id/tasks/suggest` returns: the trip's checklist with the new pending suggestions,
/// how many were added (0 when the list already covers the trip) and when it was suggested.
public struct TaskSuggestions: Codable, Sendable, Hashable {
    public var tasks: [TripTask]
    public var suggested: Int
    public var checklistAiAt: String?
    /// Nothing was asked of the AI: suggested checklists need a plan on this trip.
    public var planRequired: Bool?
    public init(tasks: [TripTask], suggested: Int, checklistAiAt: String? = nil, planRequired: Bool? = nil) { self.tasks = tasks; self.suggested = suggested; self.checklistAiAt = checklistAiAt; self.planRequired = planRequired }
}

/// Where an AI Concierge suggestion stands.
public enum AIMark: String, Codable, Sendable { case pending, accepted, dismissed }

public struct ShopItem: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var title: String
    public var url: String?
    public var store: String?
    public var price: Double?
    public var currency: String?
    public var qty: Int?
    public var who: String?
    public var notes: String?
    public var bought: Bool
    /// Only the person who added it sees it, and it stays out of the trip's budget.
    public var `private`: Bool?
    public var isPrivate: Bool { `private` ?? false }
    public var goalId: Int?
    public var ai: AIMark?
    public var aiWhy: String?
    /// Which shopping list it's on ("Lista dos avós"); nil is the general list.
    public var listId: Int?
    /// Rough weight of one, for the luggage meter.
    public var weightKg: Double?
    public var isSuggestion: Bool { ai == .pending }
    /// In the totals, the budget and "to buy": everything except suggestions not yet accepted.
    public var counts: Bool { ai == nil || ai == .accepted }
}

public struct PassField: Codable, Sendable, Hashable { public var label: String; public var value: String }

public enum CodeFormat: String, Codable, Sendable { case qr = "QRCode", aztec = "Aztec", pdf417 = "PDF417", dataMatrix = "DataMatrix", code128 = "Code128" }

public struct Pass: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var travellerId: Int?
    public var traveller: String?
    public var kind: String?
    public var title: String?
    public var carrier: String?
    public var number: String?
    public var fromCode: String?
    public var fromName: String?
    public var toCode: String?
    public var toName: String?
    public var date: String?
    public var time: String?
    public var boarding: String?
    public var seat: String?
    public var gate: String?
    public var terminal: String?
    public var zone: String?
    public var passenger: String?
    public var confirmation: String?
    public var color: String?
    public var fields: [PassField]?
    public var barcode: String?
    public var barcodeFormat: CodeFormat?
    public var barcodeAlt: String?
    public var image: String?
}

public struct FX: Codable, Sendable, Hashable { public var rate: Double; public var quoted: String? }

public struct TripFull: Codable, Sendable {
    public var trip: Trip
    public var members: [Member]
    public var items: [Item]
    public var photos: [Photo]
    public var travellers: [Traveller]
    public var tasks: [TripTask]
    public var shopping: [ShopItem]?
    public var passes: [Pass]?
    public var fx: FX?
    /// Email invites still waiting for an answer. Only the owner gets them.
    public var invites: [SentInvite]?
    /// AI Concierge goals ("Shopping", "Food"…) with their ranked places.
    public var goals: [Goal]?
    /// Named shopping lists besides the general one.
    public var shopLists: [ShopList]?
    /// The trip's plan and what's left of it; nil while payments are off.
    public var plan: TripPlan? = nil
    /// Rest times and the plans that overlap them (Family.swift); nil from a server without them.
    public var family: FamilyTimes? = nil
    /// Every currency's rate into the trip's (TripRates.swift); nil from a server without it. Read `exchange` instead.
    public var rates: TripRates? = nil
}

// MARK: Sharing

/// The trip's invite code: anyone signed in can join with it until it expires (7 days) or is turned off.
public struct ShareCode: Codable, Sendable, Hashable {
    public var code: String
    public var link: String
    public var role: Role
    public var createdAt: String?
    public var expiresAt: String
    public init(code: String, link: String, role: Role, createdAt: String? = nil, expiresAt: String) {
        self.code = code; self.link = link; self.role = role; self.createdAt = createdAt; self.expiresAt = expiresAt
    }
}

/// An email invite the owner sent, shown as "Invited" in People until they answer.
public struct SentInvite: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var userId: Int?
    public var email: String
    public var name: String
    public var role: Role
    public var createdAt: String?
}

/// Enough of a trip to decide whether to join it.
public struct InviteTrip: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var title: String
    public var destinations: String?
    public var startDate: String?
    public var endDate: String?
    public var ownerName: String?
    /// How many people are on the trip already (owner included).
    public var memberCount: Int?
}

/// An invite waiting for this account, shown as a card on the trips page.
public struct PendingInvite: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var role: Role
    public var createdAt: String?
    public var invitedBy: String
    public var trip: InviteTrip
}

/// What a code opens, shown before joining. `memberRole` is set when this account is already on the trip.
public struct JoinPreview: Codable, Sendable, Hashable {
    public var trip: InviteTrip
    public var role: Role
    public var memberRole: Role?
    public var expiresAt: String?
}

public struct JoinResult: Codable, Sendable, Hashable { public var tripId: Int; public var role: Role; public var joined: Bool? }

public enum ShareCodes {
    static let alphabet = Set("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    /// "lx7k-4p9q", a pasted link (…/j/LX7K4P9Q or …#join=LX7K4P9Q) or a code with spaces all become LX7K4P9Q.
    public static func clean(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        for marker in ["/J/", "#JOIN="] { if let r = s.range(of: marker, options: .backwards) { s = String(s[r.upperBound...]) } }
        return String(s.filter { ($0.isASCII && ($0.isLetter || $0.isNumber)) }.prefix(16))
    }
    /// Whether it can be a code at all (8 letters and digits, no 0/O/1/I), before asking the server.
    public static func looksValid(_ raw: String) -> Bool { let c = clean(raw); return c.count == 8 && c.allSatisfy(alphabet.contains) }
    /// LX7K4P9Q as LX7K-4P9Q, easier to read out.
    public static func display(_ code: String) -> String {
        let c = clean(code)
        guard c.count == 8 else { return c }
        return "\(c.prefix(4))-\(c.suffix(4))"
    }
    /// "View only" or "Can edit", the words the share sheet uses.
    public static func label(_ role: Role) -> String { Fmt.text(role == .viewer ? "View only" : role == .editor ? "Can edit" : "Owner") }
}

public struct BudgetCategory: Codable, Sendable, Hashable, Identifiable { public var id: String; public var budget: Double?; public var spent: Double }

public struct Expense: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var category: String
    public var title: String
    public var date: String?
    public var amount: Double
    public var currency: String
    public var payment: String?
    public var brl: Double?
    public var notes: String?
    public var createdByName: String?
    public var createdBy: Int? = nil
    /// The traveller who paid. Splitting: Split.swift.
    public var paidBy: Int? = nil
    public var split: String? = nil
    public var shares: [ExpenseShare]? = nil
}

public struct BudgetData: Codable, Sendable {
    public var categories: [BudgetCategory]
    public var totalBudget: Double?
    public var totalSpent: Double?
    public var expenses: [Expense]
    /// The trip's currency: every total here, and each expense's `brl`, is in it (despite the name).
    public var currency: String? = nil
    /// Who owes whom (Split.swift). nil from a server without it.
    public var split: SplitInfo? = nil
    /// Booked plans that could be added as expenses.
    public var offers: [BudgetOffer]? = nil
    /// The limit set for the whole trip; nil when there's only limits per category (their sum is then `totalBudget`).
    public var overall: Double? = nil
}

public struct AIProviderInfo: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var label: String
    public var needsKey: Bool
    public var defaultModel: String?
    public var keyUrl: String?
}

public struct AISettings: Codable, Sendable {
    public var provider: String?
    public var model: String?
    public var hasKey: Bool
    public var keyHint: String?
    public var providers: [AIProviderInfo]
}

/// One proposal from Ask AI. Nothing changes on the server until the person taps Apply.
public struct AIAction: Codable, Sendable, Hashable {
    public var type: String
    public var id: Int?
    public var plan: JSON?
    public var changes: JSON?
    public var task: JSON?
    public var item: JSON?

    /// Goes in the list to pick from instead of getting its own Apply.
    public var isPick: Bool { type == "add_task" || type == "add_shopping" }
    public var symbol: String {
        switch type {
        case "add_plan", "update_plan": "calendar.badge.plus"
        case "add_task": "checklist"
        case "add_shopping": "bag.fill"
        default: "sparkles"
        }
    }
}

public struct ChatMessage: Codable, Sendable, Hashable, Identifiable {
    public var id = UUID()
    public var role: String
    public var content: String
    public var actions: [AIAction]
    public var applied: Set<Int>
    /// The suggested tasks as the person left them, so closing Ask keeps the choices. Never sent with the conversation.
    public var picks: [TaskPick] { get { picked ?? [TaskPick](suggested: actions) } set { picked = newValue } }
    /// Optional, so planner chats saved by older versions still open.
    var picked: [TaskPick]?
    /// How to take back each applied change to a plan, by its place in `actions`.
    public var undo: [Int: PlanUndo]?
    public init(role: String, content: String, actions: [AIAction] = [], applied: Set<Int> = []) {
        self.role = role; self.content = content; self.actions = actions; self.applied = applied
    }
}

public struct AskReply: Codable, Sendable { public var reply: String; public var actions: [AIAction]?; public var provider: String?; public var model: String? }

public struct PairResult: Codable, Sendable { public var token: String; public var user: User }

/// What `DELETE /api/me` reports: trips deleted with the account and trips handed to another member.
public struct DeleteAccountResult: Codable, Sendable, Equatable {
    public var ok: Bool?
    public var deletedTrips: Int
    public var transferredTrips: Int
    public init(ok: Bool? = true, deletedTrips: Int, transferredTrips: Int) { self.ok = ok; self.deletedTrips = deletedTrips; self.transferredTrips = transferredTrips }
}

// MARK: AI Concierge

public enum GoalKind: String, Codable, Sendable, CaseIterable { case shopping, food, kids, sights, outdoors, custom }
public enum GoalStatus: String, Codable, Sendable { case new, working, ready, empty, error }

public struct GoalPrefs: Codable, Sendable, Hashable {
    public var budgetBrl: Double?
    public var radiusKm: Double
    public var kidFriendly: Bool
    public var types: [String]
    public var stores: [String]
    public var mustHaves: String
    /// Extra 23 kg bags for what's bought (shopping goals).
    public var bags: Int
    public init(budgetBrl: Double? = nil, radiusKm: Double = 5, kidFriendly: Bool = true, types: [String] = [], stores: [String] = [], mustHaves: String = "", bags: Int = 0) {
        self.budgetBrl = budgetBrl; self.radiusKm = radiusKm; self.kidFriendly = kidFriendly; self.types = types; self.stores = stores; self.mustHaves = mustHaves; self.bags = bags
    }
}

public struct GoalOrigin: Codable, Sendable, Hashable {
    public var lat: Double
    public var lng: Double
    public var label: String
    /// "hotel" or "city" (its centre).
    public var from: String
}

public struct GoalPlace: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var goalId: Int?
    public var name: String
    public var category: String?
    public var brand: String?
    public var lat: Double
    public var lng: Double
    public var address: String?
    public var hours: String?
    public var website: String?
    public var distanceKm: Double?
    /// 1 to 4 ($ to $$$$) when the AI could tell.
    public var priceLevel: Int?
    /// How well it fits the goal, 1 to 99.
    public var fit: Int
    public var reasons: [String]
    public var rank: Int?
    /// The plan made from it with Add to day.
    public var itemId: Int?
    public var dismissed: Bool
}

public struct GoalTotals: Codable, Sendable, Hashable {
    public var pendingItems: Int
    public var acceptedItems: Int
    public var pendingTasks: Int
    public var acceptedTasks: Int
    public var usd: Double
    public var brl: Double
    public var weightKg: Double
    public var bagKg: Double
    public init(pendingItems: Int = 0, acceptedItems: Int = 0, pendingTasks: Int = 0, acceptedTasks: Int = 0, usd: Double = 0, brl: Double = 0, weightKg: Double = 0, bagKg: Double = 0) {
        self.pendingItems = pendingItems; self.acceptedItems = acceptedItems; self.pendingTasks = pendingTasks; self.acceptedTasks = acceptedTasks
        self.usd = usd; self.brl = brl; self.weightKg = weightKg; self.bagKg = bagKg
    }
}

public struct GuidanceLink: Codable, Sendable, Hashable { public var label: String; public var url: String }
/// Customs and baggage pointers for a shopping goal (links to the official pages, never advice).
public struct GoalGuidance: Codable, Sendable, Hashable { public var title: String; public var disclaimer: String; public var links: [GuidanceLink] }

/// An AI Concierge goal: the best places for it near the hotel, ranked by fit, and suggested things to buy and do.
public struct Goal: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var tripId: Int?
    public var kind: GoalKind
    public var title: String
    public var prompt: String
    public var prefs: GoalPrefs
    /// "en" or "pt": the app's language, or the prompt's.
    public var lang: String?
    public var status: GoalStatus
    /// What the search is doing now ("Finding places on the map…").
    public var step: String?
    public var error: String?
    public var origin: GoalOrigin?
    public var note: String?
    /// "ai" when the AI ranked the places; otherwise the plain score.
    public var rankedBy: String?
    public var searchedAt: String?
    public var totals: GoalTotals
    public var guidance: GoalGuidance?
    public var attribution: String?
    public var places: [GoalPlace]?

    public var livePlaces: [GoalPlace] { (places ?? []).filter { !$0.dismissed } }
    public var isWorking: Bool { status == .working || status == .new }
    /// Ranked by an AI model ("builtin" or the account's own); "map" is the plain score without AI.
    public var byAI: Bool { rankedBy != nil && rankedBy != "map" }
}

public struct ShopList: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var tripId: Int?
    public var name: String
    public var sort: Int?
}

/// What a change to a goal's places hands back: the goal and the lists its suggestions live on.
public struct GoalChange: Codable, Sendable { public var goal: Goal; public var shopping: [ShopItem]?; public var tasks: [TripTask]? }
/// After deleting a goal: the trip's goals, and the lists without its pending suggestions.
public struct GoalsLeft: Codable, Sendable { public var goals: [Goal]; public var shopping: [ShopItem]?; public var tasks: [TripTask]? }
/// After Add to day: the goal and the new plan.
public struct GoalScheduled: Codable, Sendable { public var goal: Goal; public var item: Item }
public struct ShopListsChange: Codable, Sendable { public var shopLists: [ShopList]; public var shopping: [ShopItem]? }
