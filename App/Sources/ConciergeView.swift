import SwiftUI
import MapKit
import TravelKit

// MARK: - Kinds

extension GoalKind {
    var label: String {
        switch self {
        case .shopping: String(localized: "Shopping")
        case .food: String(localized: "Food")
        case .kids: String(localized: "With the kids")
        case .sights: String(localized: "Sightseeing")
        case .outdoors: String(localized: "Outdoors")
        case .custom: String(localized: "Something else")
        }
    }
    var symbol: String {
        switch self {
        case .shopping: "bag.fill"
        case .food: "fork.knife"
        case .kids: "figure.and.child.holdinghands"
        case .sights: "building.columns.fill"
        case .outdoors: "leaf.fill"
        case .custom: "sparkles"
        }
    }
    var color: Color {
        switch self {
        case .shopping: Theme.green
        case .food: Theme.orange
        case .kids: Color(hex: 0xE0457B)
        case .sights: Color(hex: 0x7A5AF8)
        case .outdoors: Color(hex: 0x14A38B)
        case .custom: Theme.blue
        }
    }
    var example: String {
        switch self {
        case .shopping: String(localized: "Baby clothes, sneakers and electronics at the outlets, at good prices")
        case .food: String(localized: "Good restaurants near where you're staying, within your budget")
        case .kids: String(localized: "Playgrounds and indoor fun for a 2-year-old")
        case .sights: String(localized: "The must-sees, without long queues")
        case .outdoors: String(localized: "Beaches and parks with shade")
        case .custom: String(localized: "What would you like from this trip?")
        }
    }
}

struct GoalIcon: View {
    var kind: GoalKind
    var size: CGFloat = 44
    var body: some View {
        Image(systemName: kind.symbol)
            .font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [kind.color.opacity(0.75), kind.color], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: size * 0.3))
    }
}

/// "✦ Shopping": which goal a row came from.
struct GoalTag: View {
    var title: String
    var body: some View {
        Label(title, systemImage: "sparkles")
            .labelStyle(.titleAndIcon)
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.blue)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Theme.soft, in: .capsule)
            .lineLimit(1)
    }
}

// MARK: - Goals

/// The AI Concierge: one goal per thing the family wants from the trip. Each finds real places near the hotel,
/// ranked by fit, and suggests things to buy and do that wait in Shopping and Checklist for a yes or no.
struct ConciergeView: View {
    @Environment(TripModel.self) private var model
    @State private var creating = false
    @State private var opened: Int?
    @State private var made: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                hero
                if model.goals.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Try one").font(Theme.title).foregroundStyle(Theme.ink)
                        ForEach([GoalKind.shopping, .food, .kids], id: \.self) { k in
                            Button { creating = true } label: {
                                HStack(spacing: 12) {
                                    GoalIcon(kind: k, size: 34)
                                    Text(verbatim: "“\(k.example)”").font(Theme.small).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }
                                .card(radius: 18, padding: 12)
                            }
                            .buttonStyle(.press)
                        }
                    }
                } else {
                    ForEach(model.goals) { g in
                        Button { opened = g.id } label: { GoalCard(goal: g) }
                            .buttonStyle(.press)
                            .accessibilityIdentifier("goal-\(g.id)")
                    }
                }
                if model.canEdit {
                    Button { creating = true } label: {
                        Label("New goal", systemImage: "plus").font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .foregroundStyle(.white).background(Theme.blue, in: .capsule)
                    }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("newGoal")
                }
                Text("Places come from OpenStreetMap (© OpenStreetMap contributors). The AI ranks them; check opening hours and prices before you go.")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            .padding(16)
        }
        .screenBackground()
        .navigationTitle("AI Concierge")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $opened) { id in GoalView(id: id) }
        // Open the new goal once the form has gone, not while it is still closing.
        .sheet(isPresented: $creating, onDismiss: {
            if let id = made { made = nil; opened = id }
        }) {
            GoalForm(goal: nil) { id in made = id }.environment(model)
        }
        .overlay(alignment: .bottom) { UndoToast() }
        .task { await model.load() }
    }

    var hero: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "sparkles").font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(LinearGradient(colors: [Color(hex: 0x5AC8FA), Theme.blue, Color(hex: 0x7A5AF8)], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 15))
                .symbolEffect(.pulse, options: .repeating.speed(0.4))
            VStack(alignment: .leading, spacing: 4) {
                Text("Your trip concierge").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
                Text("Say what you want from \(model.trip?.destinations ?? String(localized: "the trip")). It ranks real places near your hotel and suggests what to buy and do.")
                    .font(Theme.small).foregroundStyle(Theme.muted)
            }
        }
        .card(radius: 22)
        .accessibilityIdentifier("conciergeHero")
    }
}

