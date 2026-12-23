import SwiftUI
import TravelKit

// MARK: - Notifications inbox: every push from the last 7 days

/// Opened from the bell on the trips list, or by tapping a push (straight to its details).
struct InboxSheet: Identifiable {
    let id = UUID()
    var detail: Int?
}

/// The last 7 days of notifications, newest first, grouped by day. A row opens its details; "Open in trip"
/// goes to the section it is about. Swipe to delete; everything older than 7 days is gone on its own.
struct InboxView: View {
    var service: any TravelService
    var start: Int?
    /// The trip and the section (server name) to open; the sheet closes first.
    var openTrip: (Int, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var list: InboxList?
    @State private var error: String?
    @State private var path: [Int] = []
    @State private var onlyUnread = false

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("Notifications")
                .navigationBarTitleDisplayMode(.large)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("closeInbox") }
                    if (list?.unread ?? 0) > 0 {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Mark all read") { Task { await readAll() } }.accessibilityIdentifier("inboxReadAll")
                        }
                    }
                }
                .navigationDestination(for: Int.self) { id in
                    InboxDetail(service: service, id: id, first: list?.items.first { $0.id == id },
                                read: { id, unread in mark(id, unread: unread) },
                                removed: { id, unread in remove(id, unread: unread) },
                                openTrip: { trip, section in dismiss(); openTrip(trip, section) })
                }
        }
        .task {
            if let start { path = [start] }
            await load()
        }
    }

    @ViewBuilder var content: some View {
        if let list {
            let items = onlyUnread ? list.items.filter { !$0.read } : list.items
            List {
                if !list.items.isEmpty {
                    Picker("Show", selection: $onlyUnread) {
                        Text(String(localized: "inbox.filter.all", defaultValue: "All")).tag(false)
                        Text("Unread (\(list.unread))").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .accessibilityIdentifier("inboxFilter")
                }
                ForEach(Self.groups(items), id: \.0) { head, rows in
                    Section {
                        ForEach(rows) { item in
                            NavigationLink(value: item.id) { InboxRow(item: item) }
                                .swipeActions {
                                    Button("Delete", systemImage: "trash", role: .destructive) { Task { await delete(item.id) } }
                                }
                        }
                    } header: { Text(head) }
                }
                if !list.items.isEmpty {
                    Text("Notifications are kept for \(list.keepDays) days.")
                        .font(Theme.small).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity).listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .overlay {
                if items.isEmpty {
                    ContentUnavailableView {
                        Label(onlyUnread ? LocalizedStringKey("You're all caught up.") : LocalizedStringKey("No notifications"), systemImage: "bell")
                    } description: {
                        if !onlyUnread { Text("Trip updates, reminders and alerts from the last 7 days show up here.") }
                    }
                }
            }
            .refreshable { await load() }
            .accessibilityIdentifier("inboxList")
        } else if let error {
            ContentUnavailableView {
                Label(error, systemImage: "exclamationmark.circle")
            } actions: {
                Button("Try again") { Task { self.error = nil; await load() } }.buttonStyle(.glassProminent)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Today, Yesterday, then the date.
    static func groups(_ items: [InboxItem]) -> [(String, [InboxItem])] {
        let cal = Calendar.current
        var out: [(String, [InboxItem])] = []
        for item in items {
            let d = item.created ?? Date()
            let head = cal.isDateInToday(d) ? String(localized: "Today") : cal.isDateInYesterday(d) ? String(localized: "Yesterday")
                : d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            if out.last?.0 == head { out[out.count - 1].1.append(item) } else { out.append((head, [item])) }
        }
        return out
    }

    func load() async {
        do {
            let l = try await service.inbox()
            withAnimation(Theme.spring) { list = l }
            PushCenter.shared.unread = l.unread
        } catch { if list == nil { self.error = error.localizedDescription } }
    }
    func readAll() async {
        guard let l = try? await service.readAllInbox() else { return }
        withAnimation(Theme.spring) { list = l }
        PushCenter.shared.unread = 0
    }
    func delete(_ id: Int) async {
        guard let unread = try? await service.deleteInbox(id) else { return }
        remove(id, unread: unread)
    }
    func mark(_ id: Int, unread: Int) {
        if let i = list?.items.firstIndex(where: { $0.id == id }) { list?.items[i].read = true }
        list?.unread = unread
        PushCenter.shared.unread = unread
    }
    func remove(_ id: Int, unread: Int) {
        withAnimation(Theme.spring) { list?.items.removeAll { $0.id == id } }
        list?.unread = unread
        PushCenter.shared.unread = unread
    }
}

struct InboxRow: View {
    var item: InboxItem
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle().fill(item.read ? .clear : Theme.blue).frame(width: 8, height: 8).padding(.top, 16)
                .accessibilityHidden(true)
            InboxGlyph(item: item, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 15, weight: item.read ? .regular : .semibold)).foregroundStyle(Theme.ink)
                if !item.body.isEmpty {
                    Text(item.body).font(.system(size: 14)).foregroundStyle(Theme.muted).lineLimit(2)
                }
                Text([item.created?.formatted(date: .omitted, time: .shortened), item.tripTitle].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1).padding(.top, 2)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityValue(item.read ? Text("") : Text("New"))
        .accessibilityIdentifier("inboxRow")
    }
}

struct InboxGlyph: View {
    var item: InboxItem
    var size: CGFloat
    var look: (String, Color) {
        switch item.type {
        case "proactive":
            switch item.kind { case "weather": ("cloud.rain.fill", Theme.blue); case "gaps": ("bed.double.fill", Color(hex: 0xAF52DE)); case "closures": ("calendar.badge.exclamationmark", Theme.red); case "rest": ("hourglass", Color(hex: 0x30B0C7)); default: ("sunrise.fill", Color(hex: 0xF5A524)) }
        case "joined", "invited": ("person.badge.plus", Theme.green)
        case "countdown": ("calendar.badge.clock", Theme.orange)
        case "changes": ("pencil", Theme.muted)
        case "money-pace": ("chart.line.uptrend.xyaxis", Theme.red)
        case "money-rate": ("dollarsign", Theme.green)
        case "money-settle": ("scalemass.fill", Color(hex: 0x5E5CE6))
        case "price-watch": ("chart.line.downtrend.xyaxis", Theme.green)
        default: item.type == "travelday" || item.type.hasPrefix("flight-") ? ("airplane", Theme.blue) : ("bell.fill", Theme.red)
        }
    }
    var body: some View {
        let (symbol, tint) = look
        // Something a person did shows their picture, with the kind as a small badge; the rest show the kind.
        if let actor = item.actor {
            PersonAvatar(picture: actor.picture, name: actor.name, size: size)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: symbol).font(.system(size: size * 0.2, weight: .bold)).foregroundStyle(.white)
                        .frame(width: size * 0.42, height: size * 0.42).background(tint, in: .circle)
                        .overlay(Circle().strokeBorder(.background, lineWidth: 2))
                        .offset(x: 3, y: 3)
                }
                .accessibilityHidden(true)
                .accessibilityIdentifier("inboxActor")
        } else {
            Image(systemName: symbol).font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(tint)
                .frame(width: size, height: size).background(tint.opacity(0.12), in: .circle)
                .accessibilityHidden(true)
        }
    }
}

