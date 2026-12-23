import Foundation

/// The demo's rest times and family places, kept in memory. The server does the real work; this follows its rules
/// closely enough to try them: an hour for a plan without an end, 15 minutes between plans, 8:00 to 20:00.
enum DemoFamily {
    static func mins(_ t: String) -> Int { let p = t.split(separator: ":").compactMap { Int($0) }; return p.count > 1 ? p[0] * 60 + p[1] : 0 }
    static func clock(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }

    static func movable(_ i: Item) -> Bool {
        (i.kind == .activity || i.kind == .food) && (i.status == .idea || i.status == .planned) && (i.confirmation ?? "").isEmpty && (i.endDate ?? i.startDate) == i.startDate
    }
    static func span(_ i: Item) -> Range<Int> {
        let a = mins(i.startTime ?? "00:00"), b = (i.endDate ?? i.startDate) == i.startDate ? i.endTime.map(mins) ?? 0 : 0
        return a..<(b > a ? b : a + 60)
    }
    static func free(_ busy: [Range<Int>], _ length: Int, from: Int, until: Int) -> Int? {
        stride(from: (from + 14) / 15 * 15, through: until - length, by: 15).first { s in !busy.contains { s < $0.upperBound && s + length > $0.lowerBound } }
    }

    static func conflicts(_ items: [Item], _ rests: [RestTime]) -> [RestConflict] {
        let kept = rests.filter(\.protect)
        guard !kept.isEmpty else { return [] }
        return Set(items.compactMap(\.startDate)).sorted().flatMap { date -> [RestConflict] in
            let day = items.filter { $0.startDate == date && $0.startTime != nil && $0.status != .cancelled && $0.kind != .note }
            func over(_ i: Item) -> [RestTime] { kept.filter { span(i).overlaps(mins($0.from)..<mins($0.to)) } }
            let hit = day.filter { ($0.kind == .activity || $0.kind == .food) && !over($0).isEmpty }
            let moving = Set(hit.filter(movable).map(\.id))
            var busy = kept.map { mins($0.from)..<mins($0.to) } + day.filter { !moving.contains($0.id) }.map { span($0).lowerBound - 15..<span($0).upperBound + 15 }
            return hit.sorted { $0.startTime! < $1.startTime! }.map { i in
                let rests = over(i)
                var c = RestConflict(date: date, itemId: i.id, title: i.title, restIds: rests.map(\.id), from: i.startTime!, to: i.endTime, booked: !movable(i))
                let n = span(i).count
                if !c.booked, let s = free(busy, n, from: rests.map { mins($0.to) }.max()!, until: 1200) ?? free(busy, n, from: 480, until: rests.map { mins($0.from) }.min()!) {
                    c.newFrom = clock(s); c.newTo = i.endTime == nil ? nil : clock(s + n)
                    busy.append(s - 15..<s + n + 15)
                }
                return c
            }
        }
    }

    static func place(_ n: Int, _ name: String, _ category: String, _ address: String, _ hours: String, _ facts: FamilyPlace.Facts, walk: Int, until: String?) -> FamilyPlace {
        FamilyPlace(osm: "demo\(n)", name: name, category: category, address: address, website: nil, hours: hours, lat: 25.765 + Double(n) / 1000, lng: -80.19, distanceKm: Double(walk) / 19.5, walkMin: walk,
                    facts: facts, confirmed: false, closed: false, openUntil: until, at: nil, atEnd: nil)
    }
    /// Invented places with invented facts.
    static func places(_ kind: FamilyKind) -> [FamilyPlace] {
        switch kind {
        case .food: [place(1, "Harbor Table", "restaurant", "12 Bay Street", "Mo-Su 11:00-22:00", .init(stroller: .yes, changing: .yes, kidsMenu: .yes), walk: 6, until: "22:00"),
                     place(2, "Palm Court Cafe", "cafe", "48 Palm Avenue", "Mo-Su 08:00-18:00", .init(stroller: .yes, changing: .yes, kidsMenu: .unknown), walk: 4, until: "18:00"),
                     place(3, "Corner Bakery House", "cafe", "3 Mill Lane", "", .init(stroller: .unknown, changing: .unknown, kidsMenu: .unknown), walk: 9, until: nil)]
        case .play: [place(4, "Bayside Playground", "playground", "Bay Street", "24/7", .init(stroller: .yes, changing: .unknown, kidsMenu: .unknown), walk: 8, until: "00:00")]
        case .park: [place(5, "Lagoon Garden", "park", "Garden Road", "Mo-Su 07:00-20:00", .init(stroller: .yes, changing: .yes, kidsMenu: .unknown), walk: 14, until: "20:00")]
        case .museum: [place(6, "Museum of Small Things", "museum", "7 Museum Square", "Tu-Su 10:00-17:00", .init(stroller: .yes, changing: .yes, kidsMenu: .unknown), walk: 18, until: "17:00")]
        }
    }
}

