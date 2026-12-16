import SwiftUI
import MapKit
import TravelKit

/// "Everything" — what the All tab opens: a mini trip map, the Ask bar and a bento grid of every part of the trip.
/// The other tabs keep their pages; this only replaces the old More list.
struct AllView: View {
    @Environment(TripModel.self) private var model
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var close: () -> Void
    var open: (TripTab) -> Void
    @State private var cacheSize = 0
    @State private var account = false
    @State private var deleting = false
    @State private var reviewing = false

    let gap: CGFloat = 8, row: CGFloat = 96

    var body: some View {
        if let full = model.full {
            ScrollView {
                VStack(spacing: 12) {
                    mapCard(full)
                    NavigationLink { AskView() } label: { askBar }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("more-Ask AI")
                    NavigationLink { ConciergeView() } label: { conciergeCard(full) }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("more-AI Concierge")
                    if (full.trip.endDate ?? full.trip.startDate ?? "9999") < Fmt.today() {
                        Button { reviewing = true } label: { reviewCard(full) }
                            .buttonStyle(.press)
                            .accessibilityIdentifier("more-Trip review")
                    }
                    grid(full)
                    if model.isOwner {
                        Button { deleting = true } label: {
                            Label("Delete trip", systemImage: "trash")
                                .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.red)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(.white, in: .capsule)
                        }
                        .buttonStyle(.press)
                        .padding(.top, 12)
                        .accessibilityIdentifier("deleteTrip")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Theme.paper.ignoresSafeArea())
            .navigationTitle("Everything")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button { close() } label: { Label("All trips", systemImage: "square.grid.2x2") }
                        Button { account = true } label: { Label("Account and data", systemImage: "person.text.rectangle") }
                        Button(role: .destructive) { close(); Task { await app.signOut() } } label: {
                            Label(model.service.isDemo ? "Leave the demo" : "Sign out of this iPhone", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    } label: { Image(systemName: "person.crop.circle") }
                    .accessibilityIdentifier("allAccount")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityIdentifier("closeAll")
                }
            }
            .sheet(isPresented: $account) { AccountView(service: model.service) }
            .sheet(isPresented: $reviewing) {
                ReviewView(tripId: full.trip.id, title: full.trip.title, destinations: full.trip.destinations, cover: full.trip.cover, canEdit: model.canEdit, service: model.service)
            }
            .sheet(isPresented: $deleting) { DeleteTripSheet { close() }.environment(model) }
        }
    }

    // MARK: - Map and Ask

