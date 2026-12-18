import Foundation

/// One place in an AI trip draft. Costs are the AI's estimate in R$; the map position is filled in on the phone.
public struct PlanPlace: Codable, Sendable, Hashable {
    public var name: String
    public var kind: String
    public var area: String
    public var time: String?
    public var durationMin: Int?
    public var why: String
    public var estCostBrl: Double?
    public var lat: Double?
    public var lng: Double?
    public var address: String?

    public init(name: String, kind: String = "activity", area: String = "", time: String? = nil, durationMin: Int? = nil, why: String = "",
                estCostBrl: Double? = nil, lat: Double? = nil, lng: Double? = nil, address: String? = nil) {
        self.name = name; self.kind = kind; self.area = area; self.time = time; self.durationMin = durationMin; self.why = why
        self.estCostBrl = estCostBrl; self.lat = lat; self.lng = lng; self.address = address
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "activity"
        area = try c.decodeIfPresent(String.self, forKey: .area) ?? ""
        time = try c.decodeIfPresent(String.self, forKey: .time)
        durationMin = (try? c.decodeIfPresent(Int.self, forKey: .durationMin)) ?? (try? c.decodeIfPresent(Double.self, forKey: .durationMin)).flatMap { $0.map { Int($0.rounded()) } }
        why = try c.decodeIfPresent(String.self, forKey: .why) ?? ""
        estCostBrl = try c.decodeIfPresent(Double.self, forKey: .estCostBrl)
        lat = try c.decodeIfPresent(Double.self, forKey: .lat)
        lng = try c.decodeIfPresent(Double.self, forKey: .lng)
        address = try c.decodeIfPresent(String.self, forKey: .address)
    }
}

public struct PlanDay: Codable, Sendable, Hashable {
    public var date: String?
    public var title: String
    public var places: [PlanPlace]
    public init(date: String?, title: String, places: [PlanPlace]) { self.date = date; self.title = title; self.places = places }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        places = try c.decodeIfPresent([PlanPlace].self, forKey: .places) ?? []
    }
}

/// Something the family wants from the trip ("Shopping: kids' clothes at the outlets"). Create trip turns each
/// one into an AI Concierge goal, and its search starts at once.
public struct PlanGoal: Codable, Sendable, Hashable {
    /// shopping, food, kids, sights, outdoors or custom.
    public var kind: String
    public var title: String
    public var prompt: String
    /// Map types to search ("mall", "shows"…); empty lets the server pick.
    public var types: [String]

    public init(kind: String, title: String, prompt: String = "", types: [String] = []) {
        self.kind = kind; self.title = title; self.prompt = prompt; self.types = types
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "custom"
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        prompt = try c.decodeIfPresent(String.self, forKey: .prompt) ?? ""
        types = (try? c.decodeIfPresent([String].self, forKey: .types)) ?? []
    }
}

/// What the planner knows so far and the day-by-day draft. Nothing is saved until Create trip.
public struct PlanDraft: Codable, Sendable, Hashable {
    public var title: String
    public var destination: String
    public var startDate: String?
    public var endDate: String?
    /// "2027-05" when only the month is known (dates still to set); the days then have no dates.
    public var month: String?
    /// How many nights, when only the month (or "flexible") is known.
    public var nights: Int?
    public var travelers: Int?
    public var kids: String
    public var budgetBrl: Double?
    public var pace: String?
    public var interests: [String]
    /// What the AI Concierge will search for once the trip is created.
    public var goals: [PlanGoal]
    public var days: [PlanDay]

    public init(title: String = "", destination: String = "", startDate: String? = nil, endDate: String? = nil, travelers: Int? = nil, kids: String = "",
                budgetBrl: Double? = nil, pace: String? = nil, interests: [String] = [], goals: [PlanGoal] = [], days: [PlanDay] = [], month: String? = nil, nights: Int? = nil) {
        self.month = month; self.nights = nights
        self.title = title; self.destination = destination; self.startDate = startDate; self.endDate = endDate; self.travelers = travelers
        self.kids = kids; self.budgetBrl = budgetBrl; self.pace = pace; self.interests = interests; self.goals = goals; self.days = days
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        destination = try c.decodeIfPresent(String.self, forKey: .destination) ?? ""
        startDate = try c.decodeIfPresent(String.self, forKey: .startDate)
        endDate = try c.decodeIfPresent(String.self, forKey: .endDate)
        month = (try? c.decodeIfPresent(String.self, forKey: .month)) ?? nil
        nights = (try? c.decodeIfPresent(Int.self, forKey: .nights)) ?? nil
        travelers = (try? c.decodeIfPresent(Int.self, forKey: .travelers)) ?? nil
        kids = try c.decodeIfPresent(String.self, forKey: .kids) ?? ""
        budgetBrl = try c.decodeIfPresent(Double.self, forKey: .budgetBrl)
        pace = try c.decodeIfPresent(String.self, forKey: .pace)
        interests = try c.decodeIfPresent([String].self, forKey: .interests) ?? []
        goals = (try? c.decodeIfPresent([PlanGoal].self, forKey: .goals)) ?? []
        days = try c.decodeIfPresent([PlanDay].self, forKey: .days) ?? []
    }

