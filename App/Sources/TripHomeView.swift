import SwiftUI
import TravelKit

/// Pages Trip pushes. Docs also opens from Today's document tile.
enum TripPage: Hashable { case docs, people, invite, photos, notes, settings }

/// Trip, opened from the top of every tab: who's going, then documents, photos, notes and the
/// AI Concierge, the trip review once it's over, and Trip settings at the bottom.
/// The days, bookings, money and lists have tabs of their own, so they aren't repeated here.
struct TripHomeView: View {
    @Environment(TripModel.self) private var model
    @Binding var path: [TripPage]
    var close: () -> Void
    var openConcierge: () -> Void
    @State private var reviewing = false

    var body: some View {
        if let full = model.full {
            ScrollView {
                VStack(spacing: 12) {
                    header(full)
                    peopleRow(full)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        docsTile(full)
                        photosTile(full)
                        notesTile(full)
                        conciergeTile(full)
                    }
                    if (full.trip.endDate ?? full.trip.startDate ?? "9999") < Fmt.today() {
                        Button { reviewing = true } label: {
                            row("Trip review", "book.pages.fill", [0x30C26B, 0x12A594], detail: nil)
                        }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("trip-Trip review")
                    }
                    NavigationLink(value: TripPage.settings) {
                        row("Trip settings", "gearshape.fill", [0xA3ADBD, 0x6B7689],
                            detail: model.isOwner ? String(localized: "AI, offline, delete") : String(localized: "AI and offline"))
                    }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("trip-Trip settings")
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .screenBackground()
            .navigationTitle(String(localized: "tab.trip", defaultValue: "Trip", comment: "Trip tab bar: people, documents, photos, notes, settings"))
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await model.load() }
            .navigationDestination(for: TripPage.self) { page in
                switch page {
                case .docs: DocsView()
                case .people: PeopleView(onLeft: close)
                case .invite: ShareCodeView(onLeft: close)
                case .photos: PhotosView()
                case .notes: NotesView()
                case .settings: TripSettingsView(close: close)
                }
            }
            .sheet(isPresented: $reviewing) {
                ReviewView(tripId: full.trip.id, title: full.trip.title, destinations: full.trip.destinations, cover: full.trip.cover, canEdit: model.canEdit, service: model.service)
            }
        }
    }

