import Foundation

// Relatives who can follow a trip without joining it (travel #131): days, local times and short place names, view only.
// The server decides what a guest sees and checks their access at every opening, so nothing of a shared trip is kept on
// the phone beyond its name and dates in the trips list.

/// Someone the trip's owner shares it with. Only the owner gets these.
public struct Guest: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var email: String
    public var name: String
    public var showPlans: Bool
    public var showBookings: Bool
    public var showPickup: Bool
    public var pickup: String
    /// The last day they can open it, "2027-04-30".
    public var expiresOn: String
    public var expired: Bool
    public var who: String { name.isEmpty ? email : name }
}

public struct GuestList: Codable, Sendable, Hashable {
    public var guests: [Guest]
    /// The day access ends unless the owner picks another: the day after the trip.
    public var defaultUntil: String
}

/// What the owner fills in.
public struct GuestAccess: Sendable, Hashable {
    public enum Problem: Sendable { case email, nothing, pickup }
    public var email: String
    public var name: String
    public var showPlans: Bool
    public var showBookings: Bool
    public var showPickup: Bool
    public var pickup: String
    public var expiresOn: String

    public init(until: String) { email = ""; name = ""; showPlans = true; showBookings = true; showPickup = false; pickup = ""; expiresOn = until }
    /// Access that ended starts again from the usual day.
    public init(_ g: Guest, until: String) {
        email = g.email; name = g.name; showPlans = g.showPlans; showBookings = g.showBookings; showPickup = g.showPickup; pickup = g.pickup
        expiresOn = g.expired ? until : g.expiresOn
    }

    static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var who: String { let n = Self.trim(name); return n.isEmpty ? Self.trim(email) : n }
    /// What's missing, before asking the server.
    public var problem: Problem? {
        if Self.trim(email).range(of: #"^\S+@\S+\.\S+$"#, options: .regularExpression) == nil { return .email }
        if !showPlans && !showBookings && !showPickup { return .nothing }
        return showPickup && Self.trim(pickup).isEmpty ? .pickup : nil
    }
    func body(email withEmail: Bool) -> Body {
        var b: Body = ["name": .string(Self.trim(name)), "show_plans": .bool(showPlans), "show_bookings": .bool(showBookings), "show_pickup": .bool(showPickup),
                       "pickup": .string(Self.trim(pickup)), "expires_on": .string(expiresOn)]
        if withEmail { b["email"] = .string(Self.trim(email)) }
        return b
    }
}

/// Something on a shared trip.
public struct GuestEvent: Codable, Sendable, Hashable {
    public enum What: String, Codable, Sendable {
        case depart, arrive, checkIn = "check_in", checkOut = "check_out", pickUpCar = "pick_up_car", returnCar = "return_car", plan
        public init(from decoder: Decoder) throws { self = What(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .plan }
    }
    public var what: What
    public var kind: ItemKind
    public var date: String?
    /// Day 3 of a trip without dates.
    public var day: Int?
    public var time: String?
    public var until: String?
    public var title: String
    public var place: String
    public var airport: String
    /// "Miami (MIA)", or the short place.
    public var spot: String { airport.isEmpty ? place : "\(place) (\(airport))" }
    public var hours: String { [time, until].compactMap { $0 }.map { Fmt.time($0) }.joined(separator: "–") }
}

/// Exactly what a guest sees; the owner's preview is the same thing.
public struct GuestView: Codable, Sendable, Hashable {
    public struct Day: Hashable, Sendable, Identifiable {
        public var date: String?
        public var day: Int?
        public var events: [GuestEvent]
        public var id: String { "\(date ?? "")-\(day ?? 0)" }
    }
    public var title: String
    public var startDate: String?
    public var endDate: String?
    public var sharedBy: String
    public var expiresOn: String
    public var pickup: String
    public var events: [GuestEvent]

