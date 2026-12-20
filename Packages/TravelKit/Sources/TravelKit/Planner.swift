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
    /// A must-see the person picked (board 5): "pin" (searched for) or "like" (♥ on a suggestion); nil for the AI's own.
    public var must: String?
    /// Which meal a food place is for: breakfast, lunch, dinner or snack (servers from TestFlight round 1 on).
    public var meal: String?

    public init(name: String, kind: String = "activity", area: String = "", time: String? = nil, durationMin: Int? = nil, why: String = "",
                estCostBrl: Double? = nil, lat: Double? = nil, lng: Double? = nil, address: String? = nil, must: String? = nil, meal: String? = nil) {
        self.name = name; self.kind = kind; self.area = area; self.time = time; self.durationMin = durationMin; self.why = why
        self.estCostBrl = estCostBrl; self.lat = lat; self.lng = lng; self.address = address; self.must = must; self.meal = meal
    }

    /// The meals a place can be for; anything else from the server is left out.
    public static let meals = ["breakfast", "lunch", "dinner", "snack"]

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
        must = ((try? c.decodeIfPresent(String.self, forKey: .must)) ?? nil).flatMap { ["pin", "like"].contains($0) ? $0 : nil }
        meal = ((try? c.decodeIfPresent(String.self, forKey: .meal)) ?? nil).flatMap { Self.meals.contains($0) ? $0 : nil }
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
    /// The currency the days' costs are in (the trip's, chosen by the server); nil from older servers, which priced in R$.
    public var currency: String?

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
        currency = (try? c.decodeIfPresent(String.self, forKey: .currency)) ?? nil
    }

    /// "22 Apr – 2 May", or "May 2027 · dates to set" when only the month is known.
    public var dates: String { Fmt.tripDates(startDate, endDate, month: month) }

    public var placeCount: Int { days.reduce(0) { $0 + $1.places.count } }
    /// The AI's estimated cost of every place, in `currency`.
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

    /// A list that doesn't fit a chip, like the server's: "Shopping +2".
    public static func short(_ list: [String]) -> String {
        list.joined(separator: ", ").count <= 24 || list.count < 2 ? list.joined(separator: ", ") : "\(list[0]) +\(list.count - 1)"
    }

    /// The brief with an answer just sent shown as known (✓) before the server says so; only what's drawn changes,
    /// `raw` still goes back untouched. A topic the brief doesn't have is left out.
    public func marking(_ topic: String, label: String) -> PlanBrief {
        var b = self
        if let i = b.items.firstIndex(where: { $0.topic == topic }) { b.items[i].state = "known"; b.items[i].label = label }
        return b
    }
}

/// A widget the planner asks with (the server fills its data). Unknown kinds don't decode, so the chips show instead.
public enum PlanUI: Codable, Sendable, Hashable {
    case who(Who)
    case when(When)
    case budget(Budget)
    case compare(Compare)
    case tiles(Tiles)
    /// W12a: places the person already wants to see (search box, 📌 pills, free-text wishes).
    case mustPick(MustPick)
    /// W12b: about five suggested places, one card at a time (Skip / ♥ Interested), then the recap.
    case mustCards(MustCards)

    /// A tick box or tile the server names: its id goes back, its label (in the app's language) is shown.
    public struct Option: Codable, Sendable, Hashable, Identifiable {
        public var id: String
        public var label: String
        public init(id: String, label: String) { self.id = id; self.label = label }
    }

