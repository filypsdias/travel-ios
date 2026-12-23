import SwiftUI
import TravelKit

/// The trip's front page: photo hero with the plane, a centred title and host row, the countdown card,
/// what's next and quick tiles.
struct TodayView: View {
    @Environment(TripModel.self) private var model
    var go: (TripDestination) -> Void
    @Binding var askOpen: Bool
    var close: () -> Void
    @State private var openItem: Item?
    @State private var pickingPhoto = false
    @State private var reminding: Item?
    @State private var moneyKind: MoneyAlerts.Kind?
    @State private var closing = false
    @State private var reviewing: ProactiveCard?
    @State private var choosing = false
    @State private var lookingBack = false
    @State private var choosingMaps = false

    var body: some View {
        if let full = model.full {
            ScrollView {
                VStack(spacing: 24) {
                    hero(full)
                    titleBlock(full)
                    countdown(full)
                    if finished(full) {
                        memories(full)
                    } else {
                        // UX 09A: what the traveller has to get to comes before weather and suggestions.
                        if full.isFreeDay() { freeDay }
                        if let item = full.nextTimed() { departure(item) }
                    }
                    if PushCenter.shared.offer { NotifyOffer().padding(.horizontal, 20).transition(.opacity) }
                    if full.plan?.features.liveFlights != false {
                        ForEach(FlightReminders.ahead(full.items, days: 3)) { f in
                            Button { reminding = f } label: { FlightRemindersEntry(item: f, named: true) }.buttonStyle(.press).padding(.horizontal, 20)
                                .accessibilityIdentifier("todayReminders-\(f.id)")
                        }
                    }
                    if let m = model.money, model.isNear(m), !m.now(model.rate).isEmpty {
                        MoneyNow(money: m, rate: model.rate) { moneyKind = $0 }.padding(.horizontal, 20)
                    }
                    if let c = model.closures, c.speaks {
                        Button { closing = true } label: { ClosuresNow(closures: c) }.buttonStyle(.press).padding(.horizontal, 20).accessibilityIdentifier("closuresNow")
                    }
                    // Suggestions; after the countdown so the page still opens on the trip.
                    ProactiveFeed(go: go, openDay: openDay, review: { reviewing = $0 }, choose: { choosing = true })
                    nextUp(full)
                    tiles(full)
                }
                .padding(.bottom, 40)
                .animation(Theme.spring, value: PushCenter.shared.offer)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .screenBackground()
            .ignoresSafeArea(edges: .top)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: close) { Image(systemName: "chevron.left") }
                        .accessibilityLabel("All trips").accessibilityIdentifier("closeTrip")
                }
            }
            .refreshable { await model.load(); await model.loadCards(); await model.loadMoney(); await model.loadClosures() }
            .task { await model.loadCards() }
            .task { await model.loadMoney() }
            .task { await model.loadClosures(wait: true) }
            .sheet(item: $moneyKind, onDismiss: { Task { await model.loadMoney() } }) { k in
                MoneyAlertsView(model: model, first: k) { model.showBalances = $0; go(.budget) }
            }
            .sheet(isPresented: $closing) { ClosuresView(model: model, openDay: openDay) }
            .sheet(item: $reviewing) { SuggestionView(model: model, card: $0, openDay: openDay) }
            .sheet(isPresented: $choosing, onDismiss: { Task { await model.loadCards() } }) { SuggestionChoices(model: model, go: go) }
            .sheet(item: $openItem) { item in BookingDetail(item: item).environment(model) }
            .sheet(item: $reminding) { f in
                // The reminders close before the flight's page opens.
                FlightRemindersView(model: model, item: f, edit: model.canEdit ? { Task { try? await Task.sleep(for: .milliseconds(600)); openItem = f } } : nil)
            }
            .sheet(isPresented: $pickingPhoto) { TripPhotoView().environment(model).presentationDetents([.large]) }
            .sheet(isPresented: $lookingBack) {
                ReviewView(tripId: full.trip.id, title: full.trip.title, destinations: full.trip.destinations, cover: full.trip.cover, canEdit: model.canEdit, service: model.service)
            }
        }
    }

    private func openDay(_ day: String) { model.showDay = day; go(.days) }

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
            Text(people > 0 ? String(localized: "\(Fmt.tripDates(full.trip.startDate, full.trip.endDate, month: full.trip.month)) · \(people) travellers") : Fmt.tripDates(full.trip.startDate, full.trip.endDate, month: full.trip.month))
                .font(Theme.small).foregroundStyle(Theme.ink)
            Divider().padding(.vertical, 8)
            HStack(spacing: 12) {
                Avatars(members: full.members)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Planned by \(owner?.name ?? String(localized: "you"))").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                    // QA F-72: each count its own plural ("1 person", "2 plans").
                    Text(verbatim: "\(String(localized: "\(full.members.count) people")) · \(String(localized: "\(full.items.count) plans"))").font(Theme.small).foregroundStyle(Theme.muted)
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
        Button { go(.days) } label: {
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

    func finished(_ full: TripFull) -> Bool { (full.trip.endDate ?? full.trip.startDate ?? "9999") < Fmt.today() }

    /// Once the trip is over, looking back comes before anything about what's next.
    func memories(_ full: TripFull) -> some View {
        VStack(spacing: 9) {
            memory("Review this trip", "Look back at the itinerary", "book.pages.fill") { lookingBack = true }
                .accessibilityIdentifier("todayReview")
            memory("Photos and memories", "Open the shared album", "photo.on.rectangle.angled") { go(.photos) }
                .accessibilityIdentifier("todayPhotos")
        }
        .padding(.horizontal, 20)
    }

    func memory(_ title: LocalizedStringKey, _ text: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.blue)
                    .frame(width: 44, height: 44).background(Theme.blue.opacity(0.12), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(text).font(Theme.small).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
            }
            .card(radius: Theme.rLg)
        }
        .buttonStyle(.press)
    }

    func departure(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Coming up", action: "All bookings") { go(.bookings) }
            VStack(alignment: .leading, spacing: 12) {
                Button { openItem = item } label: {
                    HStack(alignment: .top, spacing: 14) {
                        KindIcon(kind: item.kind)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: "\(Fmt.weekdayDate(item.startDate)) · \(Fmt.time(item.startTime ?? ""))")
                                .font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                            Text("Local time").font(Theme.small).foregroundStyle(Theme.muted)
                            Text(item.title).font(Theme.body).foregroundStyle(Theme.ink)
                            if let place = item.place { Text(place).font(Theme.small).foregroundStyle(Theme.muted) }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("todayNext")
                if item.lat != nil || item.place != nil {
                    Button { choosingMaps = true } label: {
                        Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill").frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.blue)
                    .accessibilityIdentifier("todayDirections")
                    .mapsChooser(String(localized: "Directions"), isPresented: $choosingMaps) {
                        MapsOpener.directions(to: [MapStop(name: item.title, lat: item.lat, lng: item.lng, address: item.place)], in: $0)
                    }
                }
            }
            .card(radius: Theme.rLg)
        }
        .padding(.horizontal, 20)
    }

    var freeDay: some View {
        Button { go(.days) } label: {
            HStack(spacing: 14) {
                Image(systemName: "sun.max.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.orange)
                    .frame(width: 44, height: 44).background(Theme.orange.opacity(0.12), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Free day").font(.headline).foregroundStyle(Theme.ink)
                    Text("Nothing is planned for today. Open the plan.").font(Theme.small).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
            }
            .card(radius: Theme.rLg)
        }
        .buttonStyle(.press)
        .padding(.horizontal, 20)
        .accessibilityIdentifier("todayFree")
    }

    @ViewBuilder
    func nextUp(_ full: TripFull) -> some View {
        // The featured plan above isn't listed twice.
        let featured = finished(full) ? nil : full.nextTimed()?.id
        let next = Array(full.upcoming(limit: 4).filter { $0.id != featured }.prefix(3))
        if next.isEmpty, featured == nil, !full.isFreeDay(), (full.trip.endDate ?? full.trip.startDate ?? "9999") >= Fmt.today() {
            // Nothing coming up on a trip that isn't over: keep the way to the bookings in sight.
            Button { go(.bookings) } label: {
                HStack(spacing: 14) {
                    Image(systemName: "ticket.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.blue)
                        .frame(width: 44, height: 44).background(Theme.blue.opacity(0.12), in: .rect(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.canEdit ? "Add booking" : "View bookings").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                        Text("Plan › Bookings").font(Theme.small).foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                }
                .card(radius: Theme.rLg)
            }
            .buttonStyle(.press)
            .padding(.horizontal, 20)
            .accessibilityIdentifier("todayBookings")
        }
        if !next.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Next up", action: "All bookings") { go(.bookings) }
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
                Button { go(.checklist) } label: {
                    Tile(symbol: "checklist", color: Theme.blue, value: "\(full.tasks.filter { $0.list == .todo && $0.counts && !$0.done }.count)", label: String(localized: "To-dos left"))
                }
                Button { go(.budget) } label: {
                    Tile(symbol: "creditcard.circle.fill", color: Theme.green,
                         value: Fmt.wholeMoney(budget?.totalSpent ?? 0, budget?.currency ?? full.trip.currency), label: String(localized: "Spent so far"))
                }
                Button { go(.docs) } label: {
                    Tile(symbol: warnings > 0 ? "exclamationmark.triangle.fill" : "checkmark.shield.fill", color: warnings > 0 ? Theme.orange : Theme.green,
                         value: warnings > 0 ? "\(warnings)" : String(localized: "All set"), label: warnings > 0 ? String(localized: "Document alerts") : String(localized: "Documents"))
                }
                Button { go(.packing) } label: {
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
    var people: [Person]
    init(names: [String]) { people = names.enumerated().map { Person(id: -1 - $0.offset, name: $0.element) } }
    init(members: [Member]) { people = members.map { Person(id: $0.id, name: $0.name, picture: $0.picture) } }
    var body: some View {
        HStack(spacing: -10) {
            ForEach(Array(people.prefix(3).enumerated()), id: \.offset) { i, p in
                if p.picture != nil {
                    PersonAvatar(picture: p.picture, name: p.name, size: 36)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                } else {
                    Text(String(p.name.prefix(1)).uppercased())
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Covers.gradient(seed: i + p.name.count), in: .circle)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                }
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

/// QA F-67: why notifications, before iOS asks. Shown once, after the first trip is made or joined.
struct NotifyOffer: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "bell.badge").foregroundStyle(Theme.blue).font(.system(size: 17, weight: .semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Get flight changes and reminders?").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text("We'll tell you when a flight changes, when someone edits the trip and what's on each travel day.")
                        .font(.system(size: 13)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Button { PushCenter.shared.declineOffer() } label: {
                    Text("Not now").font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.glass)
                .tint(Theme.ink)
                .accessibilityIdentifier("notifyNotNow")
                Button { Task { await PushCenter.shared.acceptOffer() } } label: {
                    Text("Yes").font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.blue)
                .accessibilityIdentifier("notifyYes")
            }
        }
        .card(radius: Theme.rLg)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notifyOffer")
    }
}
