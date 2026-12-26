import SwiftUI
import TravelKit

/// Trips list as a travel wallet: each trip is a pass in a stitched pocket, the next one at the front.
/// Tapping a pass pulls it out as a boarding pass; Open trip opens the full trip.
struct HomeView: View {
    var service: any TravelService
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var wallet
    @State private var trips: [TripSummary] = []
    @State private var loaded = false
    @State private var error: String?
    @State private var open: TripSummary?
    @State private var pulled: TripSummary?
    @State private var sharing: TripSummary?
    @State private var codeVersion = 0
    @State private var newTrip = false
    @State private var finding = false
    /// The planner opens with last time's chat only from a finished-draft notification; the + starts a new one.
    @State private var resumePlanner = false
    @State private var manualTrip = false
    /// The + asks how to start. What was picked opens once that sheet is gone.
    @State private var choosing = false
    @State private var chosen: StartChoice?
    /// The drawer behind the profile picture.
    @State private var menu = false
    @State private var account = false
    @State private var profile = false
    @State private var invites: [PendingInvite] = []
    /// Trips I follow without being on them.
    @State private var followed: [SharedTrip] = []
    @State private var following: SharedTrip?
    /// A trip just created that the list doesn't show yet.
    @State private var notShown: Int?
    @State private var joining = false
    @State private var linkCode = ""
    @State private var answering: PendingInvite?
    @State private var inbox: InboxSheet?
    /// Where a notification's Open in trip lands in the trip it opens.
    @State private var openAt: TripDestination?
    /// Pushed from the two rows under the wallet. Their state stays here, so coming back restores it.
    @State private var route: HomeRoute?
    @State private var planner: PlannerModel?
    @State private var plannerText = ""
    /// The pushed chat made its trip, so the next tap starts a new one (cleared then, not while it slides away).
    @State private var plannerDone = false
    @State private var explore: ExploreModel?
    @Environment(\.scenePhase) private var phase
    @State private var away = false

