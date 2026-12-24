import SwiftUI
import MapKit
import TravelKit

/// Day by day: a map of the day's places with the route and a plane flying along it, glass day chips
/// and a sliding pager of the day's plans.
struct DaysView: View {
    @Environment(TripModel.self) private var model
    var openChecklist: () -> Void
    @Binding var day: String
    @State private var camera: MapCameraPosition = .automatic
    @State private var progress: Double = 0
    @State private var openItem: Item?
    @State private var newPlan: NewPlan?
    @State private var saved: Item?
    @State private var choosingMaps = false
    @State private var family = false
    @State private var reviewing = false
    /// The moves that undo the last change, kept while this screen is open.
    @State private var moved: (day: String, undo: [PlanMove])?
    @State private var undoing = false
    @State private var finding = false
    @State private var importing = false
    /// The idea "View saved ideas" goes to, and the post it came from.
    @State private var viewing: PostSaved?
    @State private var importedFrom: (link: String, before: Set<Int>)?
    @State private var focus: Int?
    @AccessibilityFocusState private var spoken: Int?
    @Namespace private var chipNS

    var body: some View {
        if let full = model.full {
            let days = full.planDays
            VStack(spacing: 0) {
                map(full)
                    .frame(height: 300)
                    .overlay(alignment: .bottom) { chips(days) }
                    .overlay(alignment: .topTrailing) {
                        if stops(full).count >= 1 {
                            Button { choosingMaps = true } label: {
                                Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .buttonStyle(.glass)
                            .mapsChooser(String(localized: "Directions"), isPresented: $choosingMaps) { openDirections(full, in: $0) }
                            .padding(12)
                            .accessibilityIdentifier("directions")
                        }
                    }
                if days.isEmpty {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                importEntry
                                savedIdeas(full)
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 16)
                        }
                        .onChange(of: focus, initial: true) { _, id in show(id, proxy) }
                    }
                } else {
                    TabView(selection: $day) {
                        ForEach(days, id: \.self) { d in
                            dayPage(full, d).tag(d)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                }
            }
            .screenBackground()
            .navigationTitle(day.isEmpty ? String(localized: "Days") : day.hasPrefix("#") ? String(localized: "Day \(dayIndex(full, day))") : Fmt.longDate(day))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.canEdit {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { newPlan = NewPlan(date: day) } label: { Image(systemName: "plus") }.accessibilityIdentifier("addPlan")
                    }
                }
            }
            .onAppear { if !full.planDays.contains(day) { day = full.currentDay() ?? full.planDays.first ?? "" } }
            .onChange(of: model.showDay, initial: true) { _, d in
                guard let d else { return }
                if full.planDays.contains(d) { day = d }
                model.showDay = nil
            }
            // QA F-71: run again when a plan's pin arrives (the server places it a few seconds after saving).
            .task(id: pins(full)) {
                if let f = model.full { await flyRoute(f) }
            }
            // "View saved ideas" on another trip opened this one: go to the idea it asked for.
            .onAppear {
                if let next = IdeaFocus.next, next.trip == model.id { IdeaFocus.next = nil; focusIdea(next.link, before: []) }
            }
            .sheet(isPresented: $importing, onDismiss: viewSaved) {
                SocialImportView(service: model.service, trip: model.id) { link, saved in
                    importedFrom = (link, Set(unscheduled(model.full).map(\.id)))
                    viewing = saved
                } changed: {
                    Task { await model.load() }
                }
            }
            .sheet(item: $openItem) { item in BookingDetail(item: item).environment(model) }
            .sheet(isPresented: $finding) { FindPlaceView(model: model, day: day) { d in finding = false; withAnimation(Theme.spring) { day = d } } }
            .sheet(isPresented: $family) { FamilyView(model: model, day: day.hasPrefix("#") || day.isEmpty ? nil : day) }
            .sheet(isPresented: $reviewing) {
                DayReview(model: model, day: day, conflicts: full.conflicts(on: day)) { undo in withAnimation(Theme.spring) { moved = (day, undo) } }
            }
            .sheet(item: $newPlan) { new in
                PlanForm(item: nil, defaultDate: new.date, defaultKind: new.kind, added: reveal).environment(model)
            }
            .sensoryFeedback(.selection, trigger: day)
        }
    }

    /// 1 for the trip's first day.
    func dayIndex(_ full: TripFull, _ d: String) -> Int { (full.planDays.firstIndex(of: d) ?? 0) + 1 }

    /// The day and where its pins are: changes when the day changes or a plan's place arrives.
    func pins(_ full: TripFull) -> String {
        ([day] + stops(full).map { i in "\(i.id):\(i.lat ?? 0),\(i.lng ?? 0)" }).joined(separator: ";")
    }

    func stops(_ full: TripFull) -> [Item] {
        full.items(on: day).filter { $0.lat != nil && $0.lng != nil }
    }

    func map(_ full: TripFull) -> some View {
        let s = stops(full)
        let coords = s.map { CLLocationCoordinate2D(latitude: $0.lat!, longitude: $0.lng!) }
        return Map(position: $camera) {
            ForEach(Array(s.enumerated()), id: \.element.id) { i, item in
                Annotation(item.title, coordinate: coords[i], anchor: .bottom) {
                    Button { openItem = item } label: {
                        ZStack {
                            Circle().fill(Theme.color(for: item.kind)).frame(width: 34, height: 34)
                                .overlay(Circle().stroke(.white, lineWidth: 3))
                                .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                            Text(verbatim: "\(i + 1)").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(.press)
                }
                .annotationTitles(.hidden)
            }
            if coords.count > 1 {
                MapPolyline(coordinates: coords)
                    .stroke(Theme.blue.opacity(0.85), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [2, 8]))
                Annotation("", coordinate: point(along: coords, at: progress)) {
                    Image(systemName: "airplane")
                        .font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.blue)
                        .rotationEffect(.radians(heading(along: coords, at: progress)))
                        .padding(7).background(.white, in: .circle)
                        .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls { MapCompass() }
        .overlay {
            if s.isEmpty {
                Label("No places on this day yet", systemImage: "mappin.slash")
                    .font(.system(size: 14, weight: .medium))
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .glassEffect(.regular, in: .capsule)
            }
        }
    }

    func chips(_ days: [String]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(Array(days.enumerated()), id: \.element) { i, d in
                            Button { withAnimation(Theme.spring) { day = d } } label: {
                                VStack(spacing: 1) {
                                    Text(Fmt.date(d).map { Fmt.weekday($0) } ?? "").font(.system(size: 11, weight: .medium))
                                    Text(Fmt.date(d).map { Fmt.dayNum($0) } ?? "\(i + 1)").font(.system(size: 17, weight: .semibold))
                                }
                                .foregroundStyle(d == day ? .white : Theme.ink)
                                .frame(width: 48, height: 52)
                                .background {
                                    if d == day {
                                        RoundedRectangle(cornerRadius: 16).fill(Theme.blue).matchedGeometryEffect(id: "chip", in: chipNS)
                                    }
                                }
                                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
                            }
                            .buttonStyle(.plain)
                            .id(d)
                            .accessibilityIdentifier("day-\(i + 1)")
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
            .padding(.bottom, 10)
            .onChange(of: day) { _, d in withAnimation(Theme.spring) { proxy.scrollTo(d, anchor: .center) } }
            .onAppear { proxy.scrollTo(day, anchor: .center) }
        }
    }

    func dayPage(_ full: TripFull, _ d: String) -> some View {
        let items = full.items(on: d), clashes = full.conflicts(on: d)
        let index = dayIndex(full, d)
        return ScrollViewReader { proxy in ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Day \(index)").font(Theme.display(24)).foregroundStyle(Theme.ink)
                    Text(Fmt.weekdayDate(d)).font(Theme.body).foregroundStyle(Theme.muted)
                    Spacer()
                }
                .padding(.top, 16)
                if let city = full.dayCities()[d] {
                    Label(city, systemImage: "mappin.and.ellipse").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.muted)
                        .accessibilityIdentifier("dayCity")
                }
                if let saved, saved.startDate == d { SavedNotice(text: "Saved on Day \(index)") }
                if moved?.day == d { MovedNotice(busy: undoing) { undoMove() } }
                if !clashes.isEmpty { RestWarning(conflicts: clashes, full: full, review: model.canEdit ? { reviewing = true } : nil) }
                importEntry
                if items.isEmpty {
                    EmptyState(symbol: "sun.horizon.fill", title: "A free day", text: "Nothing planned yet. Tap + to add a plan, or ask AI for ideas.")
                    if model.canEdit {
                        Button { newPlan = NewPlan(kind: .activity, date: d) } label: { Text("Add activity").frame(maxWidth: .infinity) }
                            .buttonStyle(.glassProminent).controlSize(.large)
                            .accessibilityIdentifier("addActivity")
                    }
                }
                ForEach(full.timeline(on: d)) { entry in
                    switch entry {
                    case .plan(let item):
                        Button { openItem = item } label: { PlanRow(item: item, day: d.hasPrefix("#") ? nil : d) }
                            .buttonStyle(.press)
                            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                    case .rest(let rest):
                        RestRow(rest: rest, full: full)
                    }
                }
                DayTasks(day: d, openChecklist: openChecklist).padding(.top, 8)
                if model.canEdit, full.family != nil, !d.hasPrefix("#") {
                    Button { finding = true } label: { FindPlaceEntry() }
                        .buttonStyle(.press)
                        .padding(.top, 8)
                        .accessibilityIdentifier("findPlace")
                }
                savedIdeas(full)
                // Not there with a server that doesn't have family times yet.
                if let times = full.family, model.canEdit || !times.rests.isEmpty {
                    Button { family = true } label: { FamilyEntry(full: full) }
                        .buttonStyle(.press)
                        .padding(.top, 8)
                        .accessibilityIdentifier("familyEntry")
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .refreshable { await model.refresh() }
        // Also when this page becomes the shown one: the day may be picked after the idea is asked for.
        .onChange(of: "\(focus ?? 0) \(d == day)", initial: true) { if d == day { show(focus, proxy) } }
        }
    }

    @ViewBuilder
    var importEntry: some View {
        if model.canEdit, SocialImportSwitch.on {
            Button { importing = true } label: {
                Label("Import from social media", systemImage: "link")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.blue)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .padding(.horizontal, 12)
                    .background(Theme.soft, in: .capsule)
            }
            .buttonStyle(.press)
            .accessibilityIdentifier("socialImport")
        }
    }

    func unscheduled(_ full: TripFull?) -> [Item] {
        (full?.items ?? []).filter { $0.status == .idea && $0.startDate == nil && $0.day == nil && $0.kind != .note }
    }

    /// After the import sheet closes with "View saved ideas".
    func viewSaved() {
        guard let saved = viewing, let from = importedFrom else { return }
        viewing = nil
        importedFrom = nil
        if saved.tripId == model.id {
            Task { await model.load(); focusIdea(from.link, before: from.before) }
        } else {
            // Another trip was picked: open it, as a notification's "Open in trip" does.
            IdeaFocus.next = (saved.tripId, from.link)
            PushCenter.shared.route = .made(saved.tripId, section: "days")
        }
    }

    /// The first new idea; when nothing was new, the one already there from this post.
    func focusIdea(_ link: String, before: Set<Int>) {
        let all = unscheduled(model.full)
        focus = (all.first { !before.contains($0.id) && $0.url == link } ?? all.first { $0.url == link } ?? all.first { !before.contains($0.id) })?.id
    }

    func show(_ id: Int?, _ proxy: ScrollViewProxy) {
        guard let id else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(Theme.spring) { proxy.scrollTo("idea-\(id)", anchor: .center) }
            spoken = id
            focus = nil
        }
    }

    /// Turns to the new plan's day.
    func reveal(_ item: Item) {
        saved = item
        if let d = item.startDate, model.full?.planDays.contains(d) == true { withAnimation(Theme.spring) { day = d } }
    }

    /// Places saved from other apps have no date yet, so no day lists them: they sit under every day.
    @ViewBuilder
    func savedIdeas(_ full: TripFull) -> some View {
        let ideas = unscheduled(full)
        if !ideas.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Saved ideas")
                ForEach(ideas) { item in
                    Button { openItem = item } label: { PlanRow(item: item) }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("idea-\(item.id)")
                        .accessibilityFocused($spoken, equals: item.id)
                        .id("idea-\(item.id)")
                }
            }
            .padding(.top, 8)
        }
    }

    func undoMove() {
        guard let m = moved, !undoing else { return }
        undoing = true
        Task {
            do {
                _ = try await model.service.movePlans(trip: model.id, m.undo)
                await model.load()
            } catch {
                withAnimation {
                    model.error = (error as? APIError)?.reason == "changed" ? String(localized: "The day changed since then, so it can't be undone. Edit the plan instead.") : FamilyWords.say(error)
                }
            }
            withAnimation(Theme.spring) { moved = nil }
            undoing = false
        }
    }

    /// Fits the map to the day's places, then flies the plane from the first stop to the last.
    func flyRoute(_ full: TripFull) async {
        let coords = stops(full).map { CLLocationCoordinate2D(latitude: $0.lat!, longitude: $0.lng!) }
        // A day without places shows the trip's places, not the whole continent (QA F-71).
        let around = coords.isEmpty ? full.items.compactMap { i in i.lat.flatMap { lat in i.lng.map { CLLocationCoordinate2D(latitude: lat, longitude: $0) } } } : coords
        withAnimation(.smooth(duration: 0.8)) { camera = region(around).map { MapCameraPosition.region($0) } ?? MapCameraPosition.automatic }
        progress = 0
        guard coords.count > 1 else { return }
        try? await Task.sleep(for: .milliseconds(700))
        let start = Date()
        let duration = 3.5
        while !Task.isCancelled {
            let t = min(1, Date().timeIntervalSince(start) / duration)
            progress = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
            if t >= 1 { break }
            try? await Task.sleep(for: .milliseconds(33))
        }
    }

    func region(_ c: [CLLocationCoordinate2D]) -> MKCoordinateRegion? {
        guard !c.isEmpty else { return nil }
        let lats = c.map(\.latitude), lngs = c.map(\.longitude)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lngs.min()! + lngs.max()!) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max(0.02, (lats.max()! - lats.min()!) * 1.6 + 0.01), longitudeDelta: max(0.02, (lngs.max()! - lngs.min()!) * 1.6 + 0.01))
        // Leave room below for the day chips.
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: center.latitude - span.latitudeDelta * 0.12, longitude: center.longitude), span: span)
    }

    func segments(_ c: [CLLocationCoordinate2D]) -> [Double] {
        zip(c, c.dropFirst()).map { hypot($1.latitude - $0.latitude, $1.longitude - $0.longitude) }
    }

    func point(along c: [CLLocationCoordinate2D], at p: Double) -> CLLocationCoordinate2D {
        let seg = segments(c)
        let total = seg.reduce(0, +)
        guard total > 0 else { return c[0] }
        var left = p * total
        for (i, len) in seg.enumerated() {
            if left <= len || i == seg.count - 1 {
                let f = len > 0 ? min(1, left / len) : 0
                return CLLocationCoordinate2D(latitude: c[i].latitude + (c[i + 1].latitude - c[i].latitude) * f,
                                              longitude: c[i].longitude + (c[i + 1].longitude - c[i].longitude) * f)
            }
            left -= len
        }
        return c.last!
    }

    func heading(along c: [CLLocationCoordinate2D], at p: Double) -> Double {
        let a = point(along: c, at: max(0, p - 0.01)), b = point(along: c, at: min(1, p + 0.01))
        // The airplane symbol points right (east); screen y grows southward.
        return atan2(-(b.latitude - a.latitude), b.longitude - a.longitude)
    }

    func openDirections(_ full: TripFull, in app: MapsApp) {
        MapsOpener.directions(to: stops(full).map { MapStop(name: $0.title, lat: $0.lat, lng: $0.lng) }, in: app)
    }
}
