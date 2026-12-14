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

/// What the planner knows so far and the day-by-day draft. Nothing is saved until Create trip.
public struct PlanDraft: Codable, Sendable, Hashable {
    public var title: String
    public var destination: String
    public var startDate: String?
    public var endDate: String?
    public var travelers: Int?
    public var kids: String
    public var budgetBrl: Double?
    public var pace: String?
    public var interests: [String]
    public var days: [PlanDay]

    public init(title: String = "", destination: String = "", startDate: String? = nil, endDate: String? = nil, travelers: Int? = nil, kids: String = "",
                budgetBrl: Double? = nil, pace: String? = nil, interests: [String] = [], days: [PlanDay] = []) {
        self.title = title; self.destination = destination; self.startDate = startDate; self.endDate = endDate; self.travelers = travelers
        self.kids = kids; self.budgetBrl = budgetBrl; self.pace = pace; self.interests = interests; self.days = days
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        destination = try c.decodeIfPresent(String.self, forKey: .destination) ?? ""
        startDate = try c.decodeIfPresent(String.self, forKey: .startDate)
        endDate = try c.decodeIfPresent(String.self, forKey: .endDate)
        travelers = (try? c.decodeIfPresent(Int.self, forKey: .travelers)) ?? nil
        kids = try c.decodeIfPresent(String.self, forKey: .kids) ?? ""
        budgetBrl = try c.decodeIfPresent(Double.self, forKey: .budgetBrl)
        pace = try c.decodeIfPresent(String.self, forKey: .pace)
        interests = try c.decodeIfPresent([String].self, forKey: .interests) ?? []
        days = try c.decodeIfPresent([PlanDay].self, forKey: .days) ?? []
    }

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
    public var chips: [String]?
    public var draft: PlanDraft?
    public var provider: String?
    public var model: String?
    public init(reply: String, chips: [String]? = nil, draft: PlanDraft? = nil, provider: String? = nil, model: String? = nil) {
        self.reply = reply; self.chips = chips; self.draft = draft; self.provider = provider; self.model = model
    }
}