struct GoalCard: View {
    var goal: Goal
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                GoalIcon(kind: goal.kind)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(goal.title).font(Theme.title).foregroundStyle(Theme.ink)
                        GoalStatusBadge(goal: goal)
                    }
                    Text(summary).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            }
            if !goal.prompt.isEmpty {
                Text(verbatim: "“\(goal.prompt)”").font(Theme.small).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
            }
            if !goal.livePlaces.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(goal.livePlaces.prefix(3).enumerated()), id: \.element.id) { i, p in
                        HStack(spacing: 4) {
                            Text(verbatim: "\(i + 1)").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 16, height: 16).background(goal.kind.color, in: .circle)
                            Text(p.name).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                        }
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(Theme.paper, in: .capsule)
                    }
                }
            }
        }
        .card(radius: 22)
    }

    var summary: String {
        let waiting = goal.totals.pendingItems + goal.totals.pendingTasks
        return [goal.isWorking ? String(localized: "Searching…") : String(localized: "\(goal.livePlaces.count) places"),
                waiting > 0 ? String(localized: "\(waiting) suggestions to review") : nil,
                goal.prefs.budgetBrl.map { Fmt.money($0) }].compactMap { $0 }.joined(separator: " · ")
    }
}

struct GoalStatusBadge: View {
    var goal: Goal
    var body: some View {
        switch goal.status {
        case .ready: Badge(text: "Ready", color: Theme.green)
        case .working, .new: Badge(text: "Searching", color: Theme.blue)
        case .empty: Badge(text: "Nothing found", color: Theme.orange)
        case .error: Badge(text: "Needs a retry", color: Theme.red)
        }
    }
}

// MARK: - One goal

