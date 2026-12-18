import SwiftUI
import TravelKit

/// The five tabs. Every tab is a real page; nothing in the tab bar opens a sheet.
enum TripTab: Hashable { case today, plan, money, lists, trip }
enum PlanPart: Hashable { case days, bookings }
enum ListPart: Hashable { case checklist, packing, shopping }

/// Places other screens link to. The old Days, Bookings and Docs tabs and the Everything sheet's tiles map here.
enum TripDestination { case days, bookings, budget, checklist, packing, shopping, docs, people, photos, notes, concierge }

/// One trip: a Liquid Glass tab bar (Today, Plan, Money, Lists, Trip) that shrinks while scrolling,
/// with Ask AI floating above it. Trip holds people, documents, photos, notes, the Concierge and Trip settings.
struct TripView: View {
    @State private var model: TripModel
    var summary: TripSummary
    var close: () -> Void
    @State private var tab: TripTab = .today
    @State private var planPart: PlanPart = .days
    @State private var listPart: ListPart = .checklist
    @State private var tripPath: [TripPage] = []
    @State private var askOpen = false
    @State private var landed = false

    /// Where to land, for a notification's Open in trip; nil is Today.
    var start: TripDestination?

    init(model: TripModel, summary: TripSummary, start: TripDestination? = nil, close: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.summary = summary
        self.start = start
        self.close = close
        // Land there from the first frame: a tab set later, while the trip is still loading, doesn't stick.
        var land = (TripTab.today, PlanPart.days, ListPart.checklist, [TripPage]())
        switch start {
        case .days: land.0 = .plan
        case .bookings: land.0 = .plan; land.1 = .bookings
        case .budget: land.0 = .money
        case .checklist: land.0 = .lists
        case .packing: land.0 = .lists; land.2 = .packing
        case .shopping: land.0 = .lists; land.2 = .shopping
        case .docs: land.0 = .trip; land.3 = [.docs]
        case .people: land.0 = .trip; land.3 = [.people]
        case .photos: land.0 = .trip; land.3 = [.photos]
        case .notes: land.0 = .trip; land.3 = [.notes]
        case .concierge: land.0 = .trip; land.3 = [.concierge]
        case nil: break
        }
        _tab = State(initialValue: land.0)
        _planPart = State(initialValue: land.1)
        _listPart = State(initialValue: land.2)
        _tripPath = State(initialValue: land.3)
    }

    var body: some View {
        Group {
            if model.full != nil {
                TabView(selection: $tab) {
                    Tab(String(localized: "tab.today", defaultValue: "Today", comment: "Trip tab bar"), systemImage: "sun.max.fill", value: TripTab.today) {
                        NavigationStack { TodayView(go: go, askOpen: $askOpen, close: close) }
                    }
                    Tab(String(localized: "tab.plan", defaultValue: "Plan", comment: "Trip tab bar: the days and the bookings"), systemImage: "map.fill", value: TripTab.plan) {
                        NavigationStack { PlanView(part: $planPart) }
                    }
                    Tab(String(localized: "tab.money", defaultValue: "Money", comment: "Trip tab bar: the budget and expenses"), systemImage: "banknote.fill", value: TripTab.money) {
                        NavigationStack { BudgetView() }
                    }
                    Tab(String(localized: "tab.lists", defaultValue: "Lists", comment: "Trip tab bar: checklist, packing and shopping"), systemImage: "checklist", value: TripTab.lists) {
                        NavigationStack { ListsView(part: $listPart) }
                    }
                    Tab(String(localized: "tab.trip", defaultValue: "Trip", comment: "Trip tab bar: people, documents, photos, notes, settings"), systemImage: "suitcase.rolling.fill", value: TripTab.trip) {
                        NavigationStack(path: $tripPath) { TripHomeView(path: $tripPath, close: close) }
                    }
                    .badge(model.full?.warningCount ?? 0)
                }
                .tabBarMinimizeBehavior(.onScrollDown)
                .tabViewBottomAccessory {
                    Button { askOpen = true } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles").symbolEffect(.pulse, options: .repeat(.periodic(delay: 3)))
                            Text("Ask about this trip").font(.system(size: 15, weight: .medium))
                            Spacer()
                        }
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 16)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("askAccessory")
                }
                .sensoryFeedback(.selection, trigger: tab)
                // The tab bar picks its first tab when it first appears; land on the notification's place after that.
                .task {
                    guard let start, !landed else { return }
                    landed = true
                    try? await Task.sleep(for: .milliseconds(80))
                    go(start)
                }
            } else {
                loading
            }
        }
        .environment(model)
        .sheet(isPresented: $askOpen) {
            NavigationStack { AskView() }
                .environment(model)
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
        .task {
            await model.load(); await model.loadBudget()
        }
    }

    func go(_ d: TripDestination) {
        switch d {
        case .days: planPart = .days; tab = .plan
        case .bookings: planPart = .bookings; tab = .plan
        case .budget: tab = .money
        case .checklist: listPart = .checklist; tab = .lists
        case .packing: listPart = .packing; tab = .lists
        case .shopping: listPart = .shopping; tab = .lists
        case .docs: tripPath = [.docs]; tab = .trip
        case .people: tripPath = [.people]; tab = .trip
        case .photos: tripPath = [.photos]; tab = .trip
        case .notes: tripPath = [.notes]; tab = .trip
        case .concierge: tripPath = [.concierge]; tab = .trip
        }
    }

    var loading: some View {
        VStack(spacing: 16) {
            CoverImage(title: summary.title, destinations: summary.destinations, cover: summary.cover, seed: summary.id, service: model.service)
                .frame(height: 320)
                .overlay(FlyingPlane(size: 28))
                .clipShape(.rect(cornerRadius: Theme.rXl))
            Text(summary.title).font(Theme.display()).foregroundStyle(Theme.ink)
            if let e = model.error {
                Text(e).font(Theme.small).foregroundStyle(Theme.red).multilineTextAlignment(.center)
                HStack {
                    Button("Close", action: close).buttonStyle(.glass)
                    Button("Try again") { Task { model.error = nil; await model.load() } }.buttonStyle(.glassProminent)
                }
            } else {
                ProgressView()
            }
            Spacer()
        }
        .padding(16)
        .screenBackground()
    }
}
