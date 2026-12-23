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
    /// The day picked under Plan; kept here so Days and Bookings share it.
    @State private var planDay = ""
    @State private var listPart: ListPart = .checklist
    @State private var tripPath: [TripPage] = []
    @State private var askOpen = false
    @Environment(\.scenePhase) private var phase
    @State private var away = false

    /// Where to land, for a notification's Open in trip; nil is Today.
    var start: TripDestination?

    init(model: TripModel, summary: TripSummary, start: TripDestination? = nil, close: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.summary = summary
        self.start = start
        self.close = close
    }

    var body: some View {
        Group {
            if model.full != nil {
                TabView(selection: $tab) {
                    Tab(String(localized: "tab.today", defaultValue: "Today", comment: "Trip tab bar"), systemImage: "sun.max.fill", value: TripTab.today) {
                        NavigationStack { TodayView(go: go, askOpen: $askOpen, close: close).keepsTabBar() }
                    }
                    Tab(String(localized: "tab.plan", defaultValue: "Plan", comment: "Trip tab bar: the days and the bookings"), systemImage: "map.fill", value: TripTab.plan) {
                        NavigationStack { PlanView(part: $planPart, openChecklist: { go(.checklist) }, day: $planDay).keepsTabBar() }
                    }
                    Tab(String(localized: "tab.money", defaultValue: "Money", comment: "Trip tab bar: the budget and expenses"), systemImage: "banknote.fill", value: TripTab.money) {
                        NavigationStack { BudgetView(openShopping: { go(.shopping) }).keepsTabBar() }
                    }
                    Tab(String(localized: "tab.lists", defaultValue: "Lists", comment: "Trip tab bar: checklist, packing and shopping"), systemImage: "checklist", value: TripTab.lists) {
                        NavigationStack { ListsView(part: $listPart).keepsTabBar() }
                    }
                    Tab(String(localized: "tab.trip", defaultValue: "Trip", comment: "Trip tab bar: people, documents, photos, notes, settings"), systemImage: "suitcase.rolling.fill", value: TripTab.trip) {
                        NavigationStack(path: $tripPath) { TripHomeView(path: $tripPath, close: close).keepsTabBar() }
                    }
                    .badge(model.full?.warningCount ?? 0)
                }
                .tabBarMinimizeBehavior(.onScrollDown)
                .tabViewBottomAccessory {
                    Button { Task { if await AIConsentPrompt.ensure(model.service) { askOpen = true } } } label: {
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
            } else {
                loading
            }
        }
        .environment(model)
        .sheet(isPresented: $askOpen) {
            NavigationStack { AskView(openMoney: { askOpen = false; go(.budget) }, openPacking: { askOpen = false; go(.packing) }) }
                .environment(model)
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
        // Back from another app, where a post may have been shared to this trip.
        .onChange(of: phase) { _, now in
            if now == .background { away = true } else if now == .active, away { away = false; Task { await model.load() } }
        }
        // A plan started, or a pass went on this trip: what it unlocks shows right away.
        .onChange(of: PlanStore.shared.version) { Task { await model.load() } }
        .task {
            await model.load()
            // Land on the notification's place once the tab bar exists; set before, the tab doesn't stick.
            if let start, model.full != nil {
                try? await Task.sleep(for: .milliseconds(150))
                go(start)
            }
            await model.loadBudget()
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

extension View {
    /// Each tab's first screen asks for the tab bar. Minimised on scroll it may shrink, but on iOS 26 it could stay fully
    /// hidden after a full-screen viewer or a pushed page closed; asking again on every tab root brings it back.
    func keepsTabBar() -> some View { toolbarVisibility(.visible, for: .tabBar) }
}