struct GoalView: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var id: Int
    @State private var editing = false
    @State private var scheduling: GoalPlace?
    @State private var selected: Int?
    @State private var confirmDelete = false

    var body: some View {
        Group {
            if let g = model.goal(id) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            header(g)
                            if g.isWorking {
                                WorkingCard(goal: g)
                            } else if g.status == .error || g.status == .empty {
                                retry(g)
                            }
                            if !g.livePlaces.isEmpty {
                                GoalMap(goal: g, selected: $selected)
                                    .onChange(of: selected) { _, new in
                                        if let new { withAnimation(Theme.spring) { proxy.scrollTo("place-\(new)", anchor: .top) } }
                                    }
                            }
                            if g.kind == .shopping, !g.isWorking { GoalMeters(goal: g) }
                            suggestions(g)
                            if !g.livePlaces.isEmpty {
                                SectionTitle(title: "Best places")
                                ForEach(Array(g.livePlaces.enumerated()), id: \.element.id) { i, p in
                                    PlaceCard(goal: g, place: p, rank: i + 1, selected: selected == p.id) { scheduling = p }
                                        .id("place-\(p.id)")
                                }
                            }
                            if let note = g.note, !g.isWorking {
                                VStack(alignment: .leading, spacing: 6) {
                                    Label(g.byAI ? "How the AI ranked them" : "How they're ranked", systemImage: "sparkles")
                                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.blue)
                                    Text(note).font(Theme.small).foregroundStyle(Theme.ink)
                                    Text("Fit mixes your preferences, the price level, the distance and the opening hours from OpenStreetMap. There are no public star ratings here.")
                                        .font(.system(size: 12)).foregroundStyle(Theme.muted)
                                }
                                .card(radius: 20)
                            }
                            if let guide = g.guidance { GuidanceCard(guidance: guide) }
                            Text(g.attribution ?? String(localized: "© OpenStreetMap contributors")).font(.system(size: 11)).foregroundStyle(Theme.muted)
                        }
                        .padding(16)
                        .padding(.bottom, 40)
                    }
                }
                .toolbar {
                    if model.canEdit {
                        Menu {
                            Button { editing = true } label: { Label("Edit preferences", systemImage: "slider.horizontal.3") }
                            Button { Task { await model.searchGoal(id) } } label: { Label("Search again", systemImage: "arrow.clockwise") }
                            Button { Task { await model.searchGoal(id, widen: true) } } label: { Label("Look further away", systemImage: "arrow.up.left.and.arrow.down.right") }
                            Button(role: .destructive) { confirmDelete = true } label: { Label("Delete goal", systemImage: "trash") }
                        } label: { Image(systemName: "ellipsis") }
                        .accessibilityIdentifier("goalMenu")
                    }
                }
                .sheet(isPresented: $editing) { GoalForm(goal: g) { _ in }.environment(model) }
                .sheet(item: $scheduling) { p in ScheduleSheet(goal: g, place: p).environment(model) }
                .confirmationDialog("Delete \(g.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete goal", role: .destructive) { Task { await model.deleteGoal(id); dismiss() } }
                } message: { Text("Its places go. Suggestions nobody accepted go too; what you accepted stays on your lists.") }
                .task(id: g.isWorking) {
                    // Check on the search until it's done.
                    while !Task.isCancelled, model.goal(id)?.isWorking == true {
                        try? await Task.sleep(for: .seconds(1.2))
                        await model.refreshGoal(id)
                    }
                }
            } else {
                EmptyState(symbol: "sparkles", title: "Goal not found", text: "It may have been deleted.")
            }
        }
        .screenBackground()
        .navigationTitle(model.goal(id)?.title ?? String(localized: "Goal"))
        .navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .bottom) { UndoToast() }
    }

    func header(_ g: Goal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                GoalIcon(kind: g.kind, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(g.title).font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)
                        GoalStatusBadge(goal: g)
                    }
                    Text(subtitle(g)).font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
            }
            if !g.prompt.isEmpty {
                Text(verbatim: "“\(g.prompt)”").font(Theme.body).foregroundStyle(Theme.ink)
            }
            HStack(spacing: 6) {
                if g.byAI && !g.isWorking { chip(String(localized: "Ranked by AI"), "sparkles", Theme.blue) }
                if let o = g.origin { chip(o.from == "hotel" ? String(localized: "From \(o.label)") : String(localized: "From \(o.label) (centre)"), "mappin.and.ellipse", Theme.muted) }
            }
        }
        .card(radius: 22)
        .accessibilityIdentifier("goalHeader")
    }

    func subtitle(_ g: Goal) -> String {
        var bits = [String(localized: "up to \(Fmt.km(g.prefs.radiusKm)) away")]
        if let b = g.prefs.budgetBrl { bits.append(Fmt.money(b)) }
        if g.prefs.kidFriendly { bits.append(String(localized: "kid-friendly")) }
        if g.prefs.bags > 0 { bits.append(String(localized: "+\(g.prefs.bags) bags")) }
        return bits.joined(separator: " · ")
    }

    func chip(_ text: String, _ symbol: String, _ color: Color) -> some View {
        Label(text, systemImage: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
            .padding(.horizontal, 9).padding(.vertical, 5).background(color.opacity(0.1), in: .capsule).lineLimit(1)
    }

    func retry(_ g: Goal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(g.status == .empty ? "Nothing found nearby" : "The search stopped", systemImage: g.status == .empty ? "mappin.slash" : "exclamationmark.triangle.fill")
                .font(Theme.title).foregroundStyle(g.status == .empty ? Theme.orange : Theme.red)
            Text(g.error ?? g.note ?? String(localized: "Try looking further away or with fewer preferences.")).font(Theme.small).foregroundStyle(Theme.ink)
            if model.canEdit {
                HStack {
                    Button("Search again") { Task { await model.searchGoal(id) } }.buttonStyle(.bordered)
                    Button("Look further away") { Task { await model.searchGoal(id, widen: true) } }.buttonStyle(.borderedProminent)
                }
            }
        }
        .card(radius: 20)
    }

    @ViewBuilder
    func suggestions(_ g: Goal) -> some View {
        let items = (model.full?.shopping ?? []).filter { $0.goalId == g.id && $0.isSuggestion }
        let tasks = (model.full?.tasks ?? []).filter { $0.goalId == g.id && $0.isSuggestion }
        if !items.isEmpty || !tasks.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Suggested for this goal", systemImage: "sparkles").font(Theme.title).foregroundStyle(Theme.ink)
                    Spacer()
                    Text(verbatim: "\(items.count + tasks.count)").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                        .frame(minWidth: 24, minHeight: 24).background(Theme.blue, in: .capsule)
                }
                Text("Nothing is added until you say yes. Items go to Shopping, to-dos to the Checklist.")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                ForEach(items) { SuggestionRow(shop: $0) }
                ForEach(tasks) { SuggestionRow(task: $0) }
            }
            .card(radius: 22)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("goalSuggestions")
        }
    }
}