    /// "22 Apr – 2 May", or "May 2027 · dates to set" when only the month is known.
    public var dates: String { Fmt.tripDates(startDate, endDate, month: month) }

    public var placeCount: Int { days.reduce(0) { $0 + $1.places.count } }
    /// The AI's estimated cost of every place, in R$.
    public var estimatedTotal: Double { days.flatMap(\.places).reduce(0) { $0 + ($1.estCostBrl ?? 0) } }

    /// The draft as the server expects it (snake_case keys).
    public var json: JSON {
        let e = JSONEncoder(); e.keyEncodingStrategy = .convertToSnakeCase
        return (try? JSONDecoder().decode(JSON.self, from: e.encode(self))) ?? .null
    }
}

public struct PlanReply: Codable, Sendable {
    public var reply: String
    /// Always there as a text fallback; hidden while `ui` is drawn.
    public var chips: [String]?
    /// The chips are tick boxes (pick all that apply, or Other with a few words), not single answers.
    public var multi: Bool?
    /// The message wasn't about the trip, so the planner steered back to it and changed nothing.
    public var offTopic: Bool?
    public var draft: PlanDraft?
    public var provider: String?
    public var model: String?
    /// What the question is about: vibe, who, where, when, budget, pace, interests, followup or none.
    public var ask: String?
    /// A widget for this question (who's going, when, budget). Nil, or a kind this app doesn't know: the chips.
    public var ui: PlanUI?
    /// The trip brief so far (newer servers). Kept with the chat and sent back next turn.
    public var brief: PlanBrief?
    /// Topics the planner just filled in itself ("✎ Assumed: May · 5 nights").
    public var assumed: [String]?

    public init(reply: String, chips: [String]? = nil, multi: Bool? = nil, offTopic: Bool? = nil, draft: PlanDraft? = nil, provider: String? = nil, model: String? = nil,
                ask: String? = nil, ui: PlanUI? = nil, brief: PlanBrief? = nil, assumed: [String]? = nil) {
        self.reply = reply; self.chips = chips; self.multi = multi; self.offTopic = offTopic; self.draft = draft; self.provider = provider; self.model = model
        self.ask = ask; self.ui = ui; self.brief = brief; self.assumed = assumed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reply = try c.decodeIfPresent(String.self, forKey: .reply) ?? ""
        chips = try c.decodeIfPresent([String].self, forKey: .chips)
        multi = try c.decodeIfPresent(Bool.self, forKey: .multi)
        offTopic = try c.decodeIfPresent(Bool.self, forKey: .offTopic)
        draft = try c.decodeIfPresent(PlanDraft.self, forKey: .draft)
        provider = try c.decodeIfPresent(String.self, forKey: .provider)
        model = try c.decodeIfPresent(String.self, forKey: .model)
        ask = (try? c.decodeIfPresent(String.self, forKey: .ask)) ?? nil
        // A widget this app can't draw, or a broken one, falls back to the chips.
        ui = (try? c.decodeIfPresent(PlanUI.self, forKey: .ui)) ?? nil
        brief = (try? c.decodeIfPresent(PlanBrief.self, forKey: .brief)) ?? nil
        assumed = (try? c.decodeIfPresent([String].self, forKey: .assumed)) ?? nil
    }
}

// MARK: Trip brief and widgets (planner v2)

/// One chip of the trip brief: a topic, its title and label (already in the app's language) and what the planner knows.
public struct BriefItem: Sendable, Hashable, Identifiable {
    public var topic: String
    public var title: String
    /// known (✓), assumed (✎), skipped (–) or unknown (?).
    public var state: String
    public var label: String
    public var id: String { topic }
    public init(topic: String, title: String, state: String, label: String = "") { self.topic = topic; self.title = title; self.state = state; self.label = label }
}