    func mapCard(_ full: TripFull) -> some View {
        let stops = full.items.filter { $0.lat != nil && $0.lng != nil && $0.status != .cancelled }
            .sorted { (($0.startDate ?? "") + ($0.startTime ?? "")) < (($1.startDate ?? "") + ($1.startTime ?? "")) }
        let coords = stops.map { CLLocationCoordinate2D(latitude: $0.lat!, longitude: $0.lng!) }
        return Button { open(.days) } label: {
            Map(initialPosition: .automatic, interactionModes: []) {
                ForEach(Array(stops.enumerated()), id: \.element.id) { i, item in
                    Annotation("", coordinate: coords[i]) {
                        Circle().fill(Theme.color(for: item.kind)).frame(width: 12, height: 12)
                            .overlay(Circle().stroke(.white, lineWidth: 2.5))
                            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                    }
                }
                if coords.count > 1 {
                    MapPolyline(coordinates: coords)
                        .stroke(Theme.blue.opacity(0.85), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 7]))
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .allowsHitTesting(false)
            .frame(height: 150)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(full.trip.destinations ?? full.trip.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text("\(full.days.count) days · \(stops.count) places").font(Theme.small).foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .glassEffect(.regular, in: .rect(cornerRadius: 14))
                .padding(10)
            }
            .overlay(alignment: .topTrailing) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.ink)
                    .frame(width: 32, height: 32)
                    .glassEffect(.regular, in: .circle)
                    .padding(10)
            }
            .clipShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("allMap")
    }

    var askBar: some View {
        HStack(spacing: 10) {
            PlaneMascot(mood: .idle, size: 36)
            Text("Ask about this trip…").font(.system(size: 16)).foregroundStyle(Theme.muted)
            Spacer()
            Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                .frame(width: 34, height: 34).background(Theme.blue, in: .circle)
        }
        .padding(.leading, 12).padding(.trailing, 10)
        .frame(height: 56)
        .background(.white, in: .capsule)
        .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
    }

    /// Once the trip is over: the end-of-trip review.
    func reviewCard(_ full: TripFull) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "book.pages.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(LinearGradient(colors: [Theme.green, Color(hex: 0x12A594)], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 2) {
                Text("Trip review").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                Text("Look back at the days, photos and spending").font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
        }
        .padding(12)
        .background(.white, in: .rect(cornerRadius: 20))
        .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
    }

    /// The AI Concierge: its goals and how many suggestions wait for a yes or no.
    func conciergeCard(_ full: TripFull) -> some View {
        let goals = full.goals ?? []
        let waiting = (full.shopping ?? []).filter(\.isSuggestion).count + full.tasks.filter(\.isSuggestion).count
        return HStack(spacing: 12) {
            Image(systemName: "sparkles").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(LinearGradient(colors: [Color(hex: 0x5AC8FA), Theme.blue, Color(hex: 0x7A5AF8)], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 2) {
                Text("AI Concierge").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(goals.isEmpty ? String(localized: "The best places for what you want from the trip") : goals.map(\.title).joined(separator: " · "))
                    .font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 4)
            if waiting > 0 {
                Text("\(waiting) new").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4).background(Theme.blue, in: .capsule)
            }
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
        }
        .padding(12)
        .background(.white, in: .rect(cornerRadius: 22))
        .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
    }

    // MARK: - Bento

    func grid(_ full: TripFull) -> some View {
        let todo = full.tasks.filter { $0.list == .todo && $0.counts }, todoDone = todo.filter(\.done).count
        let packing = full.tasks.filter { $0.list == .packing && $0.counts }, packed = packing.filter(\.done).count
        let toBuy = (full.shopping ?? []).filter { $0.counts && !$0.bought }.count
        let bookings = full.bookings, booked = bookings.filter { $0.status == .booked || $0.status == .done }.count
        let warnings = full.warningCount
        let noteCount = full.items.filter { $0.kind == .note }.count + ((full.trip.notes ?? "").isEmpty ? 0 : 1)

        return VStack(spacing: gap) {
            HStack(spacing: gap) {
                budgetTile.frame(height: row * 2 + gap)
                VStack(spacing: gap) {
                    tile("Checklist", "checklist", [0xFFB547, 0xF08C00], id: "Checklist") {
                        progress(Double(todoDone), of: Double(todo.count), tint: Theme.orange)
                        caption(todo.isEmpty ? "Nothing yet" : "\(todoDone) of \(todo.count) done")
                    } destination: { ChecklistView(list: .todo) }
                    HStack(spacing: gap) {
                        tile("Packing", "suitcase.fill", [0xFF8FB1, 0xE0457B], id: "Packing") {
                            caption(packing.isEmpty ? "Start a list" : "\(packed)/\(packing.count) packed")
                        } destination: { ChecklistView(list: .packing) }
                        tile("Shopping", "bag.fill", [0x5DD88B, 0x1F9D55], id: "Shopping") {
                            caption(toBuy == 0 ? "All bought" : "\(toBuy) to buy")
                        } destination: { ShoppingView() }
                    }
                }
            }
            HStack(spacing: gap) {
                tile("People", "person.2.fill", [0xA78BFA, 0x7A5AF8], id: "People") {
                    HStack(spacing: 6) {
                        HStack(spacing: -8) {
                            ForEach(full.members.prefix(3)) { m in
                                Text(String(m.name.prefix(1)).uppercased())
                                    .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                                    .frame(width: 24, height: 24)
                                    .background(Color(hex: [0x7A5AF8, 0x0A84FF, 0xE0457B][m.id % 3]), in: .circle)
                                    .overlay(Circle().stroke(.white, lineWidth: 2))
                            }
                        }
                        caption("\(full.members.count) people")
                    }
                } destination: { PeopleView(onLeft: close) }
                HStack(spacing: gap) {
                    tile("Notes", "note.text", [0xA3ADBD, 0x6B7689], id: "Notes") {
                        caption(noteCount == 0 ? "Write one" : "\(noteCount) notes")
                    } destination: { NotesView() }
                    tile("AI", "sparkles", [0x8FC2FF, 0x0A84FF], id: "AI settings") {
                        caption("Settings")
                    } destination: { AISettingsView() }
                }
            }
            HStack(spacing: gap) {
                tile("Photos", "photo.on.rectangle.angled", [0x6BB8FF, 0x0A84FF], id: "Photos") {
                    if full.photos.isEmpty {
                        caption("Add the first ones")
                    } else {
                        HStack(spacing: 4) {
                            ForEach(full.photos.prefix(3)) { p in
                                RemoteImage(path: p.urls?.thumb, service: model.service)
                                    .frame(width: 28, height: 28).clipShape(.rect(cornerRadius: 6))
                            }
                            Text(verbatim: "\(full.photos.count)").font(Theme.small).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                } destination: { PhotosView() }
                tabTile("Docs", "wallet.pass.fill", [0xFF8A8F, 0xE5484D], id: "Docs", badge: warnings, tab: .docs) {
                    caption(warnings == 0 ? "All good" : "\(warnings) to check")
                }
            }
            HStack(spacing: gap) {
                tabTile("Bookings", "ticket.fill", [0x6BB8FF, 0x0A84FF], id: "Bookings", badge: 0, tab: .bookings) {
                    caption(bookings.isEmpty ? "None yet" : bookings.count == booked ? "\(booked) booked" : "\(booked) booked · \(bookings.count - booked) to book")
                }
                offlineTile
            }
        }
    }

    var budgetTile: some View {
        let spent = model.budget?.totalSpent ?? 0, total = model.budget?.totalBudget
        let share = total.map { $0 > 0 ? min(1, spent / $0) : 0 }
        return NavigationLink { BudgetView() } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    icon("brazilianrealsign", [0x5DD88B, 0x1F9D55])
                    Spacer()
                    if let share {
                        ZStack {
                            Circle().stroke(Theme.green.opacity(0.15), lineWidth: 6)
                            Circle().trim(from: 0, to: share).stroke(Theme.green, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                        }
                        .frame(width: 40, height: 40)
                    }
                }
                Spacer(minLength: 0)
                Text(share.map { String(localized: "Budget · \(Fmt.percent($0))") } ?? String(localized: "Budget")).font(Theme.small).foregroundStyle(Theme.muted)
                Text(Fmt.money(spent)).font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.ink)
                    .minimumScaleFactor(0.6).lineLimit(1).contentTransition(.numericText())
                if let total { caption("of \(Fmt.money(total))") } else { caption("spent so far") }
            }
            .modifier(TileBox())
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("more-Budget")
    }

    var offlineTile: some View {
        VStack(alignment: .leading, spacing: 4) {
            icon(model.service.isDemo ? "theatermasks.fill" : "arrow.down.circle.fill", [0xA3ADBD, 0x6B7689])
            Spacer(minLength: 0)
            Text(model.service.isDemo ? "Demo trip" : "Offline").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            if let live = model.service as? LiveService {
                caption("\(Fmt.fileSize(cacheSize)) saved").onAppear { cacheSize = live.cache.bytes }
            } else {
                caption("Stays on this iPhone")
            }
        }
        .modifier(TileBox())
        .frame(height: row)
    }

    // MARK: - Pieces

    func tile<C: View, D: View>(_ title: LocalizedStringKey, _ symbol: String, _ colors: [UInt32], id: String,
                                @ViewBuilder content: () -> C, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink(destination: destination) {
            VStack(alignment: .leading, spacing: 4) {
                icon(symbol, colors)
                Spacer(minLength: 0)
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
                content()
            }
            .modifier(TileBox())
        }
        .buttonStyle(.press)
        .frame(height: row)
        .accessibilityIdentifier("more-\(id)")
    }

    /// Docs and Bookings are tabs already: the tile switches to the tab instead of opening a copy.
    func tabTile<C: View>(_ title: LocalizedStringKey, _ symbol: String, _ colors: [UInt32], id: String, badge: Int, tab: TripTab, @ViewBuilder content: () -> C) -> some View {
        Button { open(tab) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    icon(symbol, colors)
                    Spacer()
                    if badge > 0 {
                        Text(verbatim: "\(badge)").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                            .frame(minWidth: 22, minHeight: 22).background(Theme.red, in: .capsule)
                    }
                }
                Spacer(minLength: 0)
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
                content()
            }
            .modifier(TileBox())
        }
        .buttonStyle(.press)
        .frame(height: row)
        .accessibilityIdentifier("more-\(id)")
    }

    func icon(_ symbol: String, _ colors: [UInt32]) -> some View {
        Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(LinearGradient(colors: colors.map { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 10))
    }

    func caption(_ text: LocalizedStringKey) -> some View {
        Text(text).font(Theme.small).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
    }

    func progress(_ value: Double, of total: Double, tint: Color) -> some View {
        Capsule().fill(tint.opacity(0.15)).frame(height: 5)
            .overlay(alignment: .leading) {
                GeometryReader { g in Capsule().fill(tint).frame(width: g.size.width * (total > 0 ? value / total : 0)) }
            }
            .padding(.vertical, 2)
    }
}

private struct TileBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.white, in: .rect(cornerRadius: 22))
            .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
    }
}