/// While the map search and the AI ranking run: the plane flies, the step changes, place cards shimmer.
struct WorkingCard: View {
    var goal: Goal
    @State private var phase = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                PlaneMascot(mood: .fly, size: 54)
                VStack(alignment: .leading, spacing: 3) {
                    Text(goal.step ?? String(localized: "Starting the search…")).font(Theme.title).foregroundStyle(Theme.ink)
                        .contentTransition(.opacity)
                        .animation(.easeInOut, value: goal.step)
                    Text("Real places from OpenStreetMap, ranked by the AI for “\(goal.title)”. This takes a few seconds.")
                        .font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
            }
            ForEach(0..<3, id: \.self) { i in
                HStack(spacing: 12) {
                    Circle().fill(Theme.line).frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 6) {
                        Capsule().fill(Theme.line).frame(width: [180, 140, 200][i], height: 12)
                        Capsule().fill(Theme.line.opacity(0.7)).frame(width: [120, 160, 90][i], height: 9)
                    }
                    Spacer()
                    Capsule().fill(Theme.soft).frame(width: 46, height: 22)
                }
                .opacity(phase ? 0.45 : 1)
            }
        }
        .card(radius: 22)
        .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { phase = true } }
        .accessibilityIdentifier("goalWorking")
    }
}