/// One notification: when, which trip, the whole text, and the way into the trip.
struct InboxDetail: View {
    var service: any TravelService
    var id: Int
    var first: InboxItem?
    var read: (Int, Int) -> Void
    var removed: (Int, Int) -> Void
    var openTrip: (Int, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var item: InboxItem?
    @State private var gone = false

    var body: some View {
        ScrollView {
            if let item {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 12) {
                            InboxGlyph(item: item, size: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                if let d = item.created { Text(d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())) }
                                if let t = item.tripTitle { Text(t).fontWeight(.medium).foregroundStyle(Theme.ink) }
                            }
                            .font(.system(size: 13)).foregroundStyle(Theme.muted)
                        }
                        Text(item.title).font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)
                            .accessibilityAddTraits(.isHeader)
                        if !item.body.isEmpty {
                            Text(item.body).font(.system(size: 17)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        }
                        if let trip = item.tripId {
                            Button { openTrip(trip, item.section) } label: {
                                Text(Self.openLabel(item.section)).font(.system(size: 16, weight: .semibold)).padding(.horizontal, 8)
                            }
                            .buttonStyle(.glassProminent)
                            .accessibilityIdentifier("inboxOpenTrip")
                        }
                        if let watch = item.watchId {
                            NavigationLink { PriceWatchView(service: service, open: watch) } label: {
                                Text("Open Price Watch").font(.system(size: 16, weight: .semibold)).padding(.horizontal, 8)
                            }
                            .buttonStyle(.glassProminent)
                            .accessibilityIdentifier("inboxOpenWatch")
                        }
                    }
                    .card(radius: 22, padding: 20)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("inboxDetail")
                    if let e = item.expires {
                        Text("Kept until \(e.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))")
                            .font(Theme.small).foregroundStyle(Theme.muted).padding(.horizontal, 4)
                    }
                }
                .padding(16)
            } else if gone {
                ContentUnavailableView("This notification has expired or was removed.", systemImage: "bell.slash")
                    .padding(.top, 80)
            } else {
                ProgressView().padding(.top, 80)
            }
        }
        .screenBackground()
        .navigationTitle(item?.tripTitle ?? String(localized: "Notifications"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if item != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        Task { if let unread = try? await service.deleteInbox(id) { removed(id, unread); dismiss() } }
                    }
                    .accessibilityIdentifier("inboxDelete")
                }
            }
        }
        .task {
            item = first
            do { item = try await service.inboxItem(id) } catch { if item == nil { gone = true } }
            if let i = item, !i.read, let unread = try? await service.readInbox(id) { item?.read = true; read(id, unread) }
        }
    }

    static func openLabel(_ section: String?) -> LocalizedStringKey {
        switch section {
        case "days": "Open day plan"
        case "bookings": "Open bookings"
        case "budget": "Open budget"
        case "checklist": "Open checklist"
        case "shopping": "Open shopping list"
        case "concierge": "Open goals"
        case "photos": "Open photos"
        case "documents": "Open documents"
        case "people": "Open people"
        case "notes": "Open notes"
        case "ask": "Open assistant"
        default: "Open trip"
        }
    }
}

extension TripDestination {
    /// A notification's section (the server's name) as a place in the trip; nil opens the trip on Today.
    init?(section: String?) {
        switch section {
        case "days": self = .days
        case "bookings": self = .bookings
        case "budget": self = .budget
        case "checklist": self = .checklist
        case "shopping": self = .shopping
        case "documents": self = .docs
        case "people": self = .people
        case "photos": self = .photos
        case "notes": self = .notes
        case "concierge": self = .concierge
        default: return nil
        }
    }
}