public extension DemoService {
    internal var familyTimes: FamilyTimes { FamilyTimes(rests: rests, conflicts: DemoFamily.conflicts(full.items, rests)) }

    func setRest(trip: Int, _ body: Body) async throws -> FamilyTimes {
        let who = body["traveller_id"]?.number.map { Int($0) }, from = body["from"]?.string ?? "", to = body["to"]?.string ?? ""
        guard DemoFamily.mins(to) - DemoFamily.mins(from) >= 10 else { throw APIError(status: 400, message: "The rest has to end after it starts.", reason: "rest_times") }
        let new = RestTime(id: rests.first { $0.travellerId == who }?.id ?? newId(), travellerId: who, from: from, to: to, protect: body["protect"] != .bool(false))
        rests.removeAll { $0.id == new.id }
        rests.append(new)
        return familyTimes
    }
    func removeRest(trip: Int, id: Int) async throws -> FamilyTimes { rests.removeAll { $0.id == id }; return familyTimes }

    func movePlans(trip: Int, _ moves: [PlanMove]) async throws -> [PlanMove] {
        var undo: [PlanMove] = []
        for m in moves {
            guard let i = full.items.firstIndex(where: { $0.id == m.itemId }), full.items[i].startTime == m.was.from, full.items[i].endTime == m.was.to else {
                throw APIError(status: 409, message: "This day changed meanwhile. Review it again.", reason: "changed")
            }
            guard DemoFamily.movable(full.items[i]) else { throw APIError(status: 409, message: "A booking keeps its time.", reason: "booking_fixed") }
            full.items[i].startTime = m.from; full.items[i].endTime = m.to
            undo.append(PlanMove(itemId: m.itemId, from: m.was.from, to: m.was.to, was: .init(from: m.from, to: m.to)))
        }
        return undo
    }

    func familyPlaces(trip: Int, kind: FamilyKind, needs: [PlaceNeed], date: String?, near: Int?) async throws -> FamilyPlaces {
        let busy = rests.filter(\.protect).map { DemoFamily.mins($0.from)..<DemoFamily.mins($0.to) }
            + full.items.filter { date != nil && $0.startDate == date && $0.startTime != nil && $0.status != .cancelled && $0.kind != .note }.map { DemoFamily.span($0).lowerBound - 15..<DemoFamily.span($0).upperBound + 15 }
        let after = rests.filter(\.protect).map { DemoFamily.mins($0.to) }.max() ?? 540
        let all = DemoFamily.places(kind).map { p in
            var p = p
            p.confirmed = needs.allSatisfy { p.facts[$0] == .yes }
            if date != nil, let s = DemoFamily.free(busy, 60, from: after + p.walkMin, until: 1200) { p.at = DemoFamily.clock(s); p.atEnd = DemoFamily.clock(s + 60) }
            return p
        }
        return FamilyPlaces(near: near.flatMap { id in full.items.first { $0.id == id }?.title } ?? "Brickell Bay Suites", places: all.filter(\.confirmed) + all.filter { !$0.confirmed }, unconfirmed: all.filter { !$0.confirmed }.count)
    }

    func findPlaces(trip: Int, _ q: PlaceSearch) async throws -> FamilyPlaces {
        let kinds: [FamilyKind] = switch q.kind { case .cafe, .food: [.food]; case .play: [.play]; case .park: [.park]; case .museum: [.museum]; case .sights: [.museum, .play]; case .shop: [] }
        var out = FamilyPlaces(near: "", places: [], unconfirmed: 0)
        for k in kinds {
            let r = try await familyPlaces(trip: trip, kind: k, needs: [], date: q.date, near: q.near)
            out.near = r.near
            out.places += r.places
        }
        if kinds.isEmpty { out.near = try await familyPlaces(trip: trip, kind: .food, needs: [], date: q.date, near: q.near).near }
        out.places = out.places.filter { p in
            (q.kind != .cafe || p.category == "cafe") && (q.name.isEmpty || p.name.range(of: q.name, options: [.caseInsensitive, .diacriticInsensitive]) != nil)
                && (!q.open || (p.openUntil != nil && p.at != nil)) && (q.wide || p.walkMin <= 15)
        }
        return out
    }

    func addFamilyPlace(trip: Int, _ body: Body) async throws -> Item {
        var i = Item(id: newId(), kind: ItemKind(rawValue: body["kind"]?.string ?? "") ?? .activity, status: .idea, title: body["name"]?.string ?? "", startDate: body["date"]?.string,
                     startTime: body["from"]?.string, endTime: body["to"]?.string, location: body["address"]?.string, lat: body["lat"]?.number, lng: body["lng"]?.number)
        i.tripId = trip
        full.items.append(i)
        return i
    }
}
