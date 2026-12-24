import SwiftUI
import TravelKit

/// Pages the AI tab pushes.
enum AIPage: Hashable { case goals, checklist, search(ConciergeRequest) }

/// The AI tab (travel#145): what the AI can do for this trip. Opening it sends nothing: each row asks for what it needs
/// when it is tapped, and nothing is saved before it is reviewed.
struct AIHubView: View {
    @Environment(TripModel.self) private var model
    @Binding var path: [AIPage]
    var ask: () -> Void
    var openPacking: () -> Void
    @State private var wardrobe = false
    @State private var forecast = false
    @State private var asking = false
    @State private var searchOn = ConciergeSearchSwitch.on

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero
                if searchOn { ConciergeExplore(path: $path) }
                Text("What do you need?").font(.system(size: 21, weight: .semibold)).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader).padding(.top, 8)
                VStack(spacing: 0) {
                    row("Find places", "Set a goal for this trip", "mappin.and.ellipse", AITheme.accent, id: "aiPlaces") { path = [.goals] }
                    divider
                    row("Plan outfits", "Wardrobe · Weather and plans", "tshirt", AITheme.wardrobe, id: "aiOutfits") { wardrobe = true }
                    if model.canEdit {
                        divider
                        row("Suggest a checklist", "Review to-dos before adding", "checklist", Theme.green, id: "aiChecklist") { checklist() }
                    }
                    divider
                    row("Check the forecast", "Weather for your trip", "cloud.sun", AITheme.accent, id: "aiForecast") { forecast = true }
                }
                .background(.white, in: .rect(cornerRadius: 22))
                Text("You review changes before they're saved.").font(.system(size: 14)).foregroundStyle(Theme.muted)
                    .padding(.horizontal, 4)
            }
            .padding(16)
        }
        .screenBackground()
        .navigationTitle("Trip tools")
        .task {
            _ = try? await model.service.me()
            searchOn = ConciergeSearchSwitch.on
        }
        .navigationDestination(for: AIPage.self) { page in
            switch page {
            case .goals: ConciergeView()
            case .search(let request): ConciergeSearchView(request: request)
            case .checklist: ChecklistView(list: .todo, review: true).navigationTitle("Checklist").navigationBarTitleDisplayMode(.inline)
            }
        }
        .sheet(isPresented: $wardrobe) { WardrobeView(trip: model, openPacking: openPacking) }
        .sheet(isPresented: $forecast) { ForecastView(openPacking: { forecast = false; openPacking() }).environment(model) }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("AI Concierge", systemImage: "sparkles").font(.system(size: 21, weight: .semibold))
            Text(model.trip?.title ?? "").font(.system(size: 14)).opacity(0.85)
            Button(action: ask) {
                HStack(spacing: 8) {
                    Text("Ask about this trip").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up").font(.system(size: 16, weight: .semibold)).foregroundStyle(AITheme.accent)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 18).padding(.vertical, 8)
                .frame(minHeight: 52)
                .background(.white, in: .capsule)
            }
            .buttonStyle(.press)
            .accessibilityIdentifier("aiAsk")
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AITheme.hero, in: .rect(cornerRadius: 22))
    }

    private var divider: some View { Divider().padding(.leading, 74) }

    private func row(_ title: LocalizedStringKey, _ text: LocalizedStringKey, _ symbol: String, _ color: Color, id: String, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).foregroundStyle(color)
                    .frame(width: 44, height: 44).background(color.opacity(0.12), in: .rect(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(text).font(.system(size: 14)).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minHeight: 72)
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier(id)
    }

    /// The checklist's own review: suggestions wait there until accepted. Asked for only when none are waiting already.
    private func checklist() {
        guard !asking else { return }
        asking = true
        Task {
            defer { asking = false }
            guard await AIConsentPrompt.ensure(model.service) else { return }
            path = [.checklist]
            if !(model.full?.tasks ?? []).contains(where: { $0.list == .todo && $0.isSuggestion }) { await model.suggestTasks() }
        }
    }
}
