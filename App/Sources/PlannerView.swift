import SwiftUI
import MapKit
import TravelKit

/// The AI planner behind New trip: "Where do you want to go?", a few questions, then a day-by-day draft of
/// real places. Places are found on Apple Maps on the phone. Nothing is saved on the server until Create trip;
/// the chat and draft are kept on the phone so closing the screen doesn't lose them.
@MainActor @Observable
final class PlannerModel {
    struct Saved: Codable { var messages: [ChatMessage]; var draft: PlanDraft?; var chips: [String] }

    let service: any TravelService
    var messages: [ChatMessage] = []
    var draft: PlanDraft?
    var chips: [String] = []
    var thinking = false
    var creating = false
    var locating = false
    var error: String?
    var signedOut = false

    @ObservationIgnored private var found: [String: PlanPlace] = [:]
    @ObservationIgnored private var tried: Set<String> = []
    @ObservationIgnored private var region: MKCoordinateRegion?
    @ObservationIgnored private var regionFor = ""
    /// The demo never keeps its chat, so every demo run (and UI test) starts fresh.
    private var storeKey: String? { service.isDemo ? nil : "planner" }

    init(service: any TravelService) {
        self.service = service
        if let k = storeKey, let data = UserDefaults.standard.data(forKey: k), let s = try? JSONDecoder().decode(Saved.self, from: data) {
            messages = s.messages; draft = s.draft; chips = s.chips
        }
    }

    var hasDays: Bool { !(draft?.days.isEmpty ?? true) }

    func save() {
        guard let k = storeKey else { return }
        if messages.isEmpty && draft == nil { UserDefaults.standard.removeObject(forKey: k); return }
        if let data = try? JSONEncoder().encode(Saved(messages: Array(messages.suffix(60)), draft: draft, chips: chips)) { UserDefaults.standard.set(data, forKey: k) }
    }

    func reset() {
        messages = []; draft = nil; chips = []; error = nil; tried = []
        save()
    }

    /// One chat turn. Returns false when it failed, so the text can go back in the field.
    func send(_ text: String) async -> Bool {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !thinking else { return true }
        withAnimation(Theme.spring) {
            messages.append(ChatMessage(role: "user", content: q))
            chips = []; error = nil; thinking = true
        }
        defer { withAnimation(Theme.spring) { thinking = false }; save() }
        do {
            let r = try await service.plannerChat(messages: messages, draft: draft)
            withAnimation(Theme.spring) {
                messages.append(ChatMessage(role: "assistant", content: r.reply))
                chips = r.chips ?? []
                if var d = r.draft { fill(&d); draft = d }
            }
            Task { await locate() }
            return true
        } catch {
            if let e = error as? APIError, e.isSignedOut { signedOut = true }
            withAnimation { messages.removeLast(); self.error = error.localizedDescription }
            return false
        }
    }

    func remove(day: Int, place: Int) {
        guard var d = draft, d.days.indices.contains(day), d.days[day].places.indices.contains(place) else { return }
        withAnimation(Theme.spring) { d.days[day].places.remove(at: place); draft = d }
        save()
    }

    func create() async -> Int? {
        guard let d = draft else { return nil }
        creating = true; error = nil
        defer { creating = false }
        do {
            let id = try await service.plannerCreate(draft: d)
            reset()
            return id
        } catch {
            if let e = error as? APIError, e.isSignedOut { signedOut = true }
            withAnimation { self.error = error.localizedDescription }
            return nil
        }
    }

    // MARK: Apple Maps

    static func key(_ p: PlanPlace) -> String { "\(p.name.lowercased())|\(p.area.lowercased())" }

    /// Positions already found stay on places the AI sends again.
    private func fill(_ d: inout PlanDraft) {
        for di in d.days.indices {
            for pi in d.days[di].places.indices where d.days[di].places[pi].lat == nil {
                if let hit = found[Self.key(d.days[di].places[pi])] {
                    d.days[di].places[pi].lat = hit.lat; d.days[di].places[pi].lng = hit.lng
                    if (d.days[di].places[pi].address ?? "").isEmpty { d.days[di].places[pi].address = hit.address }
                }
            }
        }
    }