/// The planner's trip brief. The server owns it: the app draws `items` and sends the whole thing back,
/// untouched, on the next turn. Encodes as the server's JSON, so it is kept with the chat as it came.
public struct PlanBrief: Codable, Sendable, Hashable {
    public var raw: JSON
    public var items: [BriefItem]

    public init(raw: JSON) {
        self.raw = raw
        if case .array(let list)? = raw["items"] {
            items = list.compactMap { i in
                guard let topic = i["topic"]?.string, !topic.isEmpty else { return nil }
                return BriefItem(topic: topic, title: i["title"]?.string ?? topic.capitalized, state: i["state"]?.string ?? "unknown", label: i["label"]?.string ?? "")
            }
        } else { items = [] }
    }

    public init(from decoder: Decoder) throws {
        let raw = try JSON(from: decoder)
        guard raw.object != nil else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "brief is not an object")) }
        self.init(raw: raw)
    }

    public func encode(to encoder: Encoder) throws { try raw.encode(to: encoder) }
}

/// A widget the planner asks with (the server fills its data). Unknown kinds don't decode, so the chips show instead.
public enum PlanUI: Codable, Sendable, Hashable {
    case who(Who)
    case when(When)
    case budget(Budget)

    /// W6: adults, kids (2–17, one age each) and babies.
    public struct Who: Codable, Sendable, Hashable {
        public var adults: Int
        public var kids: Int
        public var babies: Int
        public var ages: [Int]
        public init(adults: Int = 2, kids: Int = 0, babies: Int = 0, ages: [Int] = []) { self.adults = adults; self.kids = kids; self.babies = babies; self.ages = ages }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            adults = PlanUI.int(c, .adults) ?? 2; kids = PlanUI.int(c, .kids) ?? 0; babies = PlanUI.int(c, .babies) ?? 0
            ages = (try? c.decodeIfPresent([Int].self, forKey: .ages)) ?? []
        }
    }

    /// W3: a month from the next twelve (or flexible, or exact dates) and how many nights.
    public struct When: Codable, Sendable, Hashable {
        public struct Month: Codable, Sendable, Hashable { public var value: String; public var label: String
            public init(value: String, label: String) { self.value = value; self.label = label } }
        public var months: [Month]
        public var month: String?
        public var nights: Int
        public var min: Int
        public var max: Int
        /// month, flexible or dates.
        public var mode: String
        public init(months: [Month], month: String? = nil, nights: Int = 5, min: Int = 1, max: Int = 30, mode: String = "month") {
            self.months = months; self.month = month; self.nights = nights; self.min = min; self.max = max; self.mode = mode
        }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            months = (try? c.decodeIfPresent([Month].self, forKey: .months)) ?? []
            month = (try? c.decodeIfPresent(String.self, forKey: .month)) ?? nil
            min = Swift.max(1, PlanUI.int(c, .min) ?? 1)
            max = Swift.max(min, PlanUI.int(c, .max) ?? 30)
            nights = Swift.min(max, Swift.max(min, PlanUI.int(c, .nights) ?? 5))
            mode = (try? c.decodeIfPresent(String.self, forKey: .mode)) ?? "month"
        }
    }

    /// W4: an amount in the trip's currency, for the whole trip or per person, with three levels.
    public struct Budget: Codable, Sendable, Hashable {
        public struct Levels: Codable, Sendable, Hashable { public var budget: Double; public var comfortable: Double; public var premium: Double
            public init(budget: Double, comfortable: Double, premium: Double) { self.budget = budget; self.comfortable = comfortable; self.premium = premium } }
        public struct Range: Codable, Sendable, Hashable { public var low: Double; public var high: Double
            public init(low: Double, high: Double) { self.low = low; self.high = high } }
        public var currency: String
        /// trip or person.
        public var scope: String
        public var amount: Double
        public var min: Double
        public var max: Double
        public var step: Double
        public var travellers: Int
        public var nights: Int
        public var levels: Levels?
        /// The AI's estimate of what such a trip usually costs; nil when there is none.
        public var typical: Range?
        public init(currency: String, scope: String = "trip", amount: Double, min: Double, max: Double, step: Double, travellers: Int, nights: Int, levels: Levels? = nil, typical: Range? = nil) {
            self.currency = currency; self.scope = scope; self.amount = amount; self.min = min; self.max = max; self.step = step
            self.travellers = travellers; self.nights = nights; self.levels = levels; self.typical = typical
        }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            currency = (try? c.decodeIfPresent(String.self, forKey: .currency)) ?? "BRL"
            scope = (try? c.decodeIfPresent(String.self, forKey: .scope)) == "person" ? "person" : "trip"
            min = (try? c.decodeIfPresent(Double.self, forKey: .min)) ?? 0
            max = (try? c.decodeIfPresent(Double.self, forKey: .max)) ?? 0
            guard max > min else { throw DecodingError.dataCorruptedError(forKey: .max, in: c, debugDescription: "empty budget range") }
            step = Swift.max(1, (try? c.decodeIfPresent(Double.self, forKey: .step)) ?? 1)
            amount = Swift.min(max, Swift.max(min, (try? c.decodeIfPresent(Double.self, forKey: .amount)) ?? min))
            travellers = Swift.max(1, PlanUI.int(c, .travellers) ?? 2)
            nights = PlanUI.int(c, .nights) ?? 5
            levels = (try? c.decodeIfPresent(Levels.self, forKey: .levels)) ?? nil
            typical = (try? c.decodeIfPresent(Range.self, forKey: .typical)) ?? nil
        }
    }

    enum Keys: String, CodingKey { case type, props }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "who": self = .who(try c.decode(Who.self, forKey: .props))
        case "when":
            let w = try c.decode(When.self, forKey: .props)
            guard !w.months.isEmpty else { throw DecodingError.dataCorruptedError(forKey: .props, in: c, debugDescription: "no months") }
            self = .when(w)
        case "budget": self = .budget(try c.decode(Budget.self, forKey: .props))
        default: throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "unknown widget")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .who(let p): try c.encode("who", forKey: .type); try c.encode(p, forKey: .props)
        case .when(let p): try c.encode("when", forKey: .type); try c.encode(p, forKey: .props)
        case .budget(let p): try c.encode("budget", forKey: .type); try c.encode(p, forKey: .props)
        }
    }

    public var topic: String {
        switch self { case .who: "who"; case .when: "when"; case .budget: "budget" }
    }

    /// A whole number, whether the JSON wrote 2 or 2.0.
    static func int<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ k: K) -> Int? {
        if let n = try? c.decodeIfPresent(Int.self, forKey: k) { return n }
        if let d = try? c.decodeIfPresent(Double.self, forKey: k), d.isFinite { return Int(d.rounded()) }
        return nil
    }
}