    /// W6: adults, kids (2–17, one age each) and babies, and what the plan should allow for (naps, a stroller…).
    public struct Who: Codable, Sendable, Hashable {
        public var adults: Int
        public var kids: Int
        public var babies: Int
        public var ages: [Int]
        /// The ids ticked so far.
        public var needs: [String]
        public var needsTitle: String?
        public var needOptions: [Option]
        public init(adults: Int = 2, kids: Int = 0, babies: Int = 0, ages: [Int] = [], needs: [String] = [], needsTitle: String? = nil, needOptions: [Option] = []) {
            self.adults = adults; self.kids = kids; self.babies = babies; self.ages = ages
            self.needs = needs; self.needsTitle = needsTitle; self.needOptions = needOptions
        }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            adults = PlanUI.int(c, .adults) ?? 2; kids = PlanUI.int(c, .kids) ?? 0; babies = PlanUI.int(c, .babies) ?? 0
            ages = (try? c.decodeIfPresent([Int].self, forKey: .ages)) ?? []
            needs = (try? c.decodeIfPresent([String].self, forKey: .needs)) ?? []
            needsTitle = (try? c.decodeIfPresent(String.self, forKey: .needsTitle)) ?? nil
            needOptions = ((try? c.decodeIfPresent([Option].self, forKey: .needOptions)) ?? nil)?.filter { !$0.id.isEmpty && !$0.label.isEmpty } ?? []
        }
    }

    /// W3: a month from the next twelve (or flexible, or exact dates) and how many nights.
    public struct When: Codable, Sendable, Hashable {
        public struct Month: Codable, Sendable, Hashable { public var value: String; public var label: String
            public init(value: String, label: String) { self.value = value; self.label = label } }
        public var months: [Month]
        public var month: String?
        /// Months already picked when several can be (`multi`); the AI compares them before drafting.
        public var selected: [String]
        public var multi: Bool
        public var nights: Int
        public var min: Int
        public var max: Int
        /// month, flexible or dates.
        public var mode: String
        /// Exact dates already given ("YYYY-MM-DD"), when the widget opens again to change them.
        public var start: String?
        public var end: String?
        /// The most months that can be picked at once.
        public static let maxPicks = 6
        public init(months: [Month], month: String? = nil, selected: [String] = [], multi: Bool = false, nights: Int = 5, min: Int = 1, max: Int = 30, mode: String = "month",
                    start: String? = nil, end: String? = nil) {
            self.months = months; self.month = month; self.selected = selected; self.multi = multi; self.nights = nights; self.min = min; self.max = max; self.mode = mode
            self.start = start; self.end = end
        }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            months = (try? c.decodeIfPresent([Month].self, forKey: .months)) ?? []
            month = (try? c.decodeIfPresent(String.self, forKey: .month)) ?? nil
            selected = (try? c.decodeIfPresent([String].self, forKey: .selected)) ?? []
            multi = (try? c.decodeIfPresent(Bool.self, forKey: .multi)) ?? false
            min = Swift.max(1, PlanUI.int(c, .min) ?? 1)
            max = Swift.max(min, PlanUI.int(c, .max) ?? 30)
            nights = Swift.min(max, Swift.max(min, PlanUI.int(c, .nights) ?? 5))
            mode = (try? c.decodeIfPresent(String.self, forKey: .mode)) ?? "month"
            start = (try? c.decodeIfPresent(String.self, forKey: .start)) ?? nil
            end = (try? c.decodeIfPresent(String.self, forKey: .end)) ?? nil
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
        /// Currencies the switcher offers (the expense-splitting list) and roughly how many of each make one US dollar.
        public var currencies: [String]
        public var rates: [String: Double]
        public init(currency: String, scope: String = "trip", amount: Double, min: Double, max: Double, step: Double, travellers: Int, nights: Int, levels: Levels? = nil, typical: Range? = nil,
                    currencies: [String] = [], rates: [String: Double] = [:]) {
            self.currency = currency; self.scope = scope; self.amount = amount; self.min = min; self.max = max; self.step = step
            self.travellers = travellers; self.nights = nights; self.levels = levels; self.typical = typical
            self.currencies = currencies; self.rates = rates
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
            let rates = ((try? c.decodeIfPresent([String: Double].self, forKey: .rates)) ?? nil)?.filter { $0.value > 0 && $0.value.isFinite } ?? [:]
            // Only currencies it can convert to (the one in use always stays).
            let list = ((try? c.decodeIfPresent([String].self, forKey: .currencies)) ?? nil) ?? []
            let current = currency
            self.rates = rates
            currencies = list.filter { $0 == current || rates[$0] != nil }
        }

        /// Whether the switcher can turn amounts into `other`.
        public func canConvert(to other: String) -> Bool { rates[currency] != nil && rates[other] != nil }

        /// The same widget in another currency: every amount converted with the rough rates and rounded to nice numbers.
        public func converted(to other: String) -> Budget {
            guard other != currency, let from = rates[currency], let to = rates[other] else { return self }
            let k = to / from
            func r(_ v: Double) -> Double { BudgetScale.nice(v * k) }
            var b = self
            b.currency = other
            b.min = r(min); b.max = Swift.max(r(max), r(min) + 1); b.amount = Swift.min(b.max, Swift.max(b.min, r(amount)))
            b.step = Swift.max(1, BudgetScale.step(for: b.amount))
            b.levels = levels.map { Levels(budget: r($0.budget), comfortable: r($0.comfortable), premium: r($0.premium)) }
            b.typical = typical.map { Range(low: r($0.low), high: r($0.high)) }
            return b
        }
    }

    /// Several months side by side (estimates) before one is confirmed: weather, crowds and prices, one suggested.
    public struct Compare: Codable, Sendable, Hashable {
        public struct Row: Codable, Sendable, Hashable, Identifiable {
            public var value: String
            public var label: String
            public var weather: String?
            public var crowds: String?
            public var price: String?
            public var suggested: Bool
            public var id: String { value }
            public init(value: String, label: String, weather: String? = nil, crowds: String? = nil, price: String? = nil, suggested: Bool = false) {
                self.value = value; self.label = label; self.weather = weather; self.crowds = crowds; self.price = price; self.suggested = suggested
            }
            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                value = try c.decode(String.self, forKey: .value)
                label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? value
                weather = (try? c.decodeIfPresent(String.self, forKey: .weather)) ?? nil
                crowds = (try? c.decodeIfPresent(String.self, forKey: .crowds)) ?? nil
                price = (try? c.decodeIfPresent(String.self, forKey: .price)) ?? nil
                suggested = (try? c.decodeIfPresent(Bool.self, forKey: .suggested)) ?? false
            }
        }
        public var rows: [Row]
        public var nights: Int
        /// Always true from the server: everything here is an estimate, and says so.
        public var estimates: Bool
        public var title: String
        public init(rows: [Row], nights: Int = 5, estimates: Bool = true, title: String = "") { self.rows = rows; self.nights = nights; self.estimates = estimates; self.title = title }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            rows = ((try? c.decodeIfPresent([FailableRow].self, forKey: .rows)) ?? nil)?.compactMap(\.row) ?? []
            nights = PlanUI.int(c, .nights) ?? 5
            estimates = (try? c.decodeIfPresent(Bool.self, forKey: .estimates)) ?? true
            title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        }
        struct FailableRow: Decodable { var row: Row?; init(from decoder: Decoder) throws { row = try? Row(from: decoder) } }
    }

    /// Icon tiles to tick (the trip's vibe, or what to do there), with "You choose" and, for the vibe, "Inspire me".
    public struct Tiles: Codable, Sendable, Hashable {
        /// vibe or interests.
        public var topic: String
        public var options: [Option]
        public var selected: [String]
        public var multi: Bool
        public var choose: String?
        public var inspire: String?
        public init(topic: String, options: [Option], selected: [String] = [], multi: Bool = true, choose: String? = nil, inspire: String? = nil) {
            self.topic = topic; self.options = options; self.selected = selected; self.multi = multi; self.choose = choose; self.inspire = inspire
        }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            topic = (try? c.decodeIfPresent(String.self, forKey: .topic)) ?? "interests"
            options = ((try? c.decodeIfPresent([Option].self, forKey: .options)) ?? nil)?.filter { !$0.id.isEmpty && !$0.label.isEmpty } ?? []
            selected = (try? c.decodeIfPresent([String].self, forKey: .selected)) ?? []
            multi = (try? c.decodeIfPresent(Bool.self, forKey: .multi)) ?? true
            choose = (try? c.decodeIfPresent(String.self, forKey: .choose)) ?? nil
            inspire = (try? c.decodeIfPresent(String.self, forKey: .inspire)) ?? nil
        }
    }

    /// W12a's props: the pins so far and every label, already in the person's language.
    public struct MustPick: Codable, Sendable, Hashable {
        public var destination: String
        public var pins: [MustPlace]
        public var labels: MustLabels
        public init(destination: String, pins: [MustPlace] = [], labels: MustLabels) { self.destination = destination; self.pins = pins; self.labels = labels }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            destination = (try? c.decodeIfPresent(String.self, forKey: .destination)) ?? ""
            pins = MustPlace.list(c, .pins)
            labels = (try? c.decodeIfPresent(MustLabels.self, forKey: .labels)) ?? MustLabels()
        }
    }

    /// W12b's props: this round's cards, and the pins, likes and skips so far (for the recap).
    public struct MustCards: Codable, Sendable, Hashable {
        public var destination: String
        public var days: Int
        public var cards: [MustPlace]
        public var pins: [MustPlace]
        public var liked: [MustPlace]
        public var skipped: [MustPlace]
        public var labels: MustLabels
        public init(destination: String, days: Int, cards: [MustPlace], pins: [MustPlace] = [], liked: [MustPlace] = [], skipped: [MustPlace] = [], labels: MustLabels) {
            self.destination = destination; self.days = days; self.cards = cards; self.pins = pins; self.liked = liked; self.skipped = skipped; self.labels = labels
        }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            destination = (try? c.decodeIfPresent(String.self, forKey: .destination)) ?? ""
            days = Swift.max(1, PlanUI.int(c, .days) ?? 1)
            cards = MustPlace.list(c, .cards); pins = MustPlace.list(c, .pins)
            liked = MustPlace.list(c, .liked); skipped = MustPlace.list(c, .skipped)
            labels = (try? c.decodeIfPresent(MustLabels.self, forKey: .labels)) ?? MustLabels()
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
        case "compare":
            let p = try c.decode(Compare.self, forKey: .props)
            guard !p.rows.isEmpty else { throw DecodingError.dataCorruptedError(forKey: .props, in: c, debugDescription: "no months to compare") }
            self = .compare(p)
        case "tiles":
            let p = try c.decode(Tiles.self, forKey: .props)
            guard !p.options.isEmpty else { throw DecodingError.dataCorruptedError(forKey: .props, in: c, debugDescription: "no tiles") }
            self = .tiles(p)
        case "mustsee_pick": self = .mustPick(try c.decode(MustPick.self, forKey: .props))
        case "mustsee_cards": self = .mustCards(try c.decode(MustCards.self, forKey: .props))
        default: throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "unknown widget")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .who(let p): try c.encode("who", forKey: .type); try c.encode(p, forKey: .props)
        case .when(let p): try c.encode("when", forKey: .type); try c.encode(p, forKey: .props)
        case .budget(let p): try c.encode("budget", forKey: .type); try c.encode(p, forKey: .props)
        case .compare(let p): try c.encode("compare", forKey: .type); try c.encode(p, forKey: .props)
        case .tiles(let p): try c.encode("tiles", forKey: .type); try c.encode(p, forKey: .props)
        case .mustPick(let p): try c.encode("mustsee_pick", forKey: .type); try c.encode(p, forKey: .props)
        case .mustCards(let p): try c.encode("mustsee_cards", forKey: .type); try c.encode(p, forKey: .props)
        }
    }

    public var topic: String {
        switch self { case .who: "who"; case .when, .compare: "when"; case .budget: "budget"; case .tiles(let t): t.topic; case .mustPick, .mustCards: "mustsee" }
    }

    /// A whole number, whether the JSON wrote 2 or 2.0.
    static func int<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ k: K) -> Int? {
        if let n = try? c.decodeIfPresent(Int.self, forKey: k) { return n }
        if let d = try? c.decodeIfPresent(Double.self, forKey: k), d.isFinite { return Int(d.rounded()) }
        return nil
    }
}