    /// Look up each place without a position near the destination, one at a time (Apple Maps throttles bursts).
    func locate() async {
        guard let d = draft, !d.destination.isEmpty, !locating else { return }
        let todo = d.days.flatMap(\.places).filter { $0.lat == nil && !tried.contains(Self.key($0)) }
        guard !todo.isEmpty else { return }
        locating = true
        defer { locating = false }
        if regionFor != d.destination {
            regionFor = d.destination
            region = await Self.search(d.destination, near: nil, types: .address)?.region
        }
        for p in todo {
            let k = Self.key(p)
            guard !tried.contains(k) else { continue }
            tried.insert(k)
            let query = [p.name, p.area, d.destination].filter { !$0.isEmpty }.joined(separator: ", ")
            guard let hit = await Self.search(query, near: region, types: [.pointOfInterest, .address]) else { continue }
            if let region, CLLocation(latitude: hit.lat, longitude: hit.lng).distance(from: CLLocation(latitude: region.center.latitude, longitude: region.center.longitude)) > 150_000 { continue }
            var place = p; place.lat = hit.lat; place.lng = hit.lng; place.address = hit.address
            found[k] = place
            guard var now = draft else { return }
            fill(&now)
            withAnimation(.smooth) { draft = now }
        }
        save()
    }

    struct Hit { var lat: Double; var lng: Double; var address: String?; var region: MKCoordinateRegion }

    static func search(_ query: String, near region: MKCoordinateRegion?, types: MKLocalSearch.ResultType) async -> Hit? {
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = query
        r.resultTypes = types
        if let region { r.region = region }
        guard let res = try? await MKLocalSearch(request: r).start(), let item = res.mapItems.first else { return nil }
        let c = item.placemark.coordinate
        return Hit(lat: c.latitude, lng: c.longitude, address: item.placemark.title, region: res.boundingRegion)
    }
}

struct PlannerView: View {
    var service: any TravelService
    var created: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var model: PlannerModel
    @State private var text = ""
    @State private var tab: Tab = .chat
    @State private var manual = false
    @State private var dayFilter: Int?
    @State private var camera: MapCameraPosition = .automatic
    @FocusState private var focused: Bool

    enum Tab: String, CaseIterable { case chat = "Chat", plan = "Plan" }

    init(service: any TravelService, created: @escaping (Int) -> Void) {
        self.service = service; self.created = created
        _model = State(initialValue: PlannerModel(service: service))
    }

    let ideas: [(icon: String, text: String, tint: Color)] = [
        ("building.2.fill", "New York with a toddler", Theme.blue), ("ticket.fill", "Orlando theme parks", Theme.orange),
        ("leaf.fill", "Lisbon in spring", Color(hex: 0xE0457B)), ("fork.knife", "Buenos Aires for food", Theme.green),
    ]

