import SwiftUI
import TravelKit

enum TripTab: Hashable { case today, days, bookings, docs, more }

/// One trip: a Liquid Glass tab bar (Today, Days, Bookings, Docs, All) that shrinks while scrolling,
/// with Ask AI floating above it. All doesn't switch pages: it opens the Everything sheet over the current tab.
struct TripView: View {
    @State private var model: TripModel
    var summary: TripSummary
    var close: () -> Void
    @State private var tab: TripTab = .today
    @State private var askOpen = false
    @State private var allOpen = false

    init(model: TripModel, summary: TripSummary, close: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.summary = summary
        self.close = close
    }

    var body: some View {
        Group {
            if model.full != nil {
                TabView(selection: Binding(get: { tab }, set: { if $0 == .more { allOpen = true } else { tab = $0 } })) {
                    Tab("Today", systemImage: "sun.max.fill", value: TripTab.today) {
                        NavigationStack { TodayView(tab: $tab, askOpen: $askOpen, close: close) }
                    }
                    Tab("Days", systemImage: "map.fill", value: TripTab.days) {
                        NavigationStack { DaysView() }
                    }
                    Tab("Bookings", systemImage: "ticket.fill", value: TripTab.bookings) {
                        NavigationStack { BookingsView() }
                    }
                    Tab("Docs", systemImage: "wallet.pass.fill", value: TripTab.docs) {
                        NavigationStack { DocsView() }
                    }
                    .badge(model.full?.warningCount ?? 0)
                    Tab("All", systemImage: "square.grid.2x2.fill", value: TripTab.more) {
                        NavigationStack { AllView(close: close, open: open) }
                    }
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
                .sensoryFeedback(.selection, trigger: allOpen)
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
        .sheet(isPresented: $allOpen) {
            NavigationStack { AllView(close: close, open: open) }
                .environment(model)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .task { await model.load(); await model.loadBudget() }
    }

    func open(_ t: TripTab) {
        allOpen = false
        tab = t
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
