import SwiftUI
import TravelKit

/// Rest times on the trip's days, a new time to review for plans that overlap one, and places that suit the family.
/// Bookings are never moved, and nothing changes until someone who can edit the trip approves it.
enum FamilyWords {
    static let color = Color(hex: 0x5E5CE6)

    static func rest(_ r: RestTime, in full: TripFull) -> String {
        full.resting(r).map { String(localized: "\($0.name) rests") } ?? String(localized: "Break for everyone")
    }

    static func say(_ error: Error) -> String {
        switch (error as? APIError)?.reason {
        case "rest_times": String(localized: "The rest has to end after it starts.")
        case "changed": String(localized: "Someone changed this day meanwhile. Close this and review it again.")
        case "booking_fixed": String(localized: "A booking keeps its time.")
        case "map_down": String(localized: "The map service isn't answering. Try again in a moment.")
        case "too_many_searches": String(localized: "That's a lot of searches. Try again in a few minutes.")
        default: error.localizedDescription
        }
    }

    static func need(_ n: PlaceNeed) -> LocalizedStringKey {
        switch n {
        case .stroller: "Step-free or stroller access"
        case .changing: "Changing table"
        case .kidsMenu: "Kids' menu or high chair"
        }
    }
    static func fact(_ a: Access) -> LocalizedStringKey {
        switch a {
        case .yes: "yes"
        case .limited: "partly"
        case .no: "no"
        case .unknown: "unknown"
        }
    }
    static func kind(_ k: FamilyKind) -> LocalizedStringKey {
        switch k {
        case .food: "Restaurants and cafes"
        case .play: "Playgrounds, zoos and aquariums"
        case .park: "Parks and gardens"
        case .museum: "Museums"
        }
    }
}

// MARK: - On the day

private struct FamilyIcon: View {
    var symbol: String
    var body: some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(FamilyWords.color)
            .frame(width: 40, height: 40)
            .background(FamilyWords.color.opacity(0.12), in: .rect(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}

/// A rest time between the day's plans.
struct RestRow: View {
    var rest: RestTime
    var full: TripFull
    var body: some View {
        HStack(spacing: 14) {
            FamilyIcon(symbol: full.resting(rest) == nil ? "person.2.fill" : "moon.zzz.fill")
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: FamilyWords.rest(rest, in: full)).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(2)
                Text(verbatim: "\(rest.from) – \(rest.to)").font(Theme.small).monospacedDigit().foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 4)
            if rest.protect {
                Label("Kept free", systemImage: "lock.fill").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.muted)
            }
        }
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

/// Said once above the day's plans: what overlaps the rest, and (for editors) the way to a new time.
struct RestWarning: View {
    var conflicts: [RestConflict]
    var full: TripFull
    var review: (() -> Void)?