    var body: some View {
        NavigationStack {
            Group {
                if tab == .plan && model.hasDays { planView.transition(.move(edge: .trailing).combined(with: .opacity)) }
                else { chatView.transition(.move(edge: .leading).combined(with: .opacity)) }
            }
            .background {
                ZStack { Theme.paper; if model.messages.isEmpty { sky.transition(.opacity) } }
                    .ignoresSafeArea().animation(Theme.spring, value: model.messages.isEmpty)
            }
            .navigationTitle(model.hasDays ? "" : "New trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("closePlanner")
                }
                if model.hasDays {
                    ToolbarItem(placement: .principal) {
                        Picker("View", selection: $tab.animation(Theme.spring)) {
                            ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented).frame(width: 190)
                        .accessibilityIdentifier("plannerTab")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Add the trip yourself", systemImage: "square.and.pencil") { manual = true }
                        Button("Start over", systemImage: "arrow.counterclockwise", role: .destructive) {
                            withAnimation(Theme.spring) { model.reset(); tab = .chat; dayFilter = nil }
                        }
                        .disabled(model.messages.isEmpty)
                    } label: { Image(systemName: "ellipsis") }
                    .accessibilityIdentifier("plannerMenu")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if tab == .plan && model.hasDays { createBar } else { inputBar }
            }
            .sheet(isPresented: $manual) {
                NewTripView(service: service) { id in dismiss(); created(id) }
                    .presentationDetents([.large])
            }
            .onChange(of: model.hasDays) { _, has in
                if has { withAnimation(Theme.spring) { tab = .plan } }
            }
            .onChange(of: model.signedOut) { _, out in
                if out { dismiss(); Task { await app.signOut() } }
            }
            .task { await model.locate() }
        }
    }

    // MARK: Chat

    var chatView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if model.messages.isEmpty { hero }
                    ForEach(model.messages) { m in bubble(m).id(m.id) }
                    if model.thinking { typing }
                    if let e = model.error {
                        Label(e, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red)
                            .transition(.opacity)
                    }
                    if !model.chips.isEmpty && !model.thinking {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(model.chips, id: \.self) { c in
                                    Button { send(c) } label: {
                                        Text(c).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                                            .padding(.horizontal, 14).padding(.vertical, 9)
                                            .glassEffect(.regular.interactive(), in: .capsule)
                                    }
                                    .buttonStyle(.press)
                                    .accessibilityIdentifier("chip-\(c)")
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .scrollIndicators(.hidden)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                    if model.hasDays && !model.thinking, let d = model.draft {
                        Button { withAnimation(Theme.spring) { tab = .plan } } label: {
                            Label("See the plan · \(d.placeCount) places", systemImage: "map.fill")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("seePlan")
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.messages.count) { withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: model.thinking) { withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            .onAppear { if !model.messages.isEmpty { proxy.scrollTo("end", anchor: .bottom) } }
        }
    }

    var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Where are we\nflying next?")
                .font(.system(size: 34, weight: .semibold)).tracking(-0.6).foregroundStyle(Theme.ink)
                .accessibilityIdentifier("plannerHeading")
                .padding(.horizontal, 4)

            // Bento: the AI does it all on the big tile, two shortcuts beside it.
            HStack(spacing: 10) {
                Button { focused = true } label: {
                    tile(icon: "sparkles", title: "Plan it\nfor me", detail: "Tell me the dream, I do the rest", big: true)
                        .background(LinearGradient(colors: [PlaneMascot.body1, Theme.blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(alignment: .topTrailing) {
                            PlaneMascot(mood: .wave, size: 150).rotationEffect(.degrees(-8)).offset(x: 16, y: 30).allowsHitTesting(false)
                        }
                        .clipShape(.rect(cornerRadius: 28))
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("planForMe")
                VStack(spacing: 10) {
                    shortcut("beach.umbrella.fill", "Weekend getaway", "2–3 days, close by", [Color(hex: 0xFFE58A), PlaneMascot.sun], ask: "A weekend getaway close to home")
                    shortcut("creditcard.fill", "Use my miles", "LATAM · Smiles · Azul", [Color(hex: 0xFFD3DD), Color(hex: 0xFF9FB4)], ask: "Where can we fly with our miles?")
                }
            }
            .frame(height: 300)

            Text("Ideas to start").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                .padding(.top, 6).padding(.horizontal, 4)
            VStack(spacing: 8) {
                ForEach(ideas, id: \.text) { idea in
                    Button { send(idea.text) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: idea.icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(idea.tint)
                                .frame(width: 34, height: 34).background(idea.tint.opacity(0.14), in: .circle)
                            Text(idea.text).font(.system(size: 15)).foregroundStyle(Theme.ink.opacity(0.85))
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted.opacity(0.6))
                        }
                        .padding(.leading, 8).padding(.trailing, 16).frame(height: 50)
                        .background(.white.opacity(0.9), in: .capsule)
                        .shadow(color: Color(hex: 0x14284F).opacity(0.05), radius: 8, y: 2)
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel(idea.text)
                }
            }
            Button("Or add the trip yourself") { manual = true }
                .font(.system(size: 15, weight: .medium))
                .frame(maxWidth: .infinity).padding(.top, 4)
                .accessibilityIdentifier("manualTrip")
        }
        .padding(.top, 8)
    }

    func tile(icon: String, title: String, detail: String, big: Bool = false) -> some View {
        VStack(alignment: .leading) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(big ? .white : Theme.ink)
                .frame(width: 36, height: 36).background(.white.opacity(big ? 0.25 : 0.55), in: .circle)
            Spacer()
            Text(title).font(.system(size: big ? 26 : 17, weight: .semibold)).lineSpacing(-2)
                .foregroundStyle(big ? .white : Theme.ink).multilineTextAlignment(.leading)
            Text(detail).font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(big ? .white.opacity(0.85) : Theme.ink.opacity(0.6)).multilineTextAlignment(.leading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    func shortcut(_ icon: String, _ title: String, _ detail: String, _ colors: [Color], ask: String) -> some View {
        Button { send(ask) } label: {
            tile(icon: icon, title: title, detail: detail)
                .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 28))
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("shortcut-\(title)")
    }

    /// The onboarding's morning sky, kept while the planner is still empty.
    var sky: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(hex: 0xCFE3FF), Color(hex: 0xE6F0FF), Theme.paper], startPoint: .top, endPoint: .center)
            SkyClouds().frame(height: 260).opacity(0.8)
        }
    }