/// The ranked places on a map: numbered pins, the hotel (or the city centre) as home.
struct GoalMap: View {
    var goal: Goal
    @Binding var selected: Int?
    var body: some View {
        let places = Array(goal.livePlaces.prefix(15))
        Map(initialPosition: .automatic) {
            if let o = goal.origin {
                Annotation(o.label, coordinate: CLLocationCoordinate2D(latitude: o.lat, longitude: o.lng)) {
                    Image(systemName: o.from == "hotel" ? "bed.double.fill" : "mappin")
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 28, height: 28).background(Theme.ink, in: .circle)
                        .overlay(Circle().stroke(.white, lineWidth: 2.5))
                }
            }
            ForEach(Array(places.enumerated()), id: \.element.id) { i, p in
                Annotation("", coordinate: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lng)) {
                    Button { withAnimation(Theme.spring) { selected = p.id } } label: {
                        Text(verbatim: "\(i + 1)").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                            .frame(width: selected == p.id ? 32 : 26, height: selected == p.id ? 32 : 26)
                            .background(selected == p.id ? Theme.blue : (i < 3 ? goal.kind.color : Theme.muted), in: .circle)
                            .overlay(Circle().stroke(.white, lineWidth: 2.5))
                            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .frame(height: 260)
        .clipShape(.rect(cornerRadius: 22))
        .overlay(alignment: .bottomTrailing) {
            Text("© OpenStreetMap contributors · Apple Maps").font(.system(size: 9)).foregroundStyle(Theme.muted)
                .padding(.horizontal, 6).padding(.vertical, 2).background(.white.opacity(0.8), in: .capsule).padding(8)
        }
        .accessibilityIdentifier("goalMap")
    }
}

struct PlaceCard: View {
    @Environment(TripModel.self) private var model
    var goal: Goal
    var place: GoalPlace
    var rank: Int
    var selected: Bool
    var onSchedule: () -> Void
    @State private var choosingMaps = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Text(verbatim: "\(rank)").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 30, height: 30).background(rank <= 3 ? goal.kind.color : Theme.muted, in: .circle)
                VStack(alignment: .leading, spacing: 3) {
                    Text(place.name).font(Theme.title).foregroundStyle(Theme.ink)
                    Text(facts).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(2)
                }
                Spacer(minLength: 4)
                FitBadge(fit: place.fit)
            }
            VStack(alignment: .leading, spacing: 5) {
                ForEach(place.reasons, id: \.self) { r in
                    Label { Text(r).font(Theme.small).foregroundStyle(Theme.ink) } icon: {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.blue)
                    }
                }
            }
            .padding(.leading, 42)
            if let a = place.address, !a.isEmpty {
                Text(a).font(.system(size: 12)).foregroundStyle(Theme.muted).padding(.leading, 42)
            }
            HStack(spacing: 12) {
                Button { choosingMaps = true } label: { Label("Map", systemImage: "map") }
                    .accessibilityIdentifier("map-\(place.id)")
                    .mapsChooser(place.name, isPresented: $choosingMaps) {
                        MapsOpener.place(MapStop(name: place.name, lat: place.lat, lng: place.lng, address: place.address), in: $0)
                    }
                if let w = place.website, let url = URL(string: w), !w.isEmpty { Link(destination: url) { Label("Website", systemImage: "safari") } }
                Spacer()
                if model.canEdit {
                    if place.itemId == nil {
                        Button { Task { await model.dismissPlace(goal: goal.id, place: place.id) } } label: { Image(systemName: "xmark") }
                            .foregroundStyle(Theme.muted)
                            .accessibilityLabel("Hide this place")
                            .accessibilityIdentifier("hidePlace-\(place.id)")
                    }
                    if let day = scheduledDay {
                        Label(day, systemImage: "checkmark.circle.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.green)
                            .accessibilityIdentifier("scheduled-\(place.id)")
                    } else {
                        Button(action: onSchedule) {
                            Label("Add to day", systemImage: "calendar.badge.plus").font(.system(size: 14, weight: .semibold))
                                .lineLimit(1).fixedSize()
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .foregroundStyle(rank == 1 ? .white : Theme.blue)
                                .background(rank == 1 ? Theme.blue : Theme.soft, in: .capsule)
                        }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("addToDay-\(place.id)")
                    }
                }
            }
            .font(.system(size: 14, weight: .medium))
            .padding(.leading, 42)
        }
        .card(radius: 20)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(selected ? Theme.blue : .clear, lineWidth: 2))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("place-\(place.id)")
    }

    var facts: String {
        [place.category.map { $0.replacingOccurrences(of: "_", with: " ").capitalized },
         place.priceLevel.map { String(repeating: "$", count: $0) },
         place.distanceKm.map { Fmt.km($0) },
         place.hours.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Hours to confirm")].compactMap { $0 }.joined(separator: " · ")
    }


    var scheduledDay: String? {
        guard let id = place.itemId else { return nil }
        guard let item = model.full?.items.first(where: { $0.id == id }) else { return String(localized: "Added") }
        return item.startDate.map { String(localized: "On \(Fmt.weekdayDate($0))") } ?? String(localized: "Added as an idea")
    }
}

struct FitBadge: View {
    var fit: Int
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: "\(fit)").font(.system(size: 17, weight: .bold))
            Text(verbatim: "/100").font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(fit >= 80 ? Theme.blue : fit >= 60 ? Theme.ink : Theme.muted)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(fit >= 80 ? Theme.soft : Theme.paper, in: .rect(cornerRadius: 10))
        .accessibilityLabel("Fit \(fit) of 100")
    }
}

// MARK: - Suggestions

