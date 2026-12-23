import SwiftUI
import TravelKit

// A stop near one of the day's plans (#148): find it on the map, see what's known and who says so, choose the day and
// time, add it. Works the same when there's no rating or nobody answers for one.

/// The way in, under the day's plans.
struct FindPlaceEntry: View {
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "mappin.and.ellipse").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40).background(Theme.orange, in: .rect(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Find a nearby place").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                Text("Cafes, museums, parks and shops near your plans").font(Theme.small).foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
        }
        .card(padding: 14)
        .contentShape(.rect)
    }
}

private func kindName(_ k: SpotKind) -> LocalizedStringKey {
    switch k {
    case .cafe: "Cafes"
    case .food: "Restaurants and cafes"
    case .sights: "Sights"
    case .museum: "Museums"
    case .park: "Parks and gardens"
    case .play: "Playgrounds, zoos and aquariums"
    case .shop: "Supermarkets and pharmacies"
    }
}

struct FindPlaceView: View {
    enum Step: Hashable { case details(FamilyPlace, near: String), time(FamilyPlace), added(Item) }

    var model: TripModel
    var day: String
    /// Closes the finder on that day.
    var open: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Step] = []
    @State private var q: PlaceSearch
    @State private var found: FamilyPlaces?
    @State private var busy = false
    @State private var error: String?

    init(model: TripModel, day: String, open: @escaping (String) -> Void) {
        self.model = model; self.day = day; self.open = open
        _q = State(initialValue: PlaceSearch(date: day, near: Self.spots(model, day).first?.id))
    }

    /// The day's activities and meals that are on the map.
    private static func spots(_ model: TripModel, _ day: String) -> [Item] {
        (model.full?.items(on: day) ?? []).filter { $0.startDate == day && $0.lat != nil && ($0.kind == .activity || $0.kind == .food) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                Section {
                    Picker("Kind of place", selection: $q.kind) { ForEach(SpotKind.allCases, id: \.self) { Text(kindName($0)).tag($0) } }.accessibilityIdentifier("spotKind")
                    Picker("Near", selection: $q.near) {
                        Text("Where we stay").tag(Int?.none)
                        ForEach(Self.spots(model, day)) { Text(verbatim: $0.title).tag(Optional($0.id)) }
                    }
                    .accessibilityIdentifier("spotNear")
                    TextField("Name (optional)", text: $q.name).submitLabel(.search).onSubmit { search() }.accessibilityIdentifier("spotName")
                }
                Section {
                    Toggle("Open when we arrive", isOn: $q.open).accessibilityIdentifier("spotOpen")
                } footer: { Text("Only places whose opening hours are on the map") }
                if let error { Section { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) } }
                if let found { results(found) }
            }
            .tint(Theme.blue)
            // Changed filters make the list on screen the answer to another question.
            .onChange(of: q) { old, new in
                var same = old; same.wide = new.wide
                if same != new { found = nil; q.wide = false }
            }
            .bottomAction(on: .form) {
                if found == nil {
                    Button { search() } label: { HStack { if busy { ProgressView() } else { Image(systemName: "magnifyingglass") }; Text("Show places") } }
                        .disabled(busy)
                        .accessibilityIdentifier("searchSpots")
                } else if !q.wide {
                    Button { search(wide: true) } label: { HStack { if busy { ProgressView() } else { Image(systemName: "magnifyingglass") }; Text("Expand search area") } }
                        .disabled(busy)
                        .accessibilityIdentifier("widerSearch")
                }
            }
            .navigationTitle("Find a place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .details(let p, let near): SpotDetails(model: model, place: p, near: near) { path.append(.time(p)) }
                case .time(let p): SpotTime(model: model, place: p, day: day) { path = [.added($0)] }
                case .added(let i): SpotAdded(model: model, item: i, open: open) { path = [] }
                }
            }
        }
    }

    @ViewBuilder private func results(_ r: FamilyPlaces) -> some View {
        if r.places.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No matches for these filters").font(Theme.title).foregroundStyle(Theme.ink)
                    Group { if q.wide { Text("Try another kind of place or another name.") } else { Text("Try a wider area or another name.") } }
                        .font(Theme.small).foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("noSpots")
            }
        } else {
            Section {
                ForEach(Array(r.places.enumerated()), id: \.element.id) { n, p in
                    NavigationLink(value: Step.details(p, near: r.near)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: p.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                            HStack(spacing: 10) {
                                SpotWalk(place: p)
                                if p.closed == true { Text("Closed that day").foregroundStyle(Theme.red) } else if let u = p.openUntil { Text("Open until \(Fmt.time(u))") }
                            }
                            .font(Theme.small).foregroundStyle(Theme.muted)
                        }
                    }
                    .accessibilityIdentifier("spot-\(n + 1)")
                }
            } header: { Text("Near \(r.near)") } footer: { Text(verbatim: "© OpenStreetMap contributors") }
        }
    }

    private func search(wide: Bool = false) {
        guard !busy else { return }
        busy = true; error = nil
        var ask = q
        ask.wide = wide; ask.name = q.name.trimmingCharacters(in: .whitespaces)
        let asked = q
        Task {
            do {
                let r = try await model.service.findPlaces(trip: model.id, ask)
                if q == asked { q.wide = wide; withAnimation(Theme.spring) { found = r } }
            } catch { withAnimation { self.error = FamilyWords.say(error) } }
            busy = false
        }
    }
}

