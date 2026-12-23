import Foundation

/// One person's reminders for one flight (travel #110): when check-in opens, and when to leave for the airport.
/// Times are epoch milliseconds, like the flight alerts; every clock is the departure airport's.
public struct FlightReminders: Codable, Sendable, Hashable {
    public struct Airport: Codable, Sendable, Hashable {
        public var code: String?
        public var city: String?
        public init(code: String?, city: String?) { self.code = code; self.city = city }
    }
    public struct Airline: Codable, Sendable, Hashable {
        public var name: String?
        /// The airline's own check-in page.
        public var url: String?
        /// Hours before take-off; nil when the airline's own time isn't known, and then nothing is claimed.
        public var opens: Double?
        public init(name: String?, url: String?, opens: Double?) { self.name = name; self.url = url; self.opens = opens }
    }
    public struct Choices: Codable, Sendable, Hashable {
        public var checkin: Bool
        public var leave: Bool
        public var travelMin: Int?
        public var bufferMin: Int?
        public init(checkin: Bool, leave: Bool, travelMin: Int?, bufferMin: Int?) { self.checkin = checkin; self.leave = leave; self.travelMin = travelMin; self.bufferMin = bufferMin }
    }
    public struct Alert: Codable, Sendable, Hashable, Identifiable {
        /// "checkin" or "leave".
        public var kind: String
        public var at: Double
        public var passed: Bool
        public var id: String { kind }
        public var date: Date { Date(timeIntervalSince1970: at / 1000) }
        public init(kind: String, at: Date, passed: Bool) { self.kind = kind; self.at = at.timeIntervalSince1970 * 1000; self.passed = passed }
    }

    public var itemId: Int
    public var tripId: Int
    public var flightNumber: String?
    public var from: Airport?
    public var to: Airport?
    public var terminal: String?
    public var departs: Double?
    public var timezone: String
    public var cancelled: Bool
    public var departed: Bool
    public var airline: Airline
    public var checkinOpen: Bool
    /// What this person chose for this flight; nil while it follows their notification settings.
    public var set: Choices?
    public var checkedIn: Bool
    public var usualBuffer: Int
    public var alerts: [Alert]

    public init(itemId: Int, tripId: Int, flightNumber: String? = nil, from: Airport? = nil, to: Airport? = nil, terminal: String? = nil, departs: Date?, timezone: String,
                cancelled: Bool = false, departed: Bool = false, airline: Airline, checkinOpen: Bool = false, set: Choices? = nil, checkedIn: Bool = false, usualBuffer: Int = 120, alerts: [Alert] = []) {
        self.itemId = itemId; self.tripId = tripId; self.flightNumber = flightNumber; self.from = from; self.to = to; self.terminal = terminal
        self.departs = departs.map { $0.timeIntervalSince1970 * 1000 }; self.timezone = timezone; self.cancelled = cancelled; self.departed = departed; self.airline = airline
        self.checkinOpen = checkinOpen; self.set = set; self.checkedIn = checkedIn; self.usualBuffer = usualBuffer; self.alerts = alerts
    }

    public var takesOff: Date? { departs.map { Date(timeIntervalSince1970: $0 / 1000) } }
    public var checkinOpens: Date? { airline.opens.flatMap { h in takesOff?.addingTimeInterval(-h * 3600) } }
    /// When to be at the airport and when to leave, once this person typed how long the way takes.
    public var plan: (leave: Date, there: Date)? {
        guard let dep = takesOff, let t = set?.travelMin, let b = set?.bufferMin else { return nil }
        return (dep.addingTimeInterval(-Double(t + b) * 60), dep.addingTimeInterval(-Double(b) * 60))
    }
    /// "GRU → LIS", when both are known.
    public var route: String? { if let a = from?.code, let b = to?.code, !a.isEmpty, !b.isEmpty { "\(a) → \(b)" } else { nil } }
    /// Whose clock the times are on: the departure city, or the time zone's ("America/Sao_Paulo" → "Sao Paulo").
    public var city: String {
        if let c = from?.city, !c.isEmpty { return c }
        return timezone.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? timezone
    }
    /// What to look up for the way there.
    public var airportSearch: String { [from?.city, from?.code, "airport"].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ") }

    private var zone: TimeZone { TimeZone(identifier: timezone) ?? Fmt.tz }
    private func text(_ d: Date, _ format: String) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = zone; f.dateFormat = format
        return f.string(from: d)
    }
    public func clock(_ d: Date) -> String { text(d, "HH:mm") }
    public func day(_ d: Date) -> String { text(d, "yyyy-MM-dd") }

    public enum When: Sendable, Hashable { case today(String), tomorrow(String), day(String, String) }
    /// Today, tomorrow or a date, by the airport's calendar.
    public func when(_ d: Date, now: Date = Date()) -> When {
        if day(d) == day(now) { return .today(clock(d)) }
        if day(d) == day(now.addingTimeInterval(86_400)) { return .tomorrow(clock(d)) }
        return .day(day(d), clock(d))
    }

    /// Flights that can still have reminders; with `days`, only those that near.
    public static func ahead(_ items: [Item], days: Int? = nil, now: Date = Date()) -> [Item] {
        items.filter { i in
            guard i.kind == .flight, i.status != .cancelled, i.status != .done, let d = i.startDate else { return false }
            let f = DateFormatter()
            f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
            f.timeZone = i.startTz.flatMap(TimeZone.init(identifier:)) ?? Fmt.tz
            guard d >= f.string(from: now) else { return false }
            return days.map { d <= f.string(from: now.addingTimeInterval(Double($0) * 86_400)) } ?? true
        }
        .sorted { ($0.startDate ?? "", $0.startTime ?? "") < ($1.startDate ?? "", $1.startTime ?? "") }
    }
}