    var ordered: [TripSummary] { Wallet.order(trips) }
    var motion: Animation { reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.5, dampingFraction: 0.84) }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Theme.paper.ignoresSafeArea()
                WalletSky(height: pulled == nil ? 300 : 240)
                if let pulled, let current = trips.first(where: { $0.id == pulled.id }) {
                    BoardingPassScreen(trip: current, ordered: ordered, service: service, ns: wallet, matched: !reduceMotion, codeVersion: codeVersion,
                                       back: { put() }, open: { open = current }, share: { sharing = current },
                                       switchTo: { t in withAnimation(motion) { self.pulled = t } })
                        .transition(.opacity)
                        .zIndex(1)
                } else {
                    list.transition(.opacity)
                }
            }
            .accessibilityHidden(menu)
            .overlay {
                if menu {
                    AccountDrawer(service: service, close: { withAnimation(motion) { menu = false } }) { pick($0) }
                        .transition(.opacity)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $route) { r in
                switch r {
                case .plan(let model):
                    PlannerView(service: service, model: model, draftText: $plannerText) { id in
                        plannerDone = true
                        opened(id, created: true)
                    }
                case .explore(let model):
                    ExploreView(model: model)
                }
            }
            .task { await load() }
            // UX 09C: a tapped invite link opens the preview; joining still takes its own tap.
            .onChange(of: app.pendingJoin, initial: true) { _, code in
                guard let code else { return }
                app.pendingJoin = nil
                route = nil
                open = nil; pulled = nil; menu = false
                linkCode = code
                joining = true
            }
            // Back from another app, where a post may have been shared to a trip.
            .onChange(of: phase) { _, now in
                if now == .background { away = true } else if now == .active, away { away = false; Task { await load() } }
            }
            // Invites sent to this address only show once it is confirmed.
            .onChange(of: app.emailConfirmed) { if app.emailConfirmed { Task { await load() } } }
            // A tapped notification: its trip, the invites waiting here, or a finished trip draft.
            .onChange(of: PushCenter.shared.route, initial: true) { _, route in
                guard let route else { return }
                PushCenter.shared.route = nil
                menu = false
                self.route = nil
                switch route {
                case .trip(let id):
                    if open?.id == id { return }
                    open = nil
                    opened(id, ask: false)
                case .invites:
                    open = nil
                    Task {
                        await load()
                        if invites.count == 1 { answering = invites.first }
                    }
                case .planner:
                    open = nil
                    resumePlanner = true
                    newTrip = true
                case .inbox(let id):
                    // Its details, over the trips list: close a trip that's open first.
                    let wait = open != nil || pulled != nil
                    open = nil; pulled = nil
                    Task {
                        if wait { try? await Task.sleep(for: .milliseconds(550)) }
                        inbox = InboxSheet(detail: id)
                    }
                case .made(let id, let section):
                    let wait = open != nil
                    open = nil; pulled = nil
                    Task {
                        if wait { try? await Task.sleep(for: .milliseconds(550)) }
                        openAt = TripDestination(section: section)
                        opened(id)
                    }
                }
            }
            .fullScreenCover(isPresented: $newTrip, onDismiss: { resumePlanner = false }) {
                PlannerView(service: service, resume: resumePlanner) { id in opened(id, created: true) }
            }
            .sheet(isPresented: $manualTrip) {
                NewTripView(service: service) { id in opened(id, created: true) }
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $account, onDismiss: { app.rebuildForLanguage() }) { AccountView(service: service) }
            .sheet(isPresented: $profile) { ProfileView(service: service) }
            .sheet(item: $inbox, onDismiss: { Task { await loadUnread() } }) { sheet in
                InboxView(service: service, start: sheet.detail) { trip, section in
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        openAt = TripDestination(section: section)
                        opened(trip, ask: false)
                    }
                }
            }
            .sheet(isPresented: $joining, onDismiss: { linkCode = "" }) { JoinView(service: service, initialCode: linkCode) { id in opened(id) } }
            .sheet(isPresented: $finding) {
                // Reads `trips` live, so a refresh behind the sheet never leaves old results. Picking one pulls its pass out, like a tap in the wallet.
                FindTripSheet(trips: ordered) { t in finding = false; withAnimation(motion) { pulled = t } }
            }
            .sheet(isPresented: $choosing, onDismiss: {
                if let c = chosen { chosen = nil; start(c) }
            }) {
                NewTripChooser { chosen = $0; choosing = false }.presentationDetents([.medium, .large])
            }
            .sheet(item: $answering) { i in
                InviteSheet(invite: i, service: service) { id in
                    withAnimation(Theme.spring) { invites.removeAll { $0.id == i.id } }
                    if let id { opened(id) }
                }
            }
            .sheet(item: $following) { t in SharedTripView(trip: t, service: service) { Task { await load() } } }
            .sheet(item: $sharing, onDismiss: { codeVersion += 1 }) { t in
                PassShareSheet(model: TripModel(id: t.id, service: service), done: { sharing = nil },
                               left: { sharing = nil; pulled = nil; Task { await load() } })
            }
            .fullScreenCover(isPresented: Bindable(app).replayIntro) {
                OnboardingView(signedIn: true) { Task { try? await Task.sleep(nanoseconds: 450_000_000); newTrip = true } }
            }
            // No zoom out of the pass: it comes with a swipe down that closes the trip, where people pull to refresh it.
            // Captured here so the body reads openAt: read only inside the cover, it came through stale (nil, so Today).
            .fullScreenCover(item: $open) { [openAt] trip in
                TripView(model: TripModel(id: trip.id, service: service), summary: trip, start: openAt) { open = nil; pulled = nil; self.openAt = nil; Task { await load() } }
            }
        }
    }

    var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                OfflineBanner(service: service).frame(maxWidth: .infinity).padding(.top, 12)
                VerifyBanner(service: service)
                ErrorBanner(message: $error)
                if let id = notShown {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Your trip was created, but the list didn't update.").font(Theme.body).foregroundStyle(Theme.ink)
                        Button("Refresh trips") { opened(id, ask: false, created: true) }
                            .buttonStyle(.glassProminent).tint(Theme.blue)
                            .accessibilityIdentifier("refreshTrips")
                    }
                    .card(radius: Theme.rLg)
                    .padding(.top, 12)
                }

                if Wallet.happening(ordered).count > 1 { overlapChoice.padding(.top, 20) }

                if !invites.isEmpty {
                    Text("Shared with you").textCase(.uppercase)
                        .font(.system(size: 12.5, weight: .semibold)).tracking(0.7).foregroundStyle(Theme.muted)
                        .padding(.leading, 4).padding(.top, 18).padding(.bottom, 9)
                    VStack(spacing: 9) {
                        ForEach(invites) { i in
                            InviteCard(invite: i) { answering = i }
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                }

                Group {
                    if !loaded {
                        RoundedRectangle(cornerRadius: 30).fill(Theme.ink.opacity(0.85)).frame(height: 300)
                            .redacted(reason: .placeholder)
                    } else if ordered.isEmpty {
                        VStack(spacing: 0) {
                            newTripRows.padding(.bottom, 14)
                            VStack(alignment: .leading, spacing: 9) {
                                Text("Where to next?").font(.system(size: 22, weight: .heavy)).foregroundStyle(Theme.ink)
                                    .accessibilityAddTraits(.isHeader)
                                Text("Start a trip or join someone you know.").font(Theme.small).foregroundStyle(Theme.muted)
                                StartChoices(pick: start)
                            }
                            .padding(16)
                            .background(Theme.paper, in: .rect(cornerRadius: 24))
                            .padding(.horizontal, 6)
                            .padding(.bottom, 12)
                            WalletPocket(next: nil, trips: [])
                        }
                    } else {
                        WalletStack(passes: ordered, trips: trips, service: service, ns: wallet, matched: !reduceMotion) { t in
                            withAnimation(motion) { pulled = t }
                        }
                    }
                }
                .padding(.top, 26)

                if ordered.count >= Wallet.searchFrom {
                    Button { finding = true } label: {
                        Label("Find a trip", systemImage: "magnifyingglass").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(.white, in: .capsule)
                    }
                    .buttonStyle(.press)
                    .padding(.top, 22)
                    .accessibilityIdentifier("findTrip")
                }

                if loaded && !ordered.isEmpty {
                    Text("Tap a pass to pull it out").font(.system(size: 12)).foregroundStyle(Wallet.label)
                        .frame(maxWidth: .infinity).padding(.top, 14)
                }
                if loaded && !ordered.isEmpty { newTripRows.padding(.top, 18) }

                if !followed.isEmpty {
                    Text("Shared with you").textCase(.uppercase)
                        .font(.system(size: 12.5, weight: .semibold)).tracking(0.7).foregroundStyle(Theme.muted)
                        .padding(.leading, 4).padding(.top, 28).padding(.bottom, 9)
                    VStack(spacing: 9) {
                        ForEach(followed) { t in SharedTripCard(trip: t) { following = t } }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .refreshable { await load() }
    }

    /// Explore flights and Plan a trip with AI, right by the wallet.
    var newTripRows: some View {
        VStack(spacing: 0) {
            newTripRow("airplane", "Explore flights", "Even without dates or a destination", Theme.blue, "homeExplore") {
                let model = explore ?? ExploreModel(service: service)
                explore = model
                route = .explore(model)
            }
            Divider().padding(.leading, 74)
            newTripRow("bubble.left", "Plan a trip with AI", "Start a conversation", Color(hex: 0x6041BD), "homePlan") {
                let kept = plannerDone ? nil : planner
                let model = kept ?? PlannerModel(service: service)
                if kept == nil { planner = model; plannerText = ""; plannerDone = false }
                route = .plan(model)
            }
        }
        .background(.white, in: .rect(cornerRadius: 22))
    }

    func newTripRow(_ symbol: String, _ title: LocalizedStringKey, _ hint: LocalizedStringKey, _ tint: Color, _ id: String, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(tint)
                    .frame(width: 44, height: 44).background(tint.opacity(0.12), in: .rect(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(hint).font(.subheadline).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(minHeight: 74)
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier(id)
    }

    /// Two or more trips on today's date: each with its dates and whose it is, so the wrong itinerary isn't opened by habit.
    var overlapChoice: some View {
        let today = Wallet.happening(ordered)
        return VStack(alignment: .leading, spacing: 9) {
            Text("\(today.count) trips today").font(Theme.title).foregroundStyle(Theme.ink)
            Text("Choose the itinerary you need.").font(Theme.small).foregroundStyle(Theme.muted)
            ForEach(today) { t in
                Button { withAnimation(motion) { pulled = t } } label: { TripChoiceRow(trip: t) }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("today-\(t.id)")
            }
        }
        .padding(16)
        .background(Theme.soft, in: .rect(cornerRadius: 24))
    }

    var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Button { withAnimation(motion) { menu = true } } label: {
                Group {
                    if let picture = app.userPicture, picture.kind != "initials" {
                        PersonAvatar(picture: picture, name: app.userName, size: 36)
                    } else if app.userName.isEmpty { Image(systemName: "person.fill").font(.system(size: 17, weight: .semibold)) }
                    else { Text(Wallet.initials(app.userName)).font(.system(size: 17, weight: .bold)) }
                }
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .glassEffect(.regular.tint(.white.opacity(0.2)).interactive(), in: .rect(cornerRadius: 11))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.press)
            .accessibilityLabel("Account")
            .accessibilityIdentifier("accountMenu")

            VStack(alignment: .leading, spacing: 0) {
                Text(Wallet.greeting(app.userName)).font(.system(size: 13, weight: .medium)).opacity(0.85)
                    .accessibilityIdentifier("greeting")
                Text("Your trips").font(.system(size: 24, weight: .heavy)).tracking(-0.5).lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
            }
            .foregroundStyle(.white)
            Spacer(minLength: 6)

            Button { inbox = InboxSheet() } label: {
                Image(systemName: "bell.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .glassEffect(.regular.tint(.white.opacity(0.2)).interactive(), in: .circle)
                    .overlay(alignment: .topTrailing) {
                        if PushCenter.shared.unread > 0 {
                            Text(PushCenter.shared.unread > 99 ? "99+" : "\(PushCenter.shared.unread)")
                                .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                                .background(Theme.red, in: .capsule)
                                .offset(x: 5, y: -4)
                        }
                    }
            }
            .buttonStyle(.press)
            .accessibilityLabel("Notifications")
            .accessibilityValue(PushCenter.shared.unread > 0 ? Text("\(PushCenter.shared.unread) unread") : Text(""))
            .accessibilityIdentifier("openInbox")

            Button { joining = true } label: {
                Label("Join", systemImage: "key.horizontal").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 13).frame(height: 38)
                    .glassEffect(.regular.tint(.white.opacity(0.2)).interactive(), in: .capsule)
            }
            .buttonStyle(.press)
            .accessibilityLabel("Join with code").accessibilityIdentifier("joinTrip")

            Button { choosing = true } label: {
                Image(systemName: "plus").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.blue)
                    .frame(width: 38, height: 38)
                    .background(.white, in: .circle)
            }
            .buttonStyle(.press)
            .accessibilityLabel("New trip").accessibilityIdentifier("newTrip")
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
    }

    /// The drawer slides away while what was picked opens over it.
    func pick(_ choice: AccountDrawer.Choice) {
        withAnimation(motion) { menu = false }
        switch choice {
        case .profile: profile = true
        case .settings: account = true
        case .intro: app.replayIntro = true
        case .start(let c): start(c)
        case .signOut: Task { await app.signOut() }
        }
    }

    func start(_ choice: StartChoice) {
        switch choice {
        case .manual: manualTrip = true
        case .ai: newTrip = true
        case .join: joining = true
        }
    }

    /// Put the pulled-out pass back in the wallet.
    func put() { withAnimation(motion) { pulled = nil } }

    /// A trip was just made or joined: refresh, then open it once the planner has slid away.
    /// The first time, that's when the app asks to send trip notifications.
    /// `created`: the server already made this trip, so if the list can't show it yet, offer a refresh, never a second create.
    func opened(_ id: Int, ask: Bool = true, created: Bool = false) {
        Task {
            await load()
            try? await Task.sleep(nanoseconds: 600_000_000)
            if let t = trips.first(where: { $0.id == id }) { open = t; notShown = nil }
            else if created { withAnimation { notShown = id } }
            if ask { await PushCenter.shared.askAfterFirstTrip() }
        }
    }

    /// The bell's count; a failure keeps the last one.
    func loadUnread() async {
        if let n = try? await service.inbox().unread { PushCenter.shared.unread = n }
    }

    func load() async {
        do {
            let t = try await service.trips()
            // Invites are extra: a failure here shouldn't hide the trips.
            let inv = (try? await service.pendingInvites()) ?? invites
            let shared = await service.sharedTrips()
            withAnimation(Theme.spring) { trips = t; invites = inv; followed = shared; loaded = true }
            await loadUnread()
            if let p = try? await service.profile() { app.userPicture = p.user.picture }
        } catch {
            loaded = true
            if let e = error as? APIError, e.isSignedOut { await app.signOut(); return }
            withAnimation { self.error = error.localizedDescription }
        }
    }
}

enum StartChoice { case manual, ai, join }
/// Carries the page's state: read from Home's own when the page opens, one made in the same tap was still missing
/// and the page came up blank.
enum HomeRoute: Hashable {
    case plan(PlannerModel), explore(ExploreModel)

    private var id: ObjectIdentifier {
        switch self {
        case .plan(let m): ObjectIdentifier(m)
        case .explore(let m): ObjectIdentifier(m)
        }
    }
    static func == (a: HomeRoute, b: HomeRoute) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// The three ways to start, side by side: own bookings, an AI draft, or someone else's code.
struct StartChoices: View {
    var pick: (StartChoice) -> Void

    var body: some View {
        VStack(spacing: 9) {
            row(.manual, "Add manually", "Use my bookings", "calendar.badge.plus", "chooseManual")
            row(.ai, "Plan with AI", "Build a draft with AI", "sparkles", "chooseAI")
            row(.join, "Join with a code", "Use an invite code", "key.horizontal", "chooseJoin")
        }
    }

    func row(_ choice: StartChoice, _ title: LocalizedStringKey, _ text: LocalizedStringKey, _ symbol: String, _ id: String) -> some View {
        Button { pick(choice) } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.blue)
                    .frame(width: 44, height: 44).background(Theme.blue.opacity(0.12), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(text).font(Theme.small).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
            }
            .card(radius: Theme.rLg)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier(id)
    }
}

/// What the + opens.
struct NewTripChooser: View {
    var pick: (StartChoice) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    Text("How will you plan?").font(.system(size: 22, weight: .heavy)).foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Start with bookings or explore ideas.").font(Theme.small).foregroundStyle(Theme.muted)
                    StartChoices(pick: pick)
                }
                .padding(20)
            }
            .screenBackground()
            .navigationTitle("New trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

struct NewTripView: View {
    var service: any TravelService
    var created: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var destinations = ""
    @State private var selectedPlaces: [String] = []
    @State private var suggestions: [String] = []
    @State private var start = Date().addingTimeInterval(86400 * 30)
    @State private var end = Date().addingTimeInterval(86400 * 37)
    @State private var travelers = 2
    /// The children among them, so packing and prices fit the family. At least one adult travels.
    @State private var ages: [Int?] = []
    /// QA F-18: the trip currency is asked for, starting from the phone's region.
    @State private var currency = Fmt.regionCurrency
    @State private var error: String?
    @State private var busy = false
    /// One key for this form: trying again after a lost answer returns the same trip.
    @State private var once = UUID().uuidString

    private var query: String { destinations.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var places: [String] {
        var seen = Set<String>()
        return (selectedPlaces + query.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    private var tripTitle: String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? places.joined(separator: " → ") : name
    }

    private func addPlace(_ value: String) {
        let additions = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        for name in additions where !name.isEmpty {
            if !selectedPlaces.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) { selectedPlaces.append(name) }
        }
        destinations = ""
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $title).accessibilityIdentifier("tripName")
                    TextField("Destinations", text: $destinations)
                        .onSubmit { addPlace(query) }
                        .accessibilityIdentifier("tripDestinations")
                    if !query.isEmpty {
                        Button("Add") { addPlace(query) }.buttonStyle(.borderless)
                    }
                    ForEach(suggestions, id: \.self) { name in
                        Button { addPlace(name) } label: { Label(name, systemImage: "mappin") }
                    }
                    if !selectedPlaces.isEmpty {
                        ScrollView(.horizontal) {
                            HStack {
                                ForEach(selectedPlaces, id: \.self) { place in
                                    Button {
                                        selectedPlaces.removeAll { $0 == place }
                                    } label: { Label(place, systemImage: "xmark.circle") }
                                    .buttonStyle(.borderless)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(.thinMaterial, in: Capsule())
                                    .accessibilityHint(Text("Remove"))
                                }
                            }
                        }
                    }
                }
                Section("Dates") {
                    // QA F-70: a new id after each pick closes the calendar popover.
                    DatePicker("Leave", selection: $start, displayedComponents: .date).id("leave-\(Fmt.ymd(start))")
                    DatePicker("Return", selection: $end, in: start..., displayedComponents: .date).id("return-\(Fmt.ymd(end))")
                }
                // QA B3: the dates are trip days, read in the same zone Fmt.ymd writes them in, so no device saves the
                // day before.
                .environment(\.timeZone, Fmt.tz)
                Section {
                    Stepper("\(travelers) travellers", value: $travelers, in: 1...20).accessibilityIdentifier("travellersStepper")
                    if travelers > 1 { ChildrenAges(ages: $ages, most: travelers - 1, id: "trip") }
                } footer: { if !ages.isEmpty { Text("Children count as travellers above.") } }
                Section {
                    LabeledContent("Trip currency") { CurrencyPicker(selection: $currency) }
                } footer: { Text("Budget, expenses and shopping totals are in it. It can change until the first expense.") }
                if !tripTitle.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tripTitle).font(.headline)
                            if !places.isEmpty { Text(places.joined(separator: " · ")) }
                            Text(Fmt.range(Fmt.ymd(start), Fmt.ymd(end)))
                        }
                        .accessibilityIdentifier("newTripPreview")
                    }
                }
                if let error { Text(error).foregroundStyle(Theme.red) }
            }
            .onChange(of: travelers) { ages = Array(ages.prefix(travelers - 1)) }
            .onChange(of: start) {
                if end < start {
                    var calendar = Calendar(identifier: .gregorian)
                    calendar.timeZone = Fmt.tz
                    end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
                }
            }
            .task(id: query) { [query] in
                suggestions = []
                guard query.count >= 2, !query.contains(",") else { return }
                do {
                    try await Task.sleep(for: .milliseconds(250))
                    let results = try await service.searchDestinations(query)
                    guard !Task.isCancelled else { return }
                    suggestions = Array(results.filter { !selectedPlaces.contains($0) }.prefix(5))
                } catch {
                    // A typed destination remains usable without search results.
                }
            }
            .interactiveDismissDisabled(busy)
            .navigationTitle("New trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(error == nil ? "Create" : "Try again") {
                        Task {
                            busy = true; defer { busy = false }
                            do {
                                var trip: Fields = ["title": .string(tripTitle), "destinations": .text(places.joined(separator: ", ")),
                                                    "start_date": .string(Fmt.ymd(start)), "end_date": .string(Fmt.ymd(end)), "travelers": .number(Double(travelers)), "currency": .string(currency), "request_id": .string(once)]
                                if !ages.isEmpty { trip["children"] = .array(ages.compactMap { $0 }.map { .number(Double($0)) }) }
                                let id = try await service.createTrip(trip)
                                dismiss(); created(id)
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                    .disabled(tripTitle.isEmpty || busy || ages.contains(nil))
                }
            }
        }
    }
}
