import SwiftUI
import TravelKit

/// Trips list, Airbnb style: top category tabs, a search-style pill and big photo cards.
/// Opening a trip zooms the card into the full trip.
struct HomeView: View {
    var service: any TravelService
    @Environment(AppModel.self) private var app
    @Namespace private var zoom
    @State private var trips: [TripSummary] = []
    @State private var loaded = false
    @State private var error: String?
    @State private var filter: Filter = .upcoming
    @State private var open: TripSummary?
    @State private var newTrip = false
    @State private var manualTrip = false
    @State private var account = false
    @State private var invites: [PendingInvite] = []
    @State private var joining = false

    enum Filter: String, CaseIterable { case upcoming = "Upcoming", past = "Past", all = "All"
        var symbol: String { switch self { case .upcoming: "airplane.departure"; case .past: "clock.arrow.circlepath"; case .all: "square.grid.2x2.fill" } }
    }

    var shown: [TripSummary] {
        let t = Fmt.today()
        switch filter {
        case .upcoming: return trips.filter { ($0.endDate ?? $0.startDate ?? "9999") >= t }.sorted { ($0.startDate ?? "~") < ($1.startDate ?? "~") }
        case .past: return trips.filter { ($0.endDate ?? $0.startDate ?? "9999") < t }.sorted { ($0.startDate ?? "") > ($1.startDate ?? "") }
        case .all: return trips
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    searchPill
                    filterTabs
                    OfflineBanner(service: service).frame(maxWidth: .infinity)
                    ErrorBanner(message: $error)
                    ForEach(invites) { i in
                        InviteCard(invite: i) { Task { await accept(i) } } decline: { Task { await decline(i) } }
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if !loaded {
                        ForEach(0..<2, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: Theme.rLg).fill(Theme.line.opacity(0.6)).frame(height: 300)
                        }
                        .redacted(reason: .placeholder)
                    } else if shown.isEmpty {
                        EmptyState(symbol: "suitcase.rolling.fill", title: filter == .past ? "No past trips yet" : "No trips planned",
                                   text: "Tap + and tell the AI where you want to go, or add the trip yourself. Everyone you invite sees it here too.")
                    }
                    ForEach(shown) { trip in
                        Button { open = trip } label: { TripCard(trip: trip, service: service) }
                            .buttonStyle(.press)
                            .matchedTransitionSource(id: trip.id, in: zoom)
                            .accessibilityIdentifier("trip-\(trip.id)")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .screenBackground()
            .navigationTitle("Trips")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Text(app.userName.isEmpty ? "Signed in" : "Signed in as \(app.userName)")
                        if service.isDemo { Label("Demo trip — nothing is saved", systemImage: "theatermasks") }
                        Button("Replay the intro", systemImage: "play.circle") { app.replayIntro = true }
                        Button("Add a trip yourself", systemImage: "square.and.pencil") { manualTrip = true }
                        Button("Join a trip with a code", systemImage: "key.horizontal") { joining = true }
                        Button("Account and data", systemImage: "person.text.rectangle") { account = true }
                            .accessibilityIdentifier("openAccount")
                        Button(service.isDemo ? "Leave the demo" : "Sign out of this iPhone", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                            Task { await app.signOut() }
                        }
                    } label: { Image(systemName: "person.crop.circle") }
                    .accessibilityIdentifier("accountMenu")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { joining = true } label: { Image(systemName: "key.horizontal") }
                        .accessibilityLabel("Join with code").accessibilityIdentifier("joinTrip")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { newTrip = true } label: { Image(systemName: "plus") }
                        .accessibilityIdentifier("newTrip")
                }
            }
            .refreshable { await load() }
            .task { await load() }
            .fullScreenCover(isPresented: $newTrip) {
                PlannerView(service: service) { id in opened(id) }
            }
            .sheet(isPresented: $manualTrip) {
                NewTripView(service: service) { id in opened(id) }
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $account) { AccountView(service: service) }
            .sheet(isPresented: $joining) { JoinView(service: service) { id in opened(id) } }
            .fullScreenCover(isPresented: Bindable(app).replayIntro) {
                OnboardingView(signedIn: true) { Task { try? await Task.sleep(nanoseconds: 450_000_000); newTrip = true } }
            }
            .fullScreenCover(item: $open) { trip in
                TripView(model: TripModel(id: trip.id, service: service), summary: trip) { open = nil; Task { await load() } }
                    .navigationTransition(.zoom(sourceID: trip.id, in: zoom))
            }
        }
    }

    var searchPill: some View {
        Button { newTrip = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.blue)
                Text("Where do you want to go?").font(.system(size: 16, weight: .semibold))
            }
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity).frame(height: 56)
            .glassEffect(.regular.interactive(), in: .capsule)
            .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
        }
        .buttonStyle(.press)
        .padding(.top, 4)
        .accessibilityIdentifier("planTrip")
    }

    /// A trip was just made: refresh, then zoom into it once the planner has slid away.
    func opened(_ id: Int) {
        Task {
            await load()
            try? await Task.sleep(nanoseconds: 600_000_000)
            if let t = trips.first(where: { $0.id == id }) { open = t }
        }
    }

    var filterTabs: some View {
        HStack(spacing: 0) {
            ForEach(Filter.allCases, id: \.self) { f in
                Button { withAnimation(Theme.spring) { filter = f } } label: {
                    VStack(spacing: 6) {
                        Image(systemName: f.symbol).font(.system(size: 26))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(filter == f ? Theme.blue : Theme.muted)
                            .symbolEffect(.bounce, value: filter == f)
                            .frame(height: 34)
                        Text(f.rawValue).font(.system(size: 13, weight: filter == f ? .semibold : .regular))
                            .foregroundStyle(filter == f ? Theme.ink : Theme.muted)
                        Capsule().fill(filter == f ? Theme.ink : .clear).frame(width: 36, height: 2)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: filter)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1).offset(y: 1) }
    }

    func accept(_ i: PendingInvite) async {
        do { let r = try await service.acceptInvite(i.id); withAnimation { invites.removeAll { $0.id == i.id } }; opened(r.tripId) }
        catch { withAnimation { self.error = error.localizedDescription } }
    }
    func decline(_ i: PendingInvite) async {
        do { let left = try await service.declineInvite(i.id); withAnimation(Theme.spring) { invites = left } }
        catch { withAnimation { self.error = error.localizedDescription } }
    }

    func load() async {
        do {
            let t = try await service.trips()
            // Invites are extra: a failure here shouldn't hide the trips.
            let inv = (try? await service.pendingInvites()) ?? invites
            withAnimation(Theme.spring) { trips = t; invites = inv; loaded = true }
        } catch {
            loaded = true
            if let e = error as? APIError, e.isSignedOut { await app.signOut(); return }
            withAnimation { self.error = error.localizedDescription }
        }
    }
}

