import Foundation

/// The server's packing rules, for the demo: what a child needs and how much of it.
enum DemoPacking {
    static let nappyDays = 3

    static let names: [String: String] = [
        "tee": "T-shirts", "long": "Long-sleeved tops", "shorts": "Shorts", "trousers": "Trousers", "sweater": "Warm jumper", "coat": "Winter coat",
        "hat": "Sun hat", "winter": "Hat, gloves and scarf", "swim": "Swimwear", "sandals": "Sandals", "boots": "Warm boots", "under": "Underwear and socks",
        "socks": "Socks", "pyjamas": "Pyjamas", "uvtop": "Sun protection top", "sunscreen": "Children's sunscreen", "swimnappies": "Swim nappies",
        "beachtoys": "Beach toys", "thermals": "Thermal underwear", "nappies": "Nappies", "mat": "Changing mat", "wipes": "Wet wipes", "cup": "Toddler cup",
        "medicine": "Children's medicines and thermometer", "change": "Spare clothes for the journey", "snacks": "Snacks", "headphones": "Children's headphones",
        "blanket": "Light blanket", "smalltoys": "Small toys or a colouring book", "bags": "Bags for rubbish and wet clothes", "shade": "Car window shade",
        "carseat": "Child car seat", "comfort": "Comfort toy",
    ]

    static func items(_ d: PackingDetails) -> [PackingItem] {
        let small = d.age <= 4, stay = d.kind.isStay
        let daily = min(d.days, d.laundryDays) + (small ? 2 : 1), some = max(2, (daily + 1) / 2)
        var out: [PackingItem] = []
        func add(_ key: String, _ qty: Int = 1, optional: Bool = false) { out.append(PackingItem(key: key, qty: qty, optional: optional, name: names[key] ?? key)) }
        switch d.kind {
        case .beach:
            add("tee", daily); add("shorts", small ? daily : some); add("swim", 2); add("hat"); add("sandals")
        case .cold:
            add("long", daily); add("trousers", small ? daily : some); add("sweater", 2); add("coat"); add("winter"); add("boots")
        case .flight, .road:
            add("change", small ? 2 : 1); add("snacks")
            if d.kind == .flight {
                if d.age >= 2 { add("headphones") }
                add("blanket")
            } else {
                if d.age <= 11 { add("carseat") }
                add("shade")
            }
            add("smalltoys"); add("bags")
        }
        if stay {
            add(d.nappies ? "socks" : "under", daily); add("pyjamas", 2)
            if d.kind == .cold { add("thermals", 2) } else {
                add("uvtop"); add("sunscreen")
                if d.nappies { add("swimnappies", min(d.days, nappyDays) + 1) }
            }
        }
        if d.nappies { add("nappies", (d.age == 0 ? 8 : d.age == 1 ? 6 : 5) * (stay ? min(d.days, nappyDays) : 1)); add("mat") }
        if small { add("wipes") }
        if d.age <= 3 { add("cup") }
        add("medicine")
        if d.kind == .beach { add("beachtoys", optional: true) }
        add("comfort", optional: true)
        return out
    }

    /// "T-shirts ×4 · Lia": the number, and the title without it.
    static func split(_ title: String) -> (name: String, qty: Int) {
        guard let r = title.range(of: #"\s*[×x]\s*\d+"#, options: .regularExpression) else { return (title, 1) }
        return (title.replacingCharacters(in: r, with: ""), Int(title[r].filter(\.isNumber)) ?? 1)
    }
    static func title(_ title: String, qty: Int) -> String {
        let name = split(title).name, q = qty > 1 ? " ×\(qty)" : ""
        guard let dot = name.range(of: " · ", options: .backwards) else { return name + q }
        return String(name[..<dot.lowerBound]) + q + String(name[dot.lowerBound...])
    }
}

public extension DemoService {
    /// The preview with the names in English, as the packing list keeps them.
    private func packing(trip: Int, _ d: PackingDetails) -> PackingPreview {
        let t = withTrip(trip) { $0 }
        let who = t.travellers.first { $0.id == d.travellerId }?.name.lowercased()
        let listed = t.tasks.filter { $0.list == .packing && $0.counts }.map { (task: $0, name: DemoPacking.split($0.title).name.lowercased(), qty: DemoPacking.split($0.title).qty) }
        let items = DemoPacking.items(d).map { x in
            var x = x
            let name = x.name.lowercased()
            // The one with the child's name first, else the same thing without a name.
            if let on = who.flatMap({ w in listed.first { $0.name == "\(name) · \(w)" } }) ?? listed.first(where: { $0.name == name }) {
                x.listed = .init(id: on.task.id, title: on.task.title, qty: on.qty, done: on.task.done, canChange: t.trip.role != .viewer || on.task.isPrivate)
            }
            return x
        }
        return PackingPreview(travellerId: d.travellerId, days: d.days, laundryDays: d.laundryDays, nappyDays: d.kind.isStay ? min(d.days, DemoPacking.nappyDays) : 1,
                              spare: d.age <= 4 ? 2 : 1, allowed: plans?.plan(trip: trip).covered ?? true, items: items)
    }