/// The structured value of a widget tap, sent with its readable line as the user message.
public struct PlanAnswer: Codable, Sendable, Hashable {
    public var topic: String
    public var fields: [String: JSON]
    /// The must-see places picked (W12a), kept on the phone only so the widget can show them again when the answer is edited.
    public var picked: [MustPlace]?
    public init(topic: String, fields: [String: JSON] = [:], picked: [MustPlace]? = nil) { self.topic = topic; self.fields = fields; self.picked = picked }

    /// "I don't know" (or "Skip, suggest one"): an answer with no value.
    public static func dontKnow(_ topic: String) -> PlanAnswer { PlanAnswer(topic: topic, fields: ["dontknow": true]) }
    public static func who(adults: Int, kids: Int, babies: Int, ages: [Int], needs: [String] = []) -> PlanAnswer {
        PlanAnswer(topic: "who", fields: ["adults": .number(Double(adults)), "kids": .number(Double(kids)), "babies": .number(Double(babies)),
                                          "ages": .array(ages.prefix(kids).map { .number(Double($0)) }), "needs": .array(needs.map { .string($0) })])
    }
    public static func month(_ ym: String, nights: Int) -> PlanAnswer { PlanAnswer(topic: "when", fields: ["month": .string(ym), "nights": .number(Double(nights))]) }
    /// Several months: the AI compares them and asks which one before drafting. One month is a plain month answer.
    public static func months(_ list: [String], nights: Int) -> PlanAnswer {
        let picks = Array(list.sorted().prefix(PlanUI.When.maxPicks))
        if picks.count == 1 { return month(picks[0], nights: nights) }
        return PlanAnswer(topic: "when", fields: ["months": .array(picks.map { .string($0) }), "nights": .number(Double(nights))])
    }
    /// Tiles ticked: their ids go back (the server keeps the labels in the person's language).
    public static func tiles(_ topic: String, ids: [String]) -> PlanAnswer { PlanAnswer(topic: topic, fields: ["ids": .array(ids.map { .string($0) })]) }
    public static func flexible(nights: Int) -> PlanAnswer { PlanAnswer(topic: "when", fields: ["flexible": true, "nights": .number(Double(nights))]) }
    public static func dates(start: String, end: String) -> PlanAnswer { PlanAnswer(topic: "when", fields: ["start_date": .string(start), "end_date": .string(end)]) }
    public static func budget(amount: Double, perPerson: Bool, currency: String? = nil) -> PlanAnswer {
        var f: [String: JSON] = ["amount": .number(amount.rounded()), "scope": .string(perPerson ? "person" : "trip")]
        if let currency, !currency.isEmpty { f["currency"] = .string(currency) }
        return PlanAnswer(topic: "budget", fields: f)
    }

