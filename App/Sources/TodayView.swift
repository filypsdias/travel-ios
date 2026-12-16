import SwiftUI
import TravelKit

/// The trip's front page: photo hero with the plane, a centred title and host row, the countdown card,
/// what's next and quick tiles.
struct TodayView: View {
    @Environment(TripModel.self) private var model
    @Binding var tab: TripTab
    @Binding var askOpen: Bool
    var close: () -> Void
    @State private var openItem: Item?
    @State private var sharing = false
    @State private var pickingPhoto = false

    var body: some View {
        if let full = model.full {
            ScrollView {
                VStack(spacing: 24) {
                    hero(full)
                    titleBlock(full)
                    countdown(full)
                    nextUp(full)
                    tiles(full)
                }
                .padding(.bottom, 40)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .screenBackground()
            .ignoresSafeArea(edges: .top)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: close) { Image(systemName: "chevron.left") }
                        .accessibilityLabel("All trips").accessibilityIdentifier("closeTrip")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // The owner shares from here; everyone else sees who's in and their own access.
                    Button { sharing = true } label: { Image(systemName: model.isOwner ? "person.crop.circle.badge.plus" : "person.2") }
                        .accessibilityLabel(model.isOwner ? "Share trip" : "People").accessibilityIdentifier("shareTrip")
                }
            }
            .refreshable { await model.load() }
            .sheet(item: $openItem) { item in BookingDetail(item: item).environment(model) }
            .sheet(isPresented: $pickingPhoto) { TripPhotoView().environment(model).presentationDetents([.large]) }
            .sheet(isPresented: $sharing) {
                NavigationStack {
                    // Owners land on the invite code, with who's going one tap away; everyone else sees who's going.
                    Group {
                        if model.isOwner { ShareCodeView(onLeft: { sharing = false; close() }) } else { PeopleView(onLeft: { sharing = false; close() }) }
                    }
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { sharing = false }.accessibilityIdentifier("closeShare") } }
                }
                .environment(model)
                .presentationDetents([.large])
            }
        }
    }

    func hero(_ full: TripFull) -> some View {
        let photos = Array(full.photos.prefix(3))
        return ZStack {
            // The trip photo when there is one (automatic, picked or the family's own), else the family's photos.
            if full.trip.cover == nil && photos.count >= 3 {
                // Airbnb-style photo grid: one big, two stacked.
                HStack(spacing: 3) {
                    RemoteImage(path: photos[0].urls?.display ?? photos[0].urls?.thumb, service: model.service)
                    VStack(spacing: 3) {
                        RemoteImage(path: photos[1].urls?.thumb, service: model.service)
                        RemoteImage(path: photos[2].urls?.thumb, service: model.service)
                    }
                    .frame(width: 130)
                }
            } else {
                CoverImage(title: full.trip.title, destinations: full.trip.destinations, cover: full.trip.cover, seed: full.trip.id, service: model.service)
            }
            LinearGradient(colors: [.black.opacity(0.25), .clear, .clear], startPoint: .top, endPoint: .bottom)
            FlyingPlane()
        }
        .frame(height: 340)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: Theme.rXl, bottomTrailingRadius: Theme.rXl))
        .overlay(alignment: .bottomTrailing) {
            if model.isOwner {
                Button { pickingPhoto = true } label: {
                    Image(systemName: "camera.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                        .frame(width: 44, height: 44)
                }
                .glassPill()
                .padding(18)
                .accessibilityLabel("Change trip photo").accessibilityIdentifier("changeHeader")
            }
        }
    }

    func titleBlock(_ full: TripFull) -> some View {
        let owner = full.members.first { $0.role == .owner }
        return VStack(spacing: 8) {
            if !model.isOwner { AccessChip() }
            Text(full.trip.title).font(Theme.display(30)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                .accessibilityIdentifier("tripTitle")
            if let c = full.trip.headerCredit { PhotoCredit(credit: c) }
            Text(full.trip.destinations ?? "").font(Theme.body).foregroundStyle(Theme.muted)
            let people = full.travellers.isEmpty ? (full.trip.travelers ?? 0) : full.travellers.count
            Text(people > 0 ? String(localized: "\(Fmt.range(full.trip.startDate, full.trip.endDate)) · \(people) travellers") : Fmt.range(full.trip.startDate, full.trip.endDate))
                .font(Theme.small).foregroundStyle(Theme.ink)
            Divider().padding(.vertical, 8)
            HStack(spacing: 12) {
                Avatars(names: full.members.map(\.name))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Planned by \(owner?.name ?? String(localized: "you"))").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text("\(full.members.count) people · \(full.items.count) plans").font(Theme.small).foregroundStyle(Theme.muted)
                }
                Spacer()
            }
        }
        .padding(.horizontal, 24)
    }

    @ViewBuilder
    func countdown(_ full: TripFull) -> some View {
        let d = Fmt.daysUntil(full.trip.startDate)
        let end = Fmt.daysUntil(full.trip.endDate)
        let (title, sub): (String, String) = {
            guard let d else { return (String(localized: "Pick your dates"), String(localized: "Add dates to see the countdown")) }
            if d > 1 { return (String(localized: "Starts in \(d) days"), Fmt.longDate(full.trip.startDate)) }
            if d == 1 { return (String(localized: "Starts tomorrow"), Fmt.longDate(full.trip.startDate)) }
            if d == 0 { return (String(localized: "Starts today"), String(localized: "Have a great trip!")) }
            if let end, end >= 0 { return (String(localized: "Day \(-d + 1) of \(full.days.count)"), String(localized: "Ends \(Fmt.longDate(full.trip.endDate))")) }
            return (String(localized: "Trip finished"), String(localized: "Hope it was wonderful"))
        }()
        Button { tab = .days } label: {
            HStack(spacing: 16) {
                CalendarTile(ymd: full.currentDay())
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(Theme.title).foregroundStyle(Theme.ink).contentTransition(.numericText())
                    Text(sub).font(Theme.small).foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
            }
            .card(radius: Theme.rLg)
        }
        .buttonStyle(.press)
        .padding(.horizontal, 20)
        .accessibilityIdentifier("countdown")
    }

    @ViewBuilder
    func nextUp(_ full: TripFull) -> some View {
        let next = full.upcoming(limit: 3)
        if !next.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Next up", action: "All bookings") { tab = .bookings }
                ForEach(next) { item in
                    Button { openItem = item } label: { PlanRow(item: item, showDate: true) }
                        .buttonStyle(.press)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    func tiles(_ full: TripFull) -> some View {
        let budget = model.budget
        let warnings = full.warningCount
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Trip at a glance")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                NavigationLink { ChecklistView(list: .todo) } label: {
                    Tile(symbol: "checklist", color: Theme.blue, value: "\(full.tasks.filter { $0.list == .todo && $0.counts && !$0.done }.count)", label: String(localized: "To-dos left"))
                }
                NavigationLink { BudgetView() } label: {
                    Tile(symbol: "brazilianrealsign.circle.fill", color: Theme.green,
                         value: Fmt.money(budget?.totalSpent ?? 0).replacingOccurrences(of: ",00", with: ""), label: String(localized: "Spent so far"))
                }
                Button { tab = .docs } label: {
                    Tile(symbol: warnings > 0 ? "exclamationmark.triangle.fill" : "checkmark.shield.fill", color: warnings > 0 ? Theme.orange : Theme.green,
                         value: warnings > 0 ? "\(warnings)" : String(localized: "All set"), label: warnings > 0 ? String(localized: "Document alerts") : String(localized: "Documents"))
                }
                NavigationLink { ChecklistView(list: .packing) } label: {
                    Tile(symbol: "suitcase.fill", color: Color(hex: 0x7A5AF8),
                         value: "\(full.tasks.filter { $0.list == .packing && $0.counts && $0.done }.count)/\(full.tasks.filter { $0.list == .packing && $0.counts }.count)", label: String(localized: "Packed"))
                }
            }
            .buttonStyle(.press)
        }
        .padding(.horizontal, 20)
    }
}