    /// By day, in the server's order.
    public var days: [Day] {
        events.reduce(into: []) { out, e in
            let day = e.date == nil ? e.day : nil
            if let last = out.last, last.date == e.date, last.day == day { out[out.count - 1].events.append(e) } else { out.append(Day(date: e.date, day: day, events: [e])) }
        }
    }
}

/// Someone else's trip on my trips list, view only.
public struct SharedTrip: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var title: String
    public var startDate: String?
    public var endDate: String?
    public var sharedBy: String
    public var expiresOn: String
}

public extension LiveService {
    private struct GuestBox: Decodable { var guest: Guest; var guests: [Guest] }
    private struct GuestsLeft: Decodable { var guests: [Guest] }
    private struct ViewBox: Decodable { var view: GuestView }
    private struct SharedBox: Decodable { var shared: [SharedTrip]? }

    func guests(trip: Int) async throws -> GuestList { try await fresh("/api/trips/\(trip)/guests", GuestList.self) }
    func previewGuest(trip: Int, _ access: GuestAccess) async throws -> GuestView {
        try await write("POST", "/api/trips/\(trip)/guests/preview", access.body(email: true), as: ViewBox.self).view
    }
    func addGuest(trip: Int, _ access: GuestAccess) async throws -> [Guest] {
        try await write("POST", "/api/trips/\(trip)/guests", access.body(email: true), as: GuestBox.self).guests
    }
    func updateGuest(trip: Int, guest: Int, _ access: GuestAccess) async throws -> [Guest] {
        try await write("PATCH", "/api/trips/\(trip)/guests/\(guest)", access.body(email: false), as: GuestBox.self).guests
    }
    func removeGuest(trip: Int, guest: Int) async throws -> [Guest] {
        try await write("DELETE", "/api/trips/\(trip)/guests/\(guest)", nil, as: GuestsLeft.self).guests
    }
    /// They come with the trips list, so this reads the answer `trips()` just kept instead of asking twice.
    func sharedTrips() async -> [SharedTrip] {
        cache.load(key: "trips").flatMap { try? Coders.decoder.decode(SharedBox.self, from: $0).shared } ?? []
    }
    /// Read now or not at all: access may have ended since.
    func sharedTrip(_ id: Int) async throws -> GuestView { try await fresh("/api/shared/\(id)", ViewBox.self).view }
    func leaveSharedTrip(_ id: Int) async throws { try await write("DELETE", "/api/shared/\(id)", nil) }
}

extension DemoService {
    public func guests(trip: Int) async throws -> GuestList {
        let end = withTrip(trip) { Fmt.date($0.trip.endDate) } ?? today
        return GuestList(guests: relatives, defaultUntil: Fmt.ymd(max(end, today).addingTimeInterval(86_400)))
    }
    public func previewGuest(trip: Int, _ a: GuestAccess) async throws -> GuestView { DemoStrings.apply(withTrip(trip) { Self.guestView($0, a, by: user.name) }) }
    public func addGuest(trip: Int, _ a: GuestAccess) async throws -> [Guest] {
        let email = GuestAccess.trim(a.email).lowercased()
        if withTrip(trip, { $0.members.contains { $0.email == email } }) { throw APIError(status: 409, message: "They're already on this trip.", reason: "guest_member") }
        if relatives.contains(where: { $0.email == email }) { throw APIError(status: 409, message: "They're already a guest.", reason: "guest_exists") }
        relatives.append(Self.guest(newId(), email, a))
        return relatives
    }
    public func updateGuest(trip: Int, guest: Int, _ a: GuestAccess) async throws -> [Guest] {
        if let i = relatives.firstIndex(where: { $0.id == guest }) { relatives[i] = Self.guest(guest, relatives[i].email, a) }
        return relatives
    }
    public func removeGuest(trip: Int, guest: Int) async throws -> [Guest] { relatives.removeAll { $0.id == guest }; return relatives }
    public func sharedTrips() async -> [SharedTrip] { DemoStrings.apply(followed) }
    /// The first is Rosa's; the second's access has ended.
    public func sharedTrip(_ id: Int) async throws -> GuestView {
        guard let t = followed.first(where: { $0.id == id }), id == Self.followedTrip else { throw APIError(status: 404, message: "Access expired or was removed.", reason: "guest_ended") }
        let events = [GuestEvent(what: .depart, kind: .flight, date: t.startDate, time: "08:40", title: "LA3310", place: "São Paulo", airport: "GRU"),
                      GuestEvent(what: .arrive, kind: .flight, date: t.startDate, time: "10:25", title: "LA3310", place: "Brasília", airport: "BSB"),
                      GuestEvent(what: .checkIn, kind: .hotel, date: t.startDate, time: "15:00", title: "Pousada", place: "Alto Paraíso", airport: ""),
                      GuestEvent(what: .plan, kind: .activity, date: t.endDate, time: "09:00", until: "12:00", title: "Waterfall walk", place: "", airport: "")]
        return DemoStrings.apply(GuestView(title: t.title, startDate: t.startDate, endDate: t.endDate, sharedBy: t.sharedBy, expiresOn: t.expiresOn, pickup: "Arrivals door 4", events: events))
    }
    public func leaveSharedTrip(_ id: Int) async throws { followed.removeAll { $0.id == id } }