    /// W12a: the places picked from the search (`key`) and wishes in the person's words (`text`).
    public static func mustPins(_ pins: [MustPlace]) -> PlanAnswer {
        PlanAnswer(topic: "mustsee", fields: ["pins": .array(pins.map { p -> JSON in p.wish && !p.key.hasPrefix("wish:") ? ["text": .string(p.name)] : ["key": .string(p.key)] })], picked: pins)
    }
    /// W12a: "Nothing in mind yet", straight to the suggestions.
    public static let mustNone = PlanAnswer(topic: "mustsee", fields: ["none": true])
    /// W12b: every card answered so far; `more` asks for five more instead of drafting.
    public static func mustCards(liked: [String], skipped: [String], more: Bool) -> PlanAnswer {
        PlanAnswer(topic: "mustsee", fields: ["liked": .array(liked.map { .string($0) }), "skipped": .array(skipped.map { .string($0) }),
                                              more ? "more" : "done": true])
    }

    public var json: JSON { .object(fields.merging(["topic": .string(topic)]) { $1 }) }
}

/// A must-see place (board 5): a real Wikipedia article checked by the server (inside the destination, with a Commons
/// photo whose credit is shown), or a wish in the person's own words. Cards add the "why it fits" tag and three bullets.
public struct MustPlace: Codable, Sendable, Hashable, Identifiable {
    /// "en:Statue of Liberty", or "wish:…" for a wish.
    public var key: String
    public var name: String
    public var wish: Bool
    public var desc: String?
    public var photo: String?
    public var credit: String?
    public var license: String?
    public var url: String?
    public var tag: String?
    public var bullets: [String]
    public var id: String { key }

