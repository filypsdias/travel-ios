import SwiftUI
import TravelKit

/// The five tabs. Every tab is a real page; nothing in the tab bar opens a sheet.
enum TripTab: Hashable { case today, plan, ai, money, lists }
enum PlanPart: Hashable { case days, bookings }
enum ListPart: Hashable { case checklist, packing, shopping }

/// Places other screens link to. The old Days, Bookings and Docs tabs and the Everything sheet's tiles map here.
enum TripDestination { case days, bookings, budget, checklist, packing, shopping, docs, people, photos, notes, concierge }

/// One trip: the system's tab bar with Today, Plan, AI, Money and Lists.
/// Trip (people, documents, photos, notes and Trip settings) opens from the top of every tab.
struct TripView: View {
    @State private var model: TripModel
    var summary: TripSummary
    var close: () -> Void
    @State private var tab: TripTab = .today
    @State private var planPart: PlanPart = .days
    /// The day picked under Plan; kept here so Days and Bookings share it.
    @State private var planDay = ""
    @State private var listPart: ListPart = .checklist
    /// The shopping list picked in its filter; nil is all of them.
    @State private var shopList: Int?
    @State private var tripPath: [TripPage] = []
    @State private var aiPath: [AIPage] = []
    @State private var tripOpen = false
    @State private var askOpen = false
    @State private var narrow = false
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
                        page { TodayView(go: go, close: close).tripToolbar() }
                    }
                    Tab(String(localized: "tab.plan", defaultValue: "Plan", comment: "Trip tab bar: the days and the bookings"), systemImage: "map.fill", value: TripTab.plan) {
                        page { PlanView(part: $planPart, openChecklist: { go(.checklist) }, day: $planDay) }
                    }
                    Tab(String(localized: "tab.ai", defaultValue: "AI", comment: "Trip tab bar: the middle tab, the AI Concierge. Very short."), systemImage: "sparkles", value: TripTab.ai) {
                        NavigationStack(path: $aiPath) {
                            AIHubView(path: $aiPath, ask: ask, openPacking: { go(.packing) })
                                .tripToolbar()
                                .environment(\.tripBarItem, tripBarItem)
                        }
                        .tint(Theme.blue)
                    }
                    Tab(String(localized: "tab.money", defaultValue: "Money", comment: "Trip tab bar: the budget and expenses"), systemImage: "banknote.fill", value: TripTab.money) {
                        page { BudgetView(openShopping: { go(.shopping) }) }
                    }
                    Tab(String(localized: "tab.lists", defaultValue: "Lists", comment: "Trip tab bar: checklist, packing and shopping"), systemImage: "checklist", value: TripTab.lists) {
                        page { ListsView(part: $listPart, shopList: $shopList) }
                    }
                }
                .tint(AITheme.accent)
                .onGeometryChange(for: Bool.self) { $0.size.width < 360 } action: { narrow = $0 }
                .sensoryFeedback(.selection, trigger: tab)
            } else {
                loading
            }
        }
        .environment(model)
        // Over the tabs, so closing it comes back to the same tab, scroll position and focus.
        .fullScreenCover(isPresented: $tripOpen) {
            NavigationStack(path: $tripPath) {
                TripHomeView(path: $tripPath, close: { tripOpen = false; close() }, openConcierge: { go(.concierge) })
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close", systemImage: "xmark") { tripOpen = false }.accessibilityIdentifier("closeTripHome")
                        }
                    }
            }
            .environment(model)
        }
        .sheet(isPresented: $askOpen) {
            NavigationStack { AskView(openMoney: { askOpen = false; go(.budget) }, openPacking: { askOpen = false; go(.packing) }, compose: true) }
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
            // Land on the notification's place once the tabs exist; set before, the tab doesn't stick.
            if let start, model.full != nil {
                try? await Task.sleep(for: .milliseconds(150))
                go(start)
            }
            await model.loadBudget()
        }
    }

    /// A tab's first screen: its own stack, with Trip in the corner.
    private func page<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        NavigationStack { content().environment(\.tripBarItem, tripBarItem) }.tint(Theme.blue)
    }

    private var tripBarItem: TripBarItem { TripBarItem(narrow: narrow) { openTrip() } }

    private func openTrip() { tripPath = []; tripOpen = true }

    private func ask() {
        Task { if await AIConsentPrompt.ensure(model.service) { askOpen = true } }
    }

    func go(_ d: TripDestination) {
        tripOpen = false
        switch d {
        case .days: planPart = .days; tab = .plan
        case .bookings: planPart = .bookings; tab = .plan
        case .budget: tab = .money
        case .checklist: listPart = .checklist; tab = .lists
        case .packing: listPart = .packing; tab = .lists
        case .shopping: shopList = nil; listPart = .shopping; tab = .lists
        case .docs: tripPath = [.docs]; tripOpen = true
        case .people: tripPath = [.people]; tripOpen = true
        case .photos: tripPath = [.photos]; tripOpen = true
        case .notes: tripPath = [.notes]; tripOpen = true
        case .concierge: aiPath = [.goals]; tab = .ai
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