    private func line(_ c: RestConflict) -> String {
        let rests = (full.family?.rests ?? []).filter { c.restIds.contains($0.id) }
        let one = rests.count == 1 ? full.resting(rests[0])?.name : nil
        let over = one.map { String(localized: "\(c.title) overlaps \($0)'s rest.") } ?? String(localized: "\(c.title) overlaps the break.")
        return c.booked ? over + " " + String(localized: "It's booked, so it stays.") : over
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Rest time conflict", systemImage: "moon.zzz.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
            ForEach(conflicts) { Text(verbatim: line($0)).font(Theme.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
            if let review, conflicts.contains(where: { !$0.booked }) {
                Button(action: review) { Label("Review a new time", systemImage: "clock").font(.system(size: 15, weight: .semibold)).frame(minHeight: 32) }
                    .buttonStyle(.bordered).tint(Theme.blue)
                    .accessibilityIdentifier("reviewDay")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.orange.opacity(0.12), in: .rect(cornerRadius: Theme.rMd))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("restWarning")
    }
}

/// Shown on the day after a change.
struct MovedNotice: View {
    var busy: Bool
    var undo: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(Theme.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("Day updated").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                Text("The rest time is free. No bookings changed.").font(Theme.small).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            Button(action: undo) { Text("Undo").font(.system(size: 15, weight: .semibold)).frame(minHeight: 32) }
                .buttonStyle(.bordered).tint(Theme.blue).disabled(busy)
                .accessibilityIdentifier("undoDay")
        }
        .card(padding: 14)
    }
}

/// The way in, under the day's plans.
struct FamilyEntry: View {
    var full: TripFull
    var body: some View {
        HStack(spacing: 14) {
            FamilyIcon(symbol: "figure.and.child.holdinghands")
            VStack(alignment: .leading, spacing: 3) {
                Text("Family rest and places").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                detail.font(Theme.small).foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
        }
        .card(padding: 14)
        .contentShape(.rect)
    }

    private var detail: Text {
        let rests = full.family?.rests ?? []
        if rests.isEmpty { return Text("Set a nap, find places with stroller access") }
        return Text(verbatim: rests.map { "\(full.resting($0)?.name ?? String(localized: "Everyone")) \($0.from)–\($0.to)" }.joined(separator: " · "))
    }
}

// MARK: - Reviewing a day

/// The day as it would be. Bookings stay where they are.
struct DayReview: View {
    var model: TripModel
    var day: String
    var conflicts: [RestConflict]
    var onMoved: ([PlanMove]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var off: Set<Int> = []
    @State private var busy = false
    @State private var error: String?

    private var can: [RestConflict] { conflicts.filter { $0.newFrom != nil } }
    private var picked: [RestConflict] { can.filter { !off.contains($0.itemId) } }

    var body: some View {
        NavigationStack {
            List {
                if !can.isEmpty {
                    Section {
                        ForEach(can) { c in
                            Toggle(isOn: Binding(get: { !off.contains(c.itemId) }, set: { on in if on { off.remove(c.itemId) } else { off.insert(c.itemId) } })) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(verbatim: c.title).foregroundStyle(Theme.ink)
                                    HStack(spacing: 6) {
                                        Text(verbatim: Fmt.time(c.from)).strikethrough()
                                        Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold))
                                        Text(verbatim: Fmt.time(c.newFrom)).fontWeight(.semibold).foregroundStyle(Theme.ink)
                                    }
                                    .font(Theme.small).monospacedDigit().foregroundStyle(Theme.muted)
                                }
                            }
                            .accessibilityIdentifier("move-\(c.itemId)")
                        }
                    }
                }
                let stuck = conflicts.filter { $0.newFrom == nil }
                if !stuck.isEmpty {
                    Section {
                        ForEach(stuck) { c in
                            Label {
                                Text(verbatim: c.booked ? String(localized: "\(c.title) is booked and stays at \(Fmt.time(c.from)).")
                                     : String(localized: "There's no free time for \(c.title) between 8:00 and 20:00. Move it to another day, or edit it yourself."))
                                    .font(Theme.small)
                            } icon: { Image(systemName: c.booked ? "lock.fill" : "exclamationmark.triangle.fill").foregroundStyle(c.booked ? Theme.muted : Theme.orange) }
                        }
                    }
                }
                if !can.isEmpty, let full = model.full {
                    Section {
                        ForEach(full.timeline(on: day, moving: picked).filter(timed)) { after($0, full) }
                    } header: { Text("The day after this change") } footer: {
                        Text("We leave 15 minutes between plans. Check the travel time and opening hours yourself.")
                    }
                }
                if let error { Section { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) } }
            }
            .tint(Theme.blue)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 6) {
                    if !can.isEmpty {
                        Button { apply() } label: { Text("Move \(picked.count) plans").frame(maxWidth: .infinity) }
                            .buttonStyle(.glassProminent).tint(Theme.blue).controlSize(.large)
                            .disabled(busy || picked.isEmpty)
                            .accessibilityIdentifier("applyDay")
                    }
                    Button { dismiss() } label: { Text("Keep the original day").frame(maxWidth: .infinity, minHeight: 36) }
                        .buttonStyle(.glass).accessibilityIdentifier("keepDay")
                }
                .padding(.horizontal, 20).padding(.vertical, 10)
            }
            .navigationTitle("Review the day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents([.large])
    }

    private func timed(_ e: DayEntry) -> Bool {
        switch e {
        case .rest(let r): r.protect
        case .plan(let i): i.startDate == day && i.startTime != nil && i.kind != .note
        }
    }

    @ViewBuilder private func after(_ e: DayEntry, _ full: TripFull) -> some View {
        HStack(spacing: 12) {
            switch e {
            case .rest(let r):
                Text(verbatim: r.from).monospacedDigit().foregroundStyle(Theme.muted).frame(minWidth: 48, alignment: .leading)
                Label { Text(verbatim: FamilyWords.rest(r, in: full)) } icon: { Image(systemName: "moon.zzz.fill").foregroundStyle(FamilyWords.color) }.foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
            case .plan(let i):
                Text(verbatim: Fmt.time(i.startTime)).monospacedDigit().foregroundStyle(Theme.muted).frame(minWidth: 48, alignment: .leading)
                Text(verbatim: i.title).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                if let c = picked.first(where: { $0.itemId == i.id }) { Text("Was \(Fmt.time(c.from))").foregroundStyle(Theme.blue) }
                else if i.status == .booked || !(i.confirmation ?? "").isEmpty { Label("Booked", systemImage: "lock.fill").foregroundStyle(Theme.muted) }
            }
        }
        .font(Theme.small)
        .accessibilityElement(children: .combine)
    }

    private func apply() {
        guard !busy else { return }
        busy = true; error = nil
        Task {
            do {
                let undo = try await model.service.movePlans(trip: model.id, picked.compactMap(\.move))
                await model.load()
                onMoved(undo)
                dismiss()
            } catch {
                withAnimation { self.error = FamilyWords.say(error) }
                if (error as? APIError)?.reason == "changed" { await model.load() }
            }
            busy = false
        }
    }
}