    public init(key: String, name: String, wish: Bool = false, desc: String? = nil, photo: String? = nil, credit: String? = nil, license: String? = nil,
                url: String? = nil, tag: String? = nil, bullets: [String] = []) {
        self.key = key; self.name = name; self.wish = wish; self.desc = desc; self.photo = photo; self.credit = credit; self.license = license
        self.url = url; self.tag = tag; self.bullets = bullets
    }

    /// A wish typed by the person ("a Broadway show"); the server turns it into a real place in the days.
    public static func wish(_ text: String) -> MustPlace { MustPlace(key: "new-wish:" + text.lowercased(), name: text, wish: true) }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        name = try c.decode(String.self, forKey: .name)
        guard !key.isEmpty, !name.isEmpty else { throw DecodingError.dataCorruptedError(forKey: .key, in: c, debugDescription: "no key or name") }
        wish = (try? c.decodeIfPresent(Bool.self, forKey: .wish)) ?? false
        func s(_ k: CodingKeys) -> String? { ((try? c.decodeIfPresent(String.self, forKey: k)) ?? nil).flatMap { $0.isEmpty ? nil : $0 } }
        desc = s(.desc); photo = s(.photo); credit = s(.credit); license = s(.license); url = s(.url); tag = s(.tag)
        bullets = ((try? c.decodeIfPresent([String].self, forKey: .bullets)) ?? nil)?.filter { !$0.isEmpty } ?? []
    }

    /// A list of places where a broken one is left out instead of failing the widget.
    static func list<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ k: K) -> [MustPlace] {
        ((try? c.decodeIfPresent([FailableMustPlace].self, forKey: k)) ?? nil)?.compactMap(\.p) ?? []
    }
}