/// A suggested item or to-do with ✓ and ✕.
struct SuggestionRow: View {
    @Environment(TripModel.self) private var model
    var shop: ShopItem?
    var task: TripTask?
    init(shop: ShopItem) { self.shop = shop }
    init(task: TripTask) { self.task = task }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: shop != nil ? "bag" : "checklist").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.blue)
                .frame(width: 30, height: 30).background(Theme.soft, in: .circle)
            VStack(alignment: .leading, spacing: 3) {
                Text(shop?.title ?? task?.title ?? "").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                if let line { Text(line).font(.system(size: 12)).foregroundStyle(Theme.muted) }
                if let kind = task?.packCategory { PackTag(kind: kind) }
                if let why = shop?.aiWhy ?? task?.aiWhy, !why.isEmpty {
                    Text(why).font(.system(size: 12)).foregroundStyle(Theme.ink.opacity(0.8)).italic()
                        .accessibilityIdentifier("suggestionWhy-\(rowId)")
                }
            }
            Spacer(minLength: 4)
            if model.canEdit {
                Button { Task { if let shop { await model.decide(shop, .dismissed) } else if let task { await model.decide(task, .dismissed) } } } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.muted)
                        .frame(width: 34, height: 34).background(Theme.paper, in: .circle)
                }
                .buttonStyle(.press)
                .accessibilityLabel("Dismiss")
                .accessibilityIdentifier("dismissSuggestion-\(rowId)")
                Button { Task { if let shop { await model.decide(shop, .accepted) } else if let task { await model.decide(task, .accepted) } } } label: {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 34, height: 34).background(Theme.blue, in: .circle)
                }
                .buttonStyle(.press)
                .sensoryFeedback(.success, trigger: shop?.ai ?? task?.ai)
                .accessibilityLabel("Accept")
                .accessibilityIdentifier("acceptSuggestion-\(rowId)")
            }
        }
        .padding(10)
        .background(Theme.paper.opacity(0.6), in: .rect(cornerRadius: 16))
    }

    var rowId: Int { shop?.id ?? task?.id ?? 0 }

    var line: String? {
        if let s = shop {
            let price = s.price.map { (s.qty ?? 1) > 1 ? "\(s.qty!) × \(Fmt.money($0, s.currency))" : Fmt.money($0, s.currency) }
            let kg = s.weightKg.map { "\(Fmt.kg($0 * Double(s.qty ?? 1)))" }
            let bits = [s.store, price, kg].compactMap { $0 }.filter { !$0.isEmpty }
            return bits.isEmpty ? nil : bits.joined(separator: " · ")
        }
        return nil
    }
}

/// Budget and luggage for a shopping goal: what's accepted so far against the goal's budget (in the trip's currency) and the extra bags.
struct GoalMeters: View {
    @Environment(TripModel.self) private var model
    var goal: Goal
    var compact = false

    var body: some View {
        // Converted as in Money, so the same things cost the same in both.
        let cost = model.full?.cost(goal: goal.id) ?? .init(), spent = cost.amount
        VStack(spacing: 10) {
            if let budget = goal.prefs.budgetBrl, budget > 0 {
                meter(String(localized: "Budget"), "wallet.bifold", Fmt.money(spent), String(localized: "of \(Fmt.money(budget))"), spent / budget, Theme.blue,
                      spent > budget ? String(localized: "\(Fmt.money(spent - budget)) over") : String(localized: "\(Fmt.percent(spent / budget)) · \(Fmt.money(budget - spent)) left"))
                    .accessibilityIdentifier("budgetMeter")
                NotCounted(sums: cost.unconverted)
            }
            if goal.totals.bagKg > 0 {
                let kg = goal.totals.weightKg
                meter(String(localized: "Luggage"), "suitcase.rolling", Fmt.kg(kg), String(localized: "of \(Fmt.kg(goal.totals.bagKg))"), kg / goal.totals.bagKg, Color(hex: 0xB45309),
                      kg > goal.totals.bagKg ? String(localized: "Over by \(Fmt.kg(kg - goal.totals.bagKg)): add a bag") : String(localized: "+\(goal.prefs.bags) extra bags of 23 kg"))
                    .accessibilityIdentifier("luggageMeter")
            }
        }
    }

    func meter(_ title: String, _ symbol: String, _ value: String, _ of: String, _ share: Double, _ tint: Color, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(.system(size: compact ? 20 : 24, weight: .bold)).foregroundStyle(Theme.ink).contentTransition(.numericText())
                Text(of).font(.system(size: 13)).foregroundStyle(Theme.muted)
            }
            GeometryReader { geo in
                Capsule().fill(Theme.line.opacity(0.7))
                    .overlay(alignment: .leading) {
                        Capsule().fill(share > 1 ? Theme.red : tint).frame(width: max(6, geo.size.width * min(1, share)))
                    }
            }
            .frame(height: 8)
            Text(caption).font(.system(size: 12)).foregroundStyle(share > 1 ? Theme.red : Theme.muted)
        }
        .animation(Theme.spring, value: share)
        .card(radius: 20, padding: 14)
    }
}