/// The form: how long the way takes and how early to be there, with the sum worked out as it's typed.
public struct ReminderDraft: Sendable, Hashable {
    public static let travelRange = 5...720
    static let buffers = [30, 45, 60, 90, 120, 150, 180, 210, 240, 300, 360]

    public var travel: String { didSet { let d = String(travel.filter(\.isNumber).prefix(3)); if d != travel { travel = d } } }
    public var buffer: Int
    public var checkin: Bool
    public var leave: Bool

    public init(_ r: FlightReminders) {
        travel = r.set?.travelMin.map(String.init) ?? ""
        buffer = r.set?.bufferMin ?? r.usualBuffer
        checkin = (r.set?.checkin ?? true) && !r.checkedIn
        leave = r.set?.leave ?? true
    }

    /// The minutes typed, when they're a trip to an airport.
    public var minutes: Int? { Int(travel).flatMap { Self.travelRange.contains($0) ? $0 : nil } }
    public var total: Int? { minutes.map { $0 + buffer } }
    /// The reminder to leave can't be worked out without the way there.
    public var wrong: Bool { leave && minutes == nil }
    public var choices: [Int] { Set(Self.buffers + [buffer]).sorted() }
    public func leaves(_ takeOff: Date) -> Date? { total.map { takeOff.addingTimeInterval(-Double($0) * 60) } }

    public var body: Body {
        var b: Body = ["checkin": .bool(checkin), "leave": .bool(leave)]
        if let m = minutes { b["travel_min"] = .number(Double(m)); b["buffer_min"] = .number(Double(buffer)) }
        return b
    }
}

public extension TravelService {
    func flightReminders(item: Int) async throws -> FlightReminders { throw APIError(status: 404, message: "Not found") }
    func saveFlightReminders(item: Int, _ body: Body) async throws -> FlightReminders { throw APIError(status: 404, message: "Not found") }
    func flightCheckedIn(item: Int, _ done: Bool) async throws -> FlightReminders { throw APIError(status: 404, message: "Not found") }
}

private struct RemindersBox: Codable, Sendable { var reminders: FlightReminders }

extension LiveService {
    public func flightReminders(item: Int) async throws -> FlightReminders { try await fresh("/api/items/\(item)/reminders", RemindersBox.self).reminders }
    public func saveFlightReminders(item: Int, _ body: Body) async throws -> FlightReminders { try await write("PUT", "/api/items/\(item)/reminders", body, as: RemindersBox.self).reminders }
    public func flightCheckedIn(item: Int, _ done: Bool) async throws -> FlightReminders { try await write("POST", "/api/items/\(item)/reminders", ["done": .bool(done)], as: RemindersBox.self).reminders }
}

extension DemoService {
    public func flightReminders(item: Int) async throws -> FlightReminders {
        guard let i = full.items.first(where: { $0.id == item && $0.kind == .flight }) else { throw APIError(status: 404, message: "Flight not found.") }
        let ends = (i.location ?? "").components(separatedBy: "→").map { $0.trimmingCharacters(in: .whitespaces) }
        let tz = i.startTz ?? (ends.first == "MIA" ? "America/New_York" : "America/Sao_Paulo")
        let port = { (n: Int) in ends.count == 2 ? FlightReminders.Airport(code: ends[n], city: TripRoute.city(ends[n])) : nil }
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: tz); f.dateFormat = "yyyy-MM-dd HH:mm"
        let dep = i.startDate.flatMap { d in i.startTime.flatMap { f.date(from: "\(d) \($0)") } }
        // Made-up flights have no airline: the day before is what most give.
        var r = FlightReminders(itemId: i.id, tripId: full.trip.id, from: port(0), to: port(1), departs: dep, timezone: tz, cancelled: i.status == .cancelled, departed: dep.map { $0 <= today } ?? false,
                                airline: .init(name: nil, url: nil, opens: 24), set: flightChoices[i.id], checkedIn: flightsCheckedIn.contains(i.id))
        guard let dep, !r.cancelled, !r.departed else { return r }
        r.checkinOpen = dep.addingTimeInterval(-86_400) <= today
        var alerts: [FlightReminders.Alert] = []
        let add = { (kind: String, at: Date) in alerts.append(.init(kind: kind, at: at, passed: at <= self.today)) }
        if !r.checkedIn, r.set?.checkin ?? notifyPrefs.checkin.on { add("checkin", dep.addingTimeInterval(-(r.set == nil ? notifyPrefs.checkin.hours : 24) * 3600)) }
        if let s = r.set { if s.leave, let p = r.plan { add("leave", p.leave) } } else if notifyPrefs.leave.on { add("leave", dep.addingTimeInterval(-notifyPrefs.leave.hours * 3600)) }
        r.alerts = alerts
        return r
    }
    public func saveFlightReminders(item: Int, _ body: Body) async throws -> FlightReminders {
        let was = flightChoices[item]
        flightChoices[item] = .init(checkin: body["checkin"] == .bool(true), leave: body["leave"] == .bool(true),
                                    travelMin: body["travel_min"]?.number.map { Int($0) } ?? was?.travelMin, bufferMin: body["buffer_min"]?.number.map { Int($0) } ?? was?.bufferMin)
        return try await flightReminders(item: item)
    }
    public func flightCheckedIn(item: Int, _ done: Bool) async throws -> FlightReminders {
        if done { flightsCheckedIn.insert(item) } else { flightsCheckedIn.remove(item) }
        return try await flightReminders(item: item)
    }
}