// MARK: - Family

/// Rest times for the trip, and the way to places that suit the family.
struct FamilyView: View {
    var model: TripModel
    /// The day it was opened from; nil on a trip without dates.
    var day: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let full = model.full {
                    let rests = full.family?.rests ?? []
                    let free = full.travellers.filter { t in !rests.contains { $0.travellerId == t.id } }
                    Section {
                        if rests.isEmpty {
                            Text("No rest time yet. Add a nap for one person, or a break for everyone.").font(Theme.small).foregroundStyle(Theme.muted)
                        }
                        ForEach(rests) { r in
                            if model.canEdit { NavigationLink { RestForm(model: model, rest: r, people: full.travellers) } label: { row(r, full) }.accessibilityIdentifier("rest-\(r.id)") }
                            else { row(r, full) }
                        }
                        if model.canEdit {
                            if !free.isEmpty {
                                NavigationLink { RestForm(model: model, people: free) } label: { Label("Add a nap or rest", systemImage: "plus") }.accessibilityIdentifier("addRest")
                            }
                            if !rests.contains(where: { $0.travellerId == nil }) {
                                NavigationLink { RestForm(model: model, everyone: true, people: []) } label: { Label("Set a break for everyone", systemImage: "person.2") }.accessibilityIdentifier("addRestAll")
                            }
                        }
                    } footer: { Text("Rest times and ages are visible to the people on this trip. Finding places doesn't send them to anyone.") }
                    Section {
                        NavigationLink { FamilyPlacesView(model: model, day: day) } label: { Label("Family-friendly places", systemImage: "magnifyingglass") }.accessibilityIdentifier("findPlaces")
                    } footer: { Text("Filter by stroller access, changing table, or a kids' menu. No age needed.") }
                }
            }
            .tint(Theme.blue)
            .navigationTitle("Family")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("closeFamily") } }
        }
    }

    private func row(_ r: RestTime, _ full: TripFull) -> some View {
        HStack(spacing: 14) {
            FamilyIcon(symbol: r.travellerId == nil ? "person.2.fill" : "moon.zzz.fill")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if let t = full.resting(r) { Text(verbatim: t.name) } else { Text("Everyone") }
                    if let age = full.resting(r)?.age, age < 18 { Text("\(age) years old").font(Theme.small).foregroundStyle(Theme.muted) }
                }
                HStack(spacing: 6) {
                    Text(verbatim: "\(r.from)–\(r.to)").monospacedDigit()
                    if r.protect { Text("Kept free") } else { Text("Shown only, no warnings") }
                }
                .font(Theme.small).foregroundStyle(Theme.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A rest time for one traveller or for everyone. An age in years is optional, and nothing else about a child is asked.
struct RestForm: View {
    var model: TripModel
    var rest: RestTime?
    var everyone: Bool
    var people: [Traveller]
    @Environment(\.dismiss) private var dismiss
    @State private var who: Int?
    @State private var age: Int?
    @State private var from: Date
    @State private var to: Date
    @State private var protect: Bool
    @State private var busy = false
    @State private var error: String?

    init(model: TripModel, rest: RestTime? = nil, everyone: Bool = false, people: [Traveller]) {
        self.model = model; self.rest = rest; self.everyone = everyone || (rest != nil && rest?.travellerId == nil)
        // The youngest first: that's who naps.
        self.people = people.sorted { ($0.age ?? 99, $0.sort ?? 0) < ($1.age ?? 99, $1.sort ?? 0) }
        let first = everyone ? nil : rest.map { r in people.first { $0.id == r.travellerId } } ?? self.people.first
        _who = State(initialValue: first?.id)
        _age = State(initialValue: first?.age)
        _from = State(initialValue: Self.date(rest?.from ?? "13:00"))
        _to = State(initialValue: Self.date(rest?.to ?? "15:00"))
        _protect = State(initialValue: rest?.protect ?? true)
    }

    // The clock on the wall, whatever the phone's time zone or calendar: only the hour and minute are used.
    private static func date(_ hhmm: String) -> Date {
        let p = hhmm.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 13, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
    }
    private static func hhmm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    var body: some View {
        Form {
            if !everyone {
                Section {
                    if rest == nil {
                        Picker("Traveller", selection: $who) { ForEach(people) { Text(verbatim: $0.name).tag(Optional($0.id)) } }
                            .accessibilityIdentifier("restTraveller")
                    } else { LabeledContent("Traveller") { Text(verbatim: people.first { $0.id == who }?.name ?? "") } }
                    Picker("Age", selection: Binding(get: { age.flatMap { $0 < 18 ? $0 : nil } }, set: { age = $0 })) {
                        Text("Adult").tag(Int?.none)
                        Text("Under 1").tag(Optional(0))
                        ForEach(1..<18, id: \.self) { n in Text("\(n) years").tag(Optional(n)) }
                    }
                    .accessibilityIdentifier("restAge")
                } footer: { Text("For children, 0 to 17. An age in years is enough; no date of birth.") }
            }
            Section {
                DatePicker("Starts", selection: $from, displayedComponents: .hourAndMinute).accessibilityIdentifier("restFrom")
                DatePicker("Ends", selection: $to, displayedComponents: .hourAndMinute).accessibilityIdentifier("restTo")
                Toggle("Keep this time free", isOn: $protect).accessibilityIdentifier("restProtect")
            } footer: { Text("We tell you when a plan overlaps it, every day of the trip.") }
            if let error { Section { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) } }
            if let rest {
                Section { Button("Remove", role: .destructive) { run { try await model.service.removeRest(trip: model.id, id: rest.id) } }.disabled(busy).accessibilityIdentifier("removeRest") }
            }
        }
        .tint(Theme.blue)
        .onChange(of: who) { _, new in age = people.first { $0.id == new }?.age }
        .safeAreaInset(edge: .bottom) {
            Button { save() } label: { Text("Save").frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent).tint(Theme.blue).controlSize(.large)
                .disabled(busy)
                .accessibilityIdentifier("saveRest")
                .padding(.horizontal, 20).padding(.vertical, 10)
        }
        .navigationTitle(rest == nil ? "Add a rest time" : "Edit rest time")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func save() {
        run {
            if let who, let person = people.first(where: { $0.id == who }), person.age != age {
                model.full?.travellers = try await model.service.setTravellerAge(who, age: age)
            }
            return try await model.service.setRest(trip: model.id, ["traveller_id": .num(who.map(Double.init)), "from": .string(Self.hhmm(from)), "to": .string(Self.hhmm(to)), "protect": .bool(protect)])
        }
    }

    private func run(_ op: @escaping () async throws -> FamilyTimes) {
        guard !busy else { return }
        busy = true; error = nil
        Task {
            do {
                let new = try await op()
                withAnimation(Theme.spring) { model.full?.family = new }
                dismiss()
            } catch { withAnimation { self.error = FamilyWords.say(error) } }
            busy = false
        }
    }
}

// MARK: - Places

struct FamilyPlacesView: View {
    var model: TripModel
    var day: String?
    @State private var kind = FamilyKind.food
    @State private var needs: Set<PlaceNeed> = [.stroller, .changing]
    @State private var near: Int?
    @State private var found: FamilyPlaces?
    @State private var unsure = false
    @State private var order = FamilyPlaces.Order.best
    @State private var open: String?
    @State private var added: Set<String> = []
    @State private var busy = false
    @State private var error: String?
    @State private var mapPlace: FamilyPlace?
    @State private var choosingMaps = false

    /// The day's activities and meals that are on the map.
    private var spots: [Item] {
        guard let day else { return [] }
        return (model.full?.items(on: day) ?? []).filter { $0.startDate == day && $0.lat != nil && ($0.kind == .activity || $0.kind == .food) }
    }

    var body: some View {
        List {
            Section {
                Picker("Kind of place", selection: $kind) { ForEach(FamilyKind.allCases, id: \.self) { Text(FamilyWords.kind($0)).tag($0) } }.accessibilityIdentifier("placeKind")
                Picker("Near", selection: $near) {
                    Text("Where we stay").tag(Int?.none)
                    ForEach(spots) { Text(verbatim: $0.title).tag(Optional($0.id)) }
                }
                .accessibilityIdentifier("placeNear")
            }
            Section("What it needs to have") {
                ForEach(PlaceNeed.allCases, id: \.self) { n in
                    Toggle(isOn: Binding(get: { needs.contains(n) }, set: { on in if on { needs.insert(n) } else { needs.remove(n) } })) { Text(FamilyWords.need(n)) }
                        .accessibilityIdentifier("need-\(n.rawValue)")
                }
            }
            Section {
                Button { search() } label: {
                    HStack { if busy { ProgressView() } else { Image(systemName: "magnifyingglass") }; Text("Show matching places") }.frame(maxWidth: .infinity)
                }
                .disabled(busy)
                .accessibilityIdentifier("searchPlaces")
                if let error { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) }
            }
            if let found { results(found) }
        }
        .tint(Theme.blue)
        // Changed filters make the list on screen the answer to another question.
        .onChange(of: kind) { found = nil }
        .onChange(of: needs) { found = nil }
        .onChange(of: near) { found = nil }
        .navigationTitle("Family-friendly places")
        .navigationBarTitleDisplayMode(.inline)
        .mapsChooser(mapPlace?.name ?? "", isPresented: $choosingMaps) { app in
            if let p = mapPlace { MapsOpener.place(MapStop(name: p.name, lat: p.lat, lng: p.lng), in: app) }
        }
    }

    @ViewBuilder private func results(_ r: FamilyPlaces) -> some View {
        let list = r.list(unsure: unsure, by: order)
        Section {
            if r.unconfirmed > 0 { Toggle("Show \(r.unconfirmed) more where the map doesn't say", isOn: $unsure).accessibilityIdentifier("showUnsure") }
            if list.count > 1 {
                Picker("Sort by", selection: $order) {
                    Text("Best fit").tag(FamilyPlaces.Order.best)
                    Text("Nearest").tag(FamilyPlaces.Order.near)
                    Text("Open latest").tag(FamilyPlaces.Order.late)
                }
                .accessibilityIdentifier("sortPlaces")
            }
        } header: { Text("Near \(r.near)") } footer: {
            Text("\(r.places.filter(\.confirmed).count) places confirm what you ticked.")
                + Text(verbatim: day != nil && model.full?.family?.rests.contains(where: \.protect) == true ? " " + String(localized: "Times are after the rest.") : "")
        }
        if list.isEmpty {
            Section { Text(r.unconfirmed > 0 ? "No place confirms everything you ticked. Show the ones the map says nothing about, or untick something." : "Nothing found nearby. Try another kind of place.").font(Theme.small).foregroundStyle(Theme.muted) }
        }
        ForEach(list) { p in Section { card(p) } }
        Section {} footer: { Text("Access details come from OpenStreetMap contributors and can be out of date. Call ahead when it matters. © OpenStreetMap contributors") }
    }

    @ViewBuilder private func card(_ p: FamilyPlace) -> some View {
        Button { withAnimation(Theme.spring) { open = open == p.osm ? nil : p.osm } } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: p.name).font(Theme.title).foregroundStyle(Theme.ink)
                Flow(spacing: 10) {
                    if let at = p.at { Label("Free at \(Fmt.time(at))", systemImage: "clock") }
                    if p.walkMin <= 45 { Label("\(p.walkMin) min walk", systemImage: "figure.walk") }
                    else { Label { Text(verbatim: Measurement(value: p.distanceKm, unit: UnitLength.kilometers).formatted(.measurement(width: .abbreviated, usage: .road))) } icon: { Image(systemName: "figure.walk") } }
                    if p.closed == true { Text("Closed that day").foregroundStyle(Theme.red) } else if let u = p.openUntil { Text("Open until \(Fmt.time(u))") }
                }
                .font(Theme.small).foregroundStyle(Theme.muted)
                Flow(spacing: 6) {
                    ForEach(PlaceNeed.allCases.filter { needs.contains($0) || p.facts[$0] == .yes }, id: \.self) { fact($0, p.facts[$0]) }
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("place-\(p.osm)")
        if open == p.osm {
            if let a = p.address, !a.isEmpty { Label { Text(verbatim: a) } icon: { Image(systemName: "mappin") }.font(Theme.small) }
            Label {
                if let h = p.hours, !h.isEmpty { Text(verbatim: h) } else { Text("Opening hours aren't on the map") }
            } icon: { Image(systemName: "clock") }
            .font(Theme.small)
            if model.canEdit, let day {
                if added.contains(p.osm) { Label("Added as an idea", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.green).accessibilityIdentifier("placeAdded") }
                else {
                    Button { add(p, day) } label: {
                        Label(p.at.map { String(localized: "Add to \(Fmt.weekdayDate(day)), \(Fmt.time($0))") } ?? String(localized: "Add to \(Fmt.weekdayDate(day))"), systemImage: "calendar.badge.plus")
                    }
                    .disabled(busy)
                    .accessibilityIdentifier("addPlace")
                }
            }
            Button { mapPlace = p; choosingMaps = true } label: { Label("Open in Maps", systemImage: "map") }.accessibilityIdentifier("placeMap")
        }
    }

    private func fact(_ n: PlaceNeed, _ a: Access) -> some View {
        HStack(spacing: 4) {
            Image(systemName: a == .yes ? "checkmark" : a == .unknown ? "questionmark" : "minus").font(.system(size: 10, weight: .bold))
            Text(FamilyWords.need(n)) + Text(verbatim: ": ") + Text(FamilyWords.fact(a))
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(a == .yes ? Theme.green : Theme.muted)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(a == .yes ? Theme.green.opacity(0.12) : Theme.line.opacity(0.6), in: .capsule)
    }

    private func search() {
        guard !busy else { return }
        busy = true; error = nil; open = nil
        Task {
            do {
                let r = try await model.service.familyPlaces(trip: model.id, kind: kind, needs: PlaceNeed.allCases.filter { needs.contains($0) }, date: day, near: near)
                withAnimation(Theme.spring) { found = r }
            } catch { withAnimation { self.error = FamilyWords.say(error) } }
            busy = false
        }
    }

    private func add(_ p: FamilyPlace, _ day: String) {
        guard !busy else { return }
        busy = true; error = nil
        Task {
            do {
                let item = try await model.service.addFamilyPlace(trip: model.id, p.plan(on: day))
                withAnimation(Theme.spring) { model.full?.items.append(item); _ = added.insert(p.osm) }
            } catch { withAnimation { self.error = FamilyWords.say(error) } }
            busy = false
        }
    }
}