    static let followedTrip = 601
    static let sampleFollowed = [
        SharedTrip(id: followedTrip, title: "Chapada with the kids", startDate: "2027-07-09", endDate: "2027-07-12", sharedBy: "Rosa", expiresOn: "2027-07-13"),
        SharedTrip(id: 602, title: "Weekend in Paraty", startDate: "2027-05-01", endDate: "2027-05-03", sharedBy: "Bruno", expiresOn: "2027-05-04"),
    ]

    private static func guest(_ id: Int, _ email: String, _ a: GuestAccess) -> Guest {
        Guest(id: id, email: email, name: GuestAccess.trim(a.name), showPlans: a.showPlans, showBookings: a.showBookings, showPickup: a.showPickup, pickup: a.showPickup ? GuestAccess.trim(a.pickup) : "",
              expiresOn: a.expiresOn, expired: false)
    }
    /// A short version of the server's (src/guests.mjs): no codes, addresses, prices or notes.
    static func guestView(_ t: TripFull, _ a: GuestAccess, by: String) -> GuestView {
        var events: [GuestEvent] = []
        func short(_ s: String?) -> String {
            let first = (s ?? "").split(separator: ",").first.map { GuestAccess.trim(String($0)) } ?? ""
            return first.contains(where: \.isNumber) ? "" : first
        }
        for i in t.items where i.status != .idea && i.status != .cancelled {
            let booking = i.kind == .flight || i.kind == .hotel
            guard i.kind != .note, booking ? a.showBookings : a.showPlans else { continue }
            func add(_ w: GuestEvent.What, _ date: String?, _ time: String?, _ place: String, until: String? = nil) {
                events.append(GuestEvent(what: w, kind: i.kind, date: date, day: date == nil ? i.day : nil, time: time, until: until, title: i.title, place: place, airport: ""))
            }
            switch i.kind {
            case .flight:
                add(.depart, i.startDate, i.startTime, i.details?["from"]?.string ?? "")
                add(.arrive, i.endDate ?? i.startDate, i.endTime, i.details?["to"]?.string ?? "")
            case .hotel, .car:
                add(i.kind == .hotel ? .checkIn : .pickUpCar, i.startDate, i.startTime, short(i.location))
                if let end = i.endDate { add(i.kind == .hotel ? .checkOut : .returnCar, end, i.endTime, short(i.location)) }
            default: add(.plan, i.startDate, i.startTime, short(i.location), until: i.endDate == nil || i.endDate == i.startDate ? i.endTime : nil)
            }
        }
        events.sort { ($0.date ?? "9", $0.day ?? 0, $0.time ?? "99") < ($1.date ?? "9", $1.day ?? 0, $1.time ?? "99") }
        return GuestView(title: t.trip.title, startDate: t.trip.startDate, endDate: t.trip.endDate, sharedBy: by, expiresOn: a.expiresOn, pickup: a.showPickup ? GuestAccess.trim(a.pickup) : "", events: events)
    }
}