    func previewPacking(trip: Int, _ details: PackingDetails) async throws -> PackingPreview {
        try? await Task.sleep(nanoseconds: 300_000_000)
        return DemoStrings.apply(packing(trip: trip, details))
    }

    func addPacking(trip: Int, _ details: PackingDetails, items: [PackingPick]) async throws -> PackingAdded {
        if let p = plans?.plan(trip: trip), !p.covered {
            // As LiveService does for a 402: offer the plans, then add them if one was bought.
            let need = PlanNeed(code: "plan_required", feature: "templates", tripId: trip)
            guard let offer = PlanGate.shared.ask, await offer(need) else { throw APIError(status: 402, message: PlanNeed.words(need) ?? "Plan needed", reason: need.code, plan: need) }
        }
        let known = packing(trip: trip, details).items
        var undo = PackingUndo(), kept: [Int] = []
        let ids = items.map { _ in newId() }
        let tasks = withTrip(trip) { t in
            let name = t.travellers.count > 1 ? t.travellers.first { $0.id == details.travellerId }?.name : nil
            for (pick, id) in zip(items, ids) {
                guard let x = known.first(where: { $0.key == pick.key }) else { continue }
                if let on = x.listed, let i = t.tasks.firstIndex(where: { $0.id == on.id }) {
                    guard pick.more, on.canChange, pick.qty > on.qty else { kept.append(on.id); continue }
                    let title = DemoPacking.title(on.title, qty: pick.qty)
                    // More to pack, so it isn't packed yet.
                    t.tasks[i].title = title; t.tasks[i].done = false
                    undo.changed.append(.init(id: on.id, title: title, was: .init(title: on.title, done: on.done)))
                } else {
                    let title = DemoPacking.title(name.map { "\(x.name) · \($0)" } ?? x.name, qty: pick.qty)
                    t.tasks.append(TripTask(id: id, list: .packing, title: title, done: false, private: t.trip.role == .viewer, category: DemoData.packCategory(x.name)))
                    undo.added.append(.init(id: id, title: title))
                }
            }
            Self.retotal(&t)
            return t.tasks.filter { $0.ai != .dismissed }
        }
        return PackingAdded(added: undo.added.count, changed: undo.changed.count, kept: kept.count, taskIds: undo.added.map(\.id) + undo.changed.map(\.id) + kept,
                            undo: undo, tasks: DemoStrings.apply(tasks))
    }

    func undoPacking(trip: Int, _ undo: PackingUndo) async throws -> PackingUndone {
        let (tasks, undone) = withTrip(trip) { t in
            var n = 0
            func same(_ id: Int, _ title: String) -> Int? { t.tasks.firstIndex { $0.id == id && !$0.done && $0.title == title } }
            for x in undo.added { if let i = same(x.id, x.title) { t.tasks.remove(at: i); n += 1 } }
            for x in undo.changed { if let i = same(x.id, x.title) { t.tasks[i].title = x.was.title; t.tasks[i].done = x.was.done; n += 1 } }
            Self.retotal(&t)
            return (t.tasks.filter { $0.ai != .dismissed }, n)
        }
        return PackingUndone(undone: undone, tasks: DemoStrings.apply(tasks))
    }

    func setTravellerSplitOut(_ id: Int, _ out: Bool) async throws -> [Traveller] {
        if let i = full.travellers.firstIndex(where: { $0.id == id }) { full.travellers[i].splitOut = out }
        return full.travellers
    }
}