struct TripCard: View {
    var trip: TripSummary
    var service: any TravelService

    var countdown: String? {
        guard let d = Fmt.daysUntil(trip.startDate) else { return nil }
        if d > 1 { return "In \(d) days" }
        if d == 1 { return "Tomorrow" }
        if let e = Fmt.daysUntil(trip.endDate), e >= 0 { return "Happening now" }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CoverImage(title: trip.title, destinations: trip.destinations, cover: trip.cover, seed: trip.id, service: service)
                .frame(height: 240)
                .clipShape(.rect(cornerRadius: Theme.rLg))
                .overlay(alignment: .topLeading) {
                    if let countdown {
                        Text(countdown).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .glassEffect(.regular, in: .capsule)
                            .padding(12)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if let w = trip.docWarnings, w.bad + w.warn > 0 {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(w.bad > 0 ? Theme.red : Theme.orange)
                            .padding(10).glassEffect(.regular, in: .circle).padding(12)
                    }
                }
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(trip.title).font(Theme.title).foregroundStyle(Theme.ink)
                    Spacer()
                    if let r = trip.role, r != .owner { Badge(text: ShareCodes.label(r), color: Theme.muted) }
                }
                Text(trip.destinations ?? "").font(Theme.small).foregroundStyle(Theme.muted).lineLimit(1)
                Text("\(Fmt.range(trip.startDate, trip.endDate))\(trip.travelers.map { " · \($0) travellers" } ?? "")")
                    .font(Theme.small).foregroundStyle(Theme.ink)
            }
            .padding(.horizontal, 4)
        }
        .contentShape(.rect)
    }
}

struct NewTripView: View {
    var service: any TravelService
    var created: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var destinations = ""
    @State private var start = Date().addingTimeInterval(86400 * 30)
    @State private var end = Date().addingTimeInterval(86400 * 37)
    @State private var travelers = 2
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Trip name, e.g. Summer in Orlando", text: $title)
                    TextField("Destinations", text: $destinations)
                }
                Section("Dates") {
                    DatePicker("Leave", selection: $start, displayedComponents: .date)
                    DatePicker("Return", selection: $end, in: start..., displayedComponents: .date)
                }
                Section { Stepper("\(travelers) travellers", value: $travelers, in: 1...20) }
                if let error { Text(error).foregroundStyle(Theme.red) }
            }
            .navigationTitle("New trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        Task {
                            busy = true; defer { busy = false }
                            do {
                                let id = try await service.createTrip(["title": .string(title), "destinations": .text(destinations),
                                                                       "start_date": .string(Fmt.ymd(start)), "end_date": .string(Fmt.ymd(end)), "travelers": .number(Double(travelers))])
                                dismiss(); created(id)
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                }
            }
        }
    }
}