    var typing: some View {
        HStack(spacing: 6) {
            ForEach(0..<3) { i in
                Circle().fill(Theme.muted).frame(width: 7, height: 7)
                    .phaseAnimator([0.3, 1]) { c, p in c.opacity(p) } animation: { _ in .easeInOut(duration: 0.5).delay(Double(i) * 0.15) }
            }
        }
        .padding(14).background(.white, in: .rect(cornerRadius: 18))
        .transition(.scale(scale: 0.8, anchor: .bottomLeading).combined(with: .opacity))
    }

    func bubble(_ m: ChatMessage) -> some View {
        let mine = m.role == "user"
        return Text(LocalizedStringKey(m.content))
            .font(Theme.body)
            .foregroundStyle(mine ? .white : Theme.ink)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(mine ? Theme.blue : .white, in: .rect(cornerRadius: 18))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .padding(mine ? .leading : .trailing, 40)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    var inputBar: some View {
        HStack(spacing: 10) {
            TextField(model.messages.isEmpty ? "New York, Orlando, Lisbon…" : "Reply", text: $text, axis: .vertical)
                .lineLimit(1...4)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit { send(text) }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .accessibilityIdentifier("plannerField")
            Button { send(text) } label: {
                Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 36, height: 36).background(text.isEmpty ? Theme.line : Theme.blue, in: .circle)
            }
            .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || model.thinking)
            .padding(.trailing, 6)
            .accessibilityIdentifier("plannerSend")
        }
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    func send(_ s: String) {
        let q = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !model.thinking else { return }
        text = ""
        Task { if !(await model.send(q)) && text.isEmpty { text = q } }
    }

    // MARK: Plan

    struct Pin: Identifiable { var id: String; var n: Int; var name: String; var kind: ItemKind; var coord: CLLocationCoordinate2D }

    func pins(_ d: PlanDraft) -> [Pin] {
        var out: [Pin] = []
        for (di, day) in d.days.enumerated() where dayFilter == nil || dayFilter == di {
            for (pi, p) in day.places.enumerated() {
                if let lat = p.lat, let lng = p.lng {
                    out.append(Pin(id: "\(di)-\(pi)", n: pi + 1, name: p.name, kind: ItemKind(rawValue: p.kind) ?? .activity, coord: CLLocationCoordinate2D(latitude: lat, longitude: lng)))
                }
            }
        }
        return out
    }