/// One place of a list that decodes to nil instead of throwing.
struct FailableMustPlace: Decodable {
    var p: MustPlace?
    init(from decoder: Decoder) throws { p = try? MustPlace(from: decoder) }
}

/// The must-see widgets' words, in the person's language, from the server. `{n}`, `{name}`… are filled in by `text`.
public struct MustLabels: Codable, Sendable, Hashable {
    public var all: [String: String]
    public init(_ all: [String: String] = [:]) { self.all = all }
    public init(from decoder: Decoder) throws { all = (try? [String: String](from: decoder)) ?? [:] }
    public func encode(to encoder: Encoder) throws { try all.encode(to: encoder) }
    public subscript(_ key: String) -> String { all[key] ?? "" }
    /// The label with its placeholders filled: `text("draftN", ["n": "3"])`.
    public func text(_ key: String, _ vars: [String: String] = [:]) -> String {
        vars.reduce(self[key]) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
    }
}

// MARK: Editing an earlier answer

public extension PlanUI {
    /// The widget as it was answered, so tapping that answer in the chat opens it again with the answer filled in.
    /// "I don't know" (and anything the widget can't show) opens it as it was first asked.
    func prefilled(with a: PlanAnswer) -> PlanUI {
        guard a.topic == topic, a.fields["dontknow"] == nil else { return self }
        func int(_ k: String) -> Int? { a.fields[k]?.number.map { Int($0.rounded()) } }
        func list(_ k: String) -> [String]? { a.fields[k]?.array?.compactMap(\.string) }
        switch self {
        case .who(var p):
            if let n = int("adults") { p.adults = n }
            if let n = int("kids") { p.kids = n }
            if let n = int("babies") { p.babies = n }
            if let ages = a.fields["ages"]?.array?.compactMap({ $0.number.map { Int($0.rounded()) } }) { p.ages = ages }
            if let needs = list("needs") { p.needs = needs }
            return .who(p)
        case .when(var p):
            if let n = int("nights") { p.nights = Swift.min(p.max, Swift.max(p.min, n)) }
            if let m = a.fields["month"]?.string { p.mode = "month"; p.month = m; p.selected = p.multi ? [m] : [] }
            if let ms = list("months"), !ms.isEmpty { p.mode = "month"; p.month = ms.first; p.selected = p.multi ? ms : [] }
            if a.fields["flexible"] != nil { p.mode = "flexible" }
            if let s = a.fields["start_date"]?.string, let e = a.fields["end_date"]?.string { p.mode = "dates"; p.start = s; p.end = e }
            return .when(p)
        case .budget(var p):
            if let s = a.fields["scope"]?.string { p.scope = s }
            if let n = a.fields["amount"]?.number, (a.fields["currency"]?.string ?? p.currency) == p.currency { p.amount = n }
            return .budget(p)
        case .tiles(var p):
            if let ids = list("ids") { p.selected = ids }
            return .tiles(p)
        case .mustPick(var p):
            if let picked = a.picked { p.pins = picked }
            return .mustPick(p)
        case .mustCards(var p):
            let all = p.liked + p.skipped + p.cards
            let liked = Set(list("liked") ?? []), skipped = Set(list("skipped") ?? [])
            p.liked = all.filter { liked.contains($0.key) }
            p.skipped = all.filter { skipped.contains($0.key) && !liked.contains($0.key) }
            p.cards = all.filter { !liked.contains($0.key) && !skipped.contains($0.key) }
            return .mustCards(p)
        case .compare:
            return self
        }
    }
}