/// The structured value of a widget tap, sent with its readable line as the user message.
public struct PlanAnswer: Sendable, Hashable {
    public var topic: String
    public var fields: [String: JSON]
    public init(topic: String, fields: [String: JSON] = [:]) { self.topic = topic; self.fields = fields }

    /// "I don't know" (or "Skip, suggest one"): an answer with no value.
    public static func dontKnow(_ topic: String) -> PlanAnswer { PlanAnswer(topic: topic, fields: ["dontknow": true]) }
    public static func who(adults: Int, kids: Int, babies: Int, ages: [Int]) -> PlanAnswer {
        PlanAnswer(topic: "who", fields: ["adults": .number(Double(adults)), "kids": .number(Double(kids)), "babies": .number(Double(babies)),
                                          "ages": .array(ages.prefix(kids).map { .number(Double($0)) })])
    }
    public static func month(_ ym: String, nights: Int) -> PlanAnswer { PlanAnswer(topic: "when", fields: ["month": .string(ym), "nights": .number(Double(nights))]) }
    public static func flexible(nights: Int) -> PlanAnswer { PlanAnswer(topic: "when", fields: ["flexible": true, "nights": .number(Double(nights))]) }
    public static func dates(start: String, end: String) -> PlanAnswer { PlanAnswer(topic: "when", fields: ["start_date": .string(start), "end_date": .string(end)]) }
    public static func budget(amount: Double, perPerson: Bool) -> PlanAnswer {
        PlanAnswer(topic: "budget", fields: ["amount": .number(amount.rounded()), "scope": .string(perPerson ? "person" : "trip")])
    }

    public var json: JSON { .object(fields.merging(["topic": .string(topic)]) { $1 }) }
}