    @ViewBuilder
    var planView: some View {
        if let d = model.draft {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ErrorBanner(message: $model.error).padding(.horizontal, -16)
                    summary(d)
                    map(d)
                    dayChips(d)
                    ForEach(Array(d.days.enumerated()), id: \.offset) { di, day in
                        if dayFilter == nil || dayFilter == di { daySection(di, day) }
                    }
                    Text("Costs are the AI's estimates for activities and food, not prices from the places. Places become ideas on the trip; confirm them later.")
                        .font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
                .padding(16)
            }
        }
    }

    func summary(_ d: PlanDraft) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(d.title.isEmpty ? d.destination : d.title).font(Theme.display(24)).foregroundStyle(Theme.ink)
                .accessibilityIdentifier("planTitle")
            Text([d.destination, d.startDate == nil ? "" : Fmt.range(d.startDate, d.endDate), d.travelers.map { "\($0) travellers" } ?? ""]
                .filter { !$0.isEmpty }.joined(separator: " · "))
                .font(Theme.small).foregroundStyle(Theme.muted)
            let tags = [d.pace?.capitalized, d.kids.isEmpty ? nil : "With \(d.kids)"].compactMap { $0 } + d.interests.prefix(4).map { $0.capitalized }
            if !tags.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) { ForEach(tags, id: \.self) { Badge(text: $0, color: Theme.blue) } }
                }
                .scrollIndicators(.hidden)
            }
            Divider().padding(.vertical, 2)
            let total = d.estimatedTotal
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Estimated").font(Theme.small).foregroundStyle(Theme.muted)
                    Text(Fmt.money(total)).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink).contentTransition(.numericText())
                }
                Spacer()
                if let b = d.budgetBrl, b > 0 {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Budget").font(Theme.small).foregroundStyle(Theme.muted)
                        Text(Fmt.money(b)).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                    }
                }
            }
            if let b = d.budgetBrl, b > 0 {
                let over = total > b
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.line)
                        Capsule().fill(over ? Theme.orange : Theme.green).frame(width: g.size.width * min(1, total / b))
                    }
                }
                .frame(height: 8)
                Text(over ? "About \(Fmt.money(total - b)) over budget. Ask the AI for cheaper picks." : "\(Fmt.money(b - total)) left for everything else.")
                    .font(.system(size: 13)).foregroundStyle(over ? Theme.orange : Theme.muted)
            }
        }
        .card()
    }

    func map(_ d: PlanDraft) -> some View {
        let p = pins(d)
        return Map(position: $camera) {
            ForEach(p) { pin in
                Annotation(pin.name, coordinate: pin.coord, anchor: .bottom) {
                    ZStack {
                        Circle().fill(Theme.color(for: pin.kind)).frame(width: 30, height: 30)
                            .overlay(Circle().stroke(.white, lineWidth: 3))
                            .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                        Text("\(pin.n)").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    }
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .frame(height: 240)
        .clipShape(.rect(cornerRadius: Theme.rLg))
        .overlay {
            if p.isEmpty {
                Label(model.locating ? "Finding the places on the map…" : "No map positions yet", systemImage: model.locating ? "location.magnifyingglass" : "mappin.slash")
                    .font(.system(size: 14, weight: .medium))
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .glassEffect(.regular, in: .capsule)
            }
        }
        .onChange(of: p.map(\.id).joined(separator: ",")) { withAnimation(.smooth(duration: 0.8)) { camera = .automatic } }
        .accessibilityIdentifier("planMap")
    }

    func dayChips(_ d: PlanDraft) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip("All days", on: dayFilter == nil) { dayFilter = nil }
                ForEach(d.days.indices, id: \.self) { i in chip("Day \(i + 1)", on: dayFilter == i) { dayFilter = i } }
            }
        }
        .scrollIndicators(.hidden)
    }

    func chip(_ t: String, on: Bool, tap: @escaping () -> Void) -> some View {
        Button { withAnimation(Theme.spring) { tap() } } label: {
            Text(t).font(.system(size: 14, weight: .semibold)).foregroundStyle(on ? .white : Theme.ink)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(on ? Theme.blue : .clear, in: .capsule)
                .glassEffect(on ? .identity : .regular.interactive(), in: .capsule)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("dayChip-\(t)")
    }

    func daySection(_ di: Int, _ day: PlanDay) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("DAY \(di + 1)").font(Theme.badge).kerning(0.4).foregroundStyle(Theme.blue)
                if day.date != nil { Text(Fmt.weekdayDate(day.date)).font(Theme.small).foregroundStyle(Theme.muted) }
            }
            if !day.title.isEmpty { Text(day.title).font(Theme.title).foregroundStyle(Theme.ink) }
            if day.places.isEmpty { Text("Nothing planned. Ask the AI to add something.").font(Theme.small).foregroundStyle(Theme.muted) }
            ForEach(Array(day.places.enumerated()), id: \.offset) { pi, p in placeRow(di, pi, p) }
        }
        .card()
        .accessibilityIdentifier("planDay-\(di + 1)")
    }

    func placeRow(_ di: Int, _ pi: Int, _ p: PlanPlace) -> some View {
        HStack(alignment: .top, spacing: 12) {
            KindIcon(kind: ItemKind(rawValue: p.kind) ?? .activity, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(p.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                let meta = [p.time.map { Fmt.time($0) }, p.area.isEmpty ? nil : p.area, p.durationMin.map(duration)].compactMap { $0 }
                if !meta.isEmpty { Text(meta.joined(separator: " · ")).font(Theme.small).foregroundStyle(Theme.muted) }
                if !p.why.isEmpty { Text(p.why).font(.system(size: 14)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 8) {
                if let c = p.estCostBrl { Text(c == 0 ? "Free" : Fmt.money(c)).font(.system(size: 14, weight: .semibold)).foregroundStyle(c == 0 ? Theme.green : Theme.ink) }
                Menu { placeActions(di, pi, p) } label: {
                    Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.muted)
                        .frame(width: 32, height: 28).contentShape(.rect)
                        .accessibilityLabel("More for \(p.name)")
                        .accessibilityIdentifier("placeMenu-\(di + 1)-\(pi + 1)")
                }
                .accessibilityIdentifier("placeMenu-\(di + 1)-\(pi + 1)")
            }
        }
        .contentShape(.rect)
        .contextMenu { placeActions(di, pi, p) }
    }

    @ViewBuilder
    func placeActions(_ di: Int, _ pi: Int, _ p: PlanPlace) -> some View {
        Button("Swap for something else", systemImage: "arrow.triangle.2.circlepath") {
            withAnimation(Theme.spring) { tab = .chat }
            send("Swap \(p.name) on day \(di + 1) for something else.")
        }
        Button("Remove", systemImage: "trash", role: .destructive) { model.remove(day: di, place: pi) }
    }

    func duration(_ m: Int) -> String { m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)" }

    var createBar: some View {
        let n = model.draft?.placeCount ?? 0
        return Button {
            Task {
                if let id = await model.create() { dismiss(); created(id) }
            }
        } label: {
            HStack(spacing: 8) {
                if model.creating { ProgressView().tint(.white) } else { Image(systemName: "checkmark.circle.fill") }
                Text(model.creating ? "Creating the trip…" : "Create trip with \(n) places").font(.system(size: 17, weight: .semibold))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .disabled(model.creating || n == 0)
        .padding(.horizontal, 16).padding(.bottom, 8)
        .accessibilityIdentifier("createPlannedTrip")
    }
}