struct GuidanceCard: View {
    var guidance: GoalGuidance
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(guidance.title, systemImage: "building.columns").font(Theme.title).foregroundStyle(Theme.ink)
            ForEach(guidance.links, id: \.url) { l in
                if let url = URL(string: l.url) {
                    Link(destination: url) {
                        HStack {
                            Text(l.label).font(Theme.small)
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold))
                        }
                    }
                }
            }
            Text(guidance.disclaimer).font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
        .card(radius: 20)
        .accessibilityIdentifier("guidance")
    }
}

/// "Added to Shopping: … · Undo", for a few seconds after each decision.
struct UndoToast: View {
    @Environment(TripModel.self) private var model
    var body: some View {
        if let n = model.undo {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green)
                Text(n.text).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(2)
                Spacer(minLength: 4)
                Button("Undo") {
                    let revert = n.revert
                    withAnimation(Theme.spring) { model.undo = nil }
                    Task { await revert() }
                }
                .font(.system(size: 15, weight: .semibold))
                .accessibilityIdentifier("undo")
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, 16).padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: n.id) {
                try? await Task.sleep(for: .seconds(7))
                if model.undo?.id == n.id { withAnimation(Theme.spring) { model.undo = nil } }
            }
        }
    }
}

// MARK: - New goal and preferences

struct GoalForm: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var goal: Goal?
    var made: (Int) -> Void
    @State private var kind: GoalKind = .shopping
    @State private var prompt = ""
    @State private var budget = ""
    @State private var radius: Double = 25
    @State private var kidFriendly = true
    @State private var stores = ""
    @State private var mustHaves = ""
    @State private var bags = 1
    @State private var saving = false
    @FocusState private var promptFocused: Bool
    private var badBudget: Bool { !budget.trimmingCharacters(in: .whitespaces).isEmpty && (Amount.parse(budget) ?? 0) <= 0 }

    var body: some View {
        NavigationStack {
            Form {
                if goal == nil {
                    Section("What's it about?") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                            ForEach(GoalKind.allCases, id: \.self) { k in
                                Button { withAnimation(Theme.spring) { pick(k) } } label: {
                                    VStack(spacing: 6) {
                                        Image(systemName: k.symbol).font(.system(size: 18, weight: .semibold))
                                        Text(k.label).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                    }
                                    .frame(maxWidth: .infinity).frame(height: 64)
                                    .foregroundStyle(kind == k ? .white : k.color)
                                    .background(kind == k ? k.color : k.color.opacity(0.1), in: .rect(cornerRadius: 14))
                                }
                                .buttonStyle(.press)
                                .accessibilityIdentifier("goalKind-\(k.rawValue)")
                                .accessibilityAddTraits(kind == k ? .isSelected : [])
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                }
                Section {
                    TextField(kind.example, text: $prompt, axis: .vertical)
                        .lineLimit(2...5)
                        .focused($promptFocused)
                        .accessibilityIdentifier("goalPrompt")
                } header: { Text("In your words (optional)") } footer: { Text("Any language. Leave it empty to see the best places for this goal.") }
                Section("Preferences") {
                    HStack {
                        Text("Budget")
                        Spacer()
                        Text(verbatim: Fmt.currencySymbol(Fmt.currency)).foregroundStyle(Theme.muted)
                        TextField("No limit", text: $budget).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 110)
                            .accessibilityIdentifier("goalBudget")
                    }
                    if badBudget { Text("Enter an amount like 1850.50 or 1,850.50.").font(.footnote).foregroundStyle(Theme.red).accessibilityIdentifier("goalBudgetInvalid") }
                    VStack(alignment: .leading) {
                        HStack { Text("How far"); Spacer(); Text("up to \(Fmt.km(radius))").foregroundStyle(Theme.muted) }
                        Slider(value: $radius, in: 1...80, step: 1).accessibilityIdentifier("goalRadius")
                    }
                    Toggle("Kid-friendly", isOn: $kidFriendly)
                    if kind == .shopping {
                        TextField("Stores you like (Nike, Carter's…)", text: $stores)
                        Stepper("Extra bags of 23 kg: \(bags)", value: $bags, in: 0...6).accessibilityIdentifier("goalBags")
                    }
                    TextField("Must-haves", text: $mustHaves, axis: .vertical).lineLimit(1...3)
                }
            }
            .navigationTitle(goal == nil ? "New goal" : "Edit preferences")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(goal == nil ? "Find places" : "Save and search") { save() }
                        .fontWeight(.semibold)
                        .disabled(saving || badBudget)
                        .accessibilityIdentifier("saveGoal")
                }
            }
            .onAppear(perform: fill)
        }
        .presentationDetents([.large])
    }

    func pick(_ k: GoalKind) {
        kind = k
        radius = k == .shopping ? 25 : 5
    }

    func fill() {
        guard let g = goal else { return }
        kind = g.kind; prompt = g.prompt; budget = Amount.input(g.prefs.budgetBrl.flatMap { $0 > 0 ? $0 : nil })
        radius = g.prefs.radiusKm; kidFriendly = g.prefs.kidFriendly; stores = g.prefs.stores.joined(separator: ", ")
        mustHaves = g.prefs.mustHaves; bags = g.prefs.bags
    }

    func save() {
        saving = true
        let budgetBrl = Amount.parse(budget).map { JSON.number($0) } ?? .null
        let prefs: JSON = .object(["budget_brl": budgetBrl, "radius_km": .number(radius), "kid_friendly": .bool(kidFriendly),
                           "stores": .string(stores), "must_haves": .string(mustHaves), "bags": .number(Double(kind == .shopping ? bags : 0))])
        Task {
            if let g = goal {
                if await model.editGoal(g.id, ["prompt": .string(prompt), "prefs": prefs]) { dismiss() }
            } else if let id = await model.addGoal(["kind": .string(kind.rawValue), "prompt": .string(prompt), "prefs": prefs]) {
                dismiss()
                made(id)
            }
            saving = false
        }
    }
}