private struct SpotWalk: View {
    var place: FamilyPlace
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "figure.walk").accessibilityHidden(true)
            if place.walkMin <= 45 { Text("\(place.walkMin) min walk") }
            else { Text(verbatim: Measurement(value: place.distanceKm, unit: UnitLength.kilometers).formatted(.measurement(width: .abbreviated, usage: .road))) }
        }
    }
}

// MARK: - Details

/// What's known about it, each with where it comes from.
private struct SpotDetails: View {
    var model: TripModel
    var place: FamilyPlace
    var near: String
    var next: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var info: PlaceInfo?
    @State private var asked = false
    @State private var choosingMaps = false

    var body: some View {
        Form {
            if let info, let photo = info.photo {
                Section {
                    RemoteImage(path: photo, service: model.service).frame(maxWidth: .infinity).frame(height: 190).clipped()
                        .listRowInsets(EdgeInsets())
                        .accessibilityHidden(true)
                } footer: { if let c = info.photoCredit { Text("Photo: \(c)") } }
            }
            Section {
                if !asked { HStack { Spacer(); ProgressView(); Spacer() } }
                else if let info, let score = info.ratingText(Fmt.locale) {
                    VStack(alignment: .leading, spacing: 4) {
                        let by = [info.ratingSourceName, info.reviews.map { String(localized: "\($0) reviews") }].compactMap { $0 }
                        if !by.isEmpty { Text(verbatim: by.joined(separator: " · ")).font(Theme.small).foregroundStyle(Theme.muted) }
                        HStack(spacing: 8) {
                            Image(systemName: "star.fill").foregroundStyle(Theme.orange).accessibilityHidden(true)
                            Text("\(score) out of 5").font(Theme.display(22)).foregroundStyle(Theme.ink)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("spotScore")
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Ratings are unavailable").font(Theme.title).foregroundStyle(Theme.ink)
                        Text("No score is shown until a source has one.").font(Theme.small).foregroundStyle(Theme.muted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("spotNoScore")
                }
            }
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Opening hours").font(Theme.small).foregroundStyle(Theme.muted)
                    hours
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("spotHours")
                if let p = info?.priceSymbols { LabeledContent("Price level") { Text(verbatim: p) } }
                LabeledContent("From \(near)") { SpotWalk(place: place) }
                if let a = info?.address ?? place.address, !a.isEmpty { Text(verbatim: a) }
            }
            Section {
                if info?.rating != nil, let u = info?.googleMapsUrl.flatMap(URL.init(string:)) { link("Read reviews on Google Maps", "star.bubble", id: "spotReviews") { openURL(u) } }
                if let u = (info?.website ?? place.website).flatMap(URL.init(string:)) { link("Open the place's website", "safari", id: "spotWebsite") { openURL(u) } }
                link("View route", "arrow.triangle.turn.up.right.diamond", id: "spotRoute") { choosingMaps = true }
            } footer: { Text(verbatim: "© OpenStreetMap contributors") }
        }
        .tint(Theme.blue)
        .bottomAction(on: .form) {
            Button(action: next) { if !asked || info?.rating != nil { Text("Choose a time") } else { Text("Use place without a rating") } }
                .disabled(!asked)
                .accessibilityIdentifier("chooseTime")
        }
        .navigationTitle(place.name)
        .navigationBarTitleDisplayMode(.inline)
        .mapsChooser(place.name, isPresented: $choosingMaps) { MapsOpener.place(MapStop(name: place.name, lat: place.lat, lng: place.lng), in: $0) }
        .task {
            guard !asked else { return }
            // Nobody answering is the same as nobody having a rating: the place can still be used.
            let r = try? await model.service.placesInfo(destination: model.full?.trip.destinations ?? "", places: [PlaceQuery(name: place.name, area: place.address ?? "", lat: place.lat, lng: place.lng)])
            guard !Task.isCancelled else { return }
            withAnimation { info = r?.places.first ?? nil; asked = true }
        }
    }

    @ViewBuilder private var hours: some View {
        if let lines = info?.openHours, !lines.isEmpty {
            ForEach(lines, id: \.self) { Text(verbatim: $0) }
            if let s = info?.ratingSourceName { Text(verbatim: s).font(Theme.small).foregroundStyle(Theme.muted) }
        } else if let h = place.hours, !h.isEmpty {
            Text(verbatim: OSMHours.text(h, .init(always: String(localized: "Open 24 hours"), closed: String(localized: "hours.closed", defaultValue: "Closed"), holidays: String(localized: "Holidays")),
                                         weekday: { Fmt.date("2024-01-0\($0 + 1)").map { Fmt.weekday($0) } ?? "" }, time: { Fmt.time($0) }))
            Text(verbatim: "OpenStreetMap").font(Theme.small).foregroundStyle(Theme.muted)
        } else { Text("Opening hours could not be confirmed.") }
    }

    private func link(_ title: LocalizedStringKey, _ icon: String, id: String, run: @escaping () -> Void) -> some View {
        Button(action: run) { Label(title, systemImage: icon) }.accessibilityIdentifier(id)
    }
}

// MARK: - Day and time

private struct SpotTime: View {
    var model: TripModel
    var place: FamilyPlace
    var added: (Item) -> Void
    @State private var day: String
    @State private var from: Date
    @State private var to: Date
    @State private var busy = false
    @State private var error: String?

    init(model: TripModel, place: FamilyPlace, day: String, added: @escaping (Item) -> Void) {
        self.model = model; self.place = place; self.added = added
        _day = State(initialValue: day)
        _from = State(initialValue: Self.date(place.at ?? "10:00"))
        _to = State(initialValue: Self.date(place.atEnd ?? "11:00"))
    }

    // The clock on the wall, whatever the phone's time zone or calendar: only the hour and minute are used.
    private static func date(_ hhmm: String) -> Date {
        let p = hhmm.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 10, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
    }
    private static func hhmm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    private var good: Bool { Self.hhmm(to) > Self.hhmm(from) }

    var body: some View {
        Form {
            Section {
                Picker("Day", selection: $day) { ForEach((model.full?.planDays ?? [day]).filter { !$0.hasPrefix("#") }, id: \.self) { Text(verbatim: Fmt.weekdayDate($0)).tag($0) } }
                    .accessibilityIdentifier("spotDay")
                DatePicker("Starts", selection: $from, displayedComponents: .hourAndMinute).accessibilityIdentifier("spotFrom")
                DatePicker("Ends", selection: $to, displayedComponents: .hourAndMinute).accessibilityIdentifier("spotTo")
            } footer: { note }
            if let error { Section { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) } }
        }
        .tint(Theme.blue)
        // The end moves along, so the visit stays as long as it was.
        .onChange(of: from) { old, new in
            let end = to.addingTimeInterval(new.timeIntervalSince(old))
            if Self.hhmm(to) > Self.hhmm(old), Self.hhmm(end) > Self.hhmm(new) { to = end }
        }
        .bottomAction(on: .form) {
            Button { add() } label: { Text("Add to \(Fmt.weekdayDate(day))") }
                .disabled(busy || !good)
                .accessibilityIdentifier("addSpot")
        }
        .navigationTitle("Add \(place.name)")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var note: some View {
        let around = model.full?.around(Self.hhmm(from), Self.hhmm(to), on: day)
        if !good { Text("It ends before it starts.").foregroundStyle(Theme.red) }
        else if let i = around?.over, let t = i.startTime { Text("This overlaps \(i.title) at \(Fmt.time(t)).").foregroundStyle(Theme.orange).accessibilityIdentifier("spotOver") }
        else if let i = around?.next, let t = i.startTime { Text("Next plan: \(i.title) at \(Fmt.time(t)).").accessibilityIdentifier("spotNext") }
    }

    private func add() {
        guard !busy else { return }
        busy = true; error = nil
        var p = place
        p.at = Self.hhmm(from); p.atEnd = Self.hhmm(to)
        Task {
            do {
                let item = try await model.service.addFamilyPlace(trip: model.id, p.plan(on: day))
                withAnimation(Theme.spring) { model.full?.items.append(item) }
                added(item)
            } catch { withAnimation { self.error = FamilyWords.say(error) } }
            busy = false
        }
    }
}

// MARK: - Added

private struct SpotAdded: View {
    var model: TripModel
    var item: Item
    var open: (String) -> Void
    var undone: () -> Void
    @State private var busy = false
    @State private var error: String?

    private var day: String { item.startDate ?? "" }

    var body: some View {
        Form {
            Section {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(item.title) added at \(Fmt.time(item.startTime ?? ""))").font(Theme.title).foregroundStyle(Theme.ink)
                        Text("It's saved as an idea. Your other plans keep their times.").font(Theme.small).foregroundStyle(Theme.muted)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("spotAdded")
            }
            Section(Fmt.weekdayDate(day)) {
                ForEach(model.full?.timed(on: day) ?? []) { i in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(verbatim: Fmt.time(i.startTime ?? "")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted)
                        Text(verbatim: i.title).foregroundStyle(Theme.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Section {
                Button { undo() } label: { Label("Undo addition", systemImage: "arrow.uturn.backward") }.disabled(busy).accessibilityIdentifier("undoSpot")
                if let error { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) }
            }
        }
        .tint(Theme.blue)
        .bottomAction(on: .form) {
            Button { open(day) } label: { Text("Open \(Fmt.weekdayDate(day))") }.disabled(busy).accessibilityIdentifier("openSpotDay")
        }
        .navigationTitle("Place added")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: item.id)
    }

    private func undo() {
        guard !busy else { return }
        busy = true; error = nil
        Task {
            do {
                try await model.service.deleteItem(item.id)
                withAnimation(Theme.spring) { model.full?.items.removeAll { $0.id == item.id } }
                undone()
            } catch { withAnimation { self.error = FamilyWords.say(error) } }
            busy = false
        }
    }
}