struct Tile: View {
    var symbol: String
    var color: Color
    var value: String
    var label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(color)
                .frame(width: 38, height: 38).background(color.opacity(0.12), in: .rect(cornerRadius: 11))
            Text(value).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(label).font(Theme.small).foregroundStyle(Theme.muted)
        }
        .card(radius: Theme.rLg)
    }
}

struct CalendarTile: View {
    var ymd: String?
    var body: some View {
        let d = Fmt.date(ymd)
        VStack(spacing: 0) {
            Text(d.map { Fmt.weekday($0).uppercased() } ?? "—").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).padding(.vertical, 3).background(Theme.blue)
            Text(d.map { Fmt.dayNum($0) } ?? "?").font(.system(size: 24, weight: .semibold)).foregroundStyle(Theme.ink)
                .frame(maxHeight: .infinity)
        }
        .frame(width: 52, height: 56)
        .background(.white)
        .clipShape(.rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
        .shadow(color: .black.opacity(0.08), radius: 6, y: 3)
    }
}

struct Avatars: View {
    var names: [String]
    var body: some View {
        HStack(spacing: -10) {
            ForEach(Array(names.prefix(3).enumerated()), id: \.offset) { i, n in
                Text(String(n.prefix(1)).uppercased())
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Covers.gradient(seed: i + n.count), in: .circle)
                    .overlay(Circle().stroke(.white, lineWidth: 2))
            }
        }
    }
}

/// One plan as a row: kind icon, title, time and place.
struct PlanRow: View {
    var item: Item
    var showDate = false
    var day: String? = nil

    var subtitle: String {
        var parts: [String] = []
        if showDate { parts.append(Fmt.weekdayDate(item.startDate)) }
        if let day, item.startDate != day, item.kind == .hotel || item.kind == .car {
            parts.append(item.endDate == day ? (item.kind == .car ? String(localized: "Return") : String(localized: "Check-out")) : String(localized: "Continues"))
        } else if let t = item.startTime { parts.append(Fmt.time(t)) }
        if let l = item.location, !l.isEmpty { parts.append(l) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 14) {
            KindIcon(kind: item.kind)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(2)
                Text(subtitle).font(Theme.small).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 4)
            if item.status == .booked {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.green)
            } else if item.status == .idea {
                Badge(text: "idea", color: Theme.orange)
            }
        }
        .card(padding: 14)
    }
}