    func header(_ full: TripFull) -> some View {
        CoverImage(title: full.trip.title, destinations: full.trip.destinations, cover: full.trip.cover, seed: full.trip.id, service: model.service)
            .frame(height: 150)
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(full.trip.title).font(Theme.display(24)).foregroundStyle(.white).lineLimit(2)
                    let dates = Fmt.tripDates(full.trip.startDate, full.trip.endDate, month: full.trip.month)
                    if !dates.isEmpty { Text(dates).font(Theme.small).foregroundStyle(.white.opacity(0.9)) }
                }
                .padding(16)
            }
            .clipShape(.rect(cornerRadius: 24))
            .accessibilityElement(children: .combine)
    }

    func peopleRow(_ full: TripFull) -> some View {
        HStack(spacing: 12) {
            NavigationLink(value: TripPage.people) {
                HStack(spacing: 12) {
                    Avatars(members: full.members)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("People & access").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: String(localized: "\(full.members.count) people") + " · " + full.members.map(\.name).joined(separator: ", "))
                            .font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.press)
            .accessibilityIdentifier("trip-People")
            if model.isOwner {
                NavigationLink(value: TripPage.invite) {
                    Label("Invite", systemImage: "person.badge.plus")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.blue)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("trip-Invite")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(.white, in: .rect(cornerRadius: 22))
        .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
    }

    func docsTile(_ full: TripFull) -> some View {
        let warnings = full.warningCount
        return tile("Docs", "wallet.pass.fill", [0xFF8A8F, 0xE5484D], page: .docs, badge: warnings,
                    caption: warnings == 0 ? String(localized: "All good") : String(localized: "\(warnings) to check"))
    }

    func photosTile(_ full: TripFull) -> some View {
        tile("Photos", "photo.on.rectangle.angled", [0x6BB8FF, 0x0A84FF], page: .photos, badge: 0,
             caption: full.photos.isEmpty ? String(localized: "Add the first ones") : String(localized: "\(full.photos.count) photos"))
    }

    func notesTile(_ full: TripFull) -> some View {
        let count = full.items.filter { $0.kind == .note }.count + ((full.trip.notes ?? "").isEmpty ? 0 : 1)
        return tile("Notes", "note.text", [0xA3ADBD, 0x6B7689], page: .notes, badge: 0,
                    caption: count == 0 ? String(localized: "Write one") : String(localized: "\(count) notes"))
    }

    /// The AI Concierge: its goals, and a blue count of suggestions waiting for a yes or no.
    func conciergeTile(_ full: TripFull) -> some View {
        let goals = full.goals ?? []
        let waiting = (full.shopping ?? []).filter(\.isSuggestion).count + full.tasks.filter(\.isSuggestion).count
        return Button(action: openConcierge) {
            tileFace("AI Concierge", "sparkles", [0x5AC8FA, 0x7A5AF8], badge: waiting, badgeColor: Theme.blue,
                     caption: goals.isEmpty ? String(localized: "The best places for what you want from the trip") : goals.map(\.title).joined(separator: " · "))
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("trip-concierge")
    }

    // MARK: - Pieces

    func tile(_ title: LocalizedStringKey, _ symbol: String, _ colors: [UInt32], page: TripPage, badge: Int, badgeColor: Color = Theme.red, caption: String) -> some View {
        NavigationLink(value: page) { tileFace(title, symbol, colors, badge: badge, badgeColor: badgeColor, caption: caption) }
            .buttonStyle(.press)
            .accessibilityIdentifier("trip-\(page)")
    }

    private func tileFace(_ title: LocalizedStringKey, _ symbol: String, _ colors: [UInt32], badge: Int, badgeColor: Color, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                icon(symbol, colors)
                Spacer()
                if badge > 0 {
                    Text(verbatim: "\(badge)").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                        .frame(minWidth: 22, minHeight: 22).background(badgeColor, in: .capsule)
                }
            }
            Spacer(minLength: 8)
            Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
            Text(caption).font(Theme.small).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
        .background(.white, in: .rect(cornerRadius: 22))
        .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
    }

    func row(_ title: LocalizedStringKey, _ symbol: String, _ colors: [UInt32], detail: String?) -> some View {
        HStack(spacing: 12) {
            icon(symbol, colors)
            Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.85).layoutPriority(1)  // long titles (de "Reiseeinstellungen") never break mid-word; the detail gives way
            Spacer(minLength: 8)
            if let detail { Text(detail).font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(1) }
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 14).frame(minHeight: 60)
        .background(.white, in: .rect(cornerRadius: 22))
        .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
    }

    func icon(_ symbol: String, _ colors: [UInt32]) -> some View {
        Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(LinearGradient(colors: colors.map { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 10))
    }
}

/// Trip settings: AI, what's saved on this iPhone, and (for the owner) Delete trip at the bottom, behind the slide-to-delete sheet.
struct TripSettingsView: View {
    @Environment(TripModel.self) private var model
    var close: () -> Void
    @State private var cacheSize = 0
    @State private var deleting = false

    var body: some View {
        List {
            Section("AI") {
                NavigationLink { AISettingsView() } label: {
                    Label { Text("AI settings") } icon: { badge("sparkles", Theme.blue) }
                }
                .accessibilityIdentifier("settings-AI settings")
            }
            if let plan = model.full?.plan { TripPlanSection(plan: plan, tripId: model.id) }
            Section("On this iPhone") {
                if let live = model.service as? LiveService {
                    HStack {
                        Label { Text("Saved for offline") } icon: { badge("arrow.down.circle.fill", Theme.muted) }
                        Spacer()
                        Text(Fmt.fileSize(cacheSize)).foregroundStyle(Theme.muted)
                    }
                    .onAppear { cacheSize = live.cache.bytes }
                } else {
                    Label { Text("Demo trip — changes stay on this iPhone until you close the app") } icon: { badge("theatermasks.fill", Theme.muted) }
                        .foregroundStyle(Theme.muted)
                }
            }
            if model.isOwner {
                Section {
                    Button(role: .destructive) { deleting = true } label: {
                        Label("Delete trip", systemImage: "trash")
                            .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.red)
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("deleteTrip")
                } footer: {
                    Text("Asks again before deleting. Everyone on the trip loses it.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Trip settings")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $deleting) { DeleteTripSheet { close() }.environment(model) }
    }

    func badge(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 28, height: 28).background(color, in: .rect(cornerRadius: 8))
    }
}

/// The Plan tab: the days with their map, and the bookings, one segmented control apart.
struct PlanView: View {
    @Binding var part: PlanPart
    var openChecklist: () -> Void
    @Binding var day: String

    var body: some View {
        Group {
            switch part {
            case .days: DaysView(openChecklist: openChecklist, day: $day)
            case .bookings: BookingsView(day: day)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker(String(localized: "tab.plan", defaultValue: "Plan", comment: "Trip tab bar: the days and the bookings"), selection: $part) {
                Text("Days").tag(PlanPart.days)
                Text("Bookings").tag(PlanPart.bookings)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Theme.paper)
            .accessibilityIdentifier("planPart")
        }
        .sensoryFeedback(.selection, trigger: part)
    }
}

/// The Lists tab: checklist, packing and shopping, one segmented control apart.
struct ListsView: View {
    @Binding var part: ListPart
    @Binding var shopList: Int?

    var body: some View {
        Group {
            switch part {
            case .checklist: ChecklistView(list: .todo).id(ListPart.checklist).tripToolbar()
            case .packing: ChecklistView(list: .packing).id(ListPart.packing).tripToolbar()
            case .shopping: ShoppingView(listFilter: $shopList)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker(String(localized: "tab.lists", defaultValue: "Lists", comment: "Trip tab bar: checklist, packing and shopping"), selection: $part) {
                Text("Checklist").tag(ListPart.checklist)
                Text("Packing").tag(ListPart.packing)
                Text("Shopping").tag(ListPart.shopping)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Theme.paper)
            .accessibilityIdentifier("listPart")
        }
        // An inline title: a large one hides behind the segmented control and leaves an empty band.
        .navigationTitle(String(localized: "tab.lists", defaultValue: "Lists", comment: "Trip tab bar: checklist, packing and shopping"))
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: part)
    }
}