/// Add to day: pick one of the trip's days (or keep it as an idea) and, if you like, a time.
struct ScheduleSheet: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var goal: Goal
    var place: GoalPlace
    @State private var day: String?
    @State private var withTime = false
    /// Set by the person; until then the time offered follows the day.
    @State private var picked: Date?

    /// Lunch is offered at lunchtime: the meal in the goal's words, then for a restaurant a meal the day still has free.
    private var offered: Date {
        let named = MealTime.of(goal.title) ?? MealTime.of(goal.prompt)
        let at = goal.kind == .food ? MealTime.offered(named: named, day: (model.full?.items ?? []).filter { day != nil && $0.startDate == day }) : named ?? (hour: 10, minute: 0)
        return Calendar.current.date(bySettingHour: at.hour, minute: at.minute, second: 0, of: Date()) ?? Date()
    }
    private var time: Date { picked ?? offered }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        FitBadge(fit: place.fit)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name).font(Theme.title)
                            if let a = place.address { Text(a).font(.system(size: 12)).foregroundStyle(Theme.muted) }
                        }
                    }
                }
                Section("Which day?") {
                    ForEach(Array((model.full?.days ?? []).enumerated()), id: \.element) { i, d in
                        Button { day = d } label: {
                            HStack {
                                Text("Day \(i + 1)").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                                Text(Fmt.weekdayDate(d)).foregroundStyle(Theme.muted)
                                Spacer()
                                Text("\(model.full?.items.filter { $0.startDate == d }.count ?? 0) plans").font(.system(size: 12)).foregroundStyle(Theme.muted)
                                if day == d { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.blue) }
                            }
                        }
                        .accessibilityIdentifier("scheduleDay-\(i + 1)")
                    }
                    Button { day = nil } label: {
                        HStack { Text("No day yet, keep it as an idea").foregroundStyle(Theme.ink); Spacer(); if day == nil { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.blue) } }
                    }
                }
                Section {
                    Toggle("At a set time", isOn: $withTime)
                    if withTime { DatePicker("Time", selection: Binding(get: { time }, set: { picked = $0 }), displayedComponents: .hourAndMinute) }
                }
            }
            .navigationTitle("Add to day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let hm = DateFormatter(); hm.dateFormat = "HH:mm"
                        Task {
                            if await model.schedule(goal: goal.id, place: place.id, date: day, time: withTime ? hm.string(from: time) : nil) { dismiss() }
                        }
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("confirmSchedule")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

extension Fmt {
    static func km(_ v: Double) -> String { v < 10 ? String(format: "%.1f km", v).replacingOccurrences(of: ".0 km", with: " km") : "\(Int(v.rounded())) km" }
    static func kg(_ v: Double) -> String { String(format: "%.1f kg", v).replacingOccurrences(of: ".0 kg", with: " kg") }
}
