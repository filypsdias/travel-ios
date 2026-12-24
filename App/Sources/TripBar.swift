import SwiftUI
import TravelKit

/// The colours of the trip bar and the AI tab (travel#145). The app is light only.
enum AITheme {
    static let accent = Color(hex: 0x005ABF)
    static let hero = Color(hex: 0x104CBC)
    static let wardrobe = Color(hex: 0x6041BD)
}

/// The trip's bar: five equal slots with AI, in a circle, in the middle. The TabView above keeps each tab's place and
/// stack; its own bar is hidden because it can't draw the circle.
struct TripBar: View {
    @Binding var tab: TripTab
    var narrow: Bool

    var body: some View {
        HStack(spacing: 0) {
            slot(.today, String(localized: "tab.today", defaultValue: "Today", comment: "Trip tab bar"), "sun.max.fill", id: "today")
            slot(.plan, String(localized: "tab.plan", defaultValue: "Plan", comment: "Trip tab bar: the days and the bookings"), "map.fill", id: "plan")
            ai
            slot(.money, String(localized: "tab.money", defaultValue: "Money", comment: "Trip tab bar: the budget and expenses"), "banknote.fill", id: "money")
            slot(.lists, String(localized: "tab.lists", defaultValue: "Lists", comment: "Trip tab bar: checklist, packing and shopping"), "checklist", id: "lists")
        }
        .padding(.horizontal, narrow ? 2 : 6)
        .frame(height: 68)
        .background(.white, in: .capsule)
        .overlay(Capsule().strokeBorder(Theme.line))
        .shadow(color: .black.opacity(0.08), radius: 10, y: 3)
        .padding(.horizontal, narrow ? 8 : 15)
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private func slot(_ value: TripTab, _ title: String, _ symbol: String, id: String) -> some View {
        let on = tab == value
        return Button { tab = value } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 20)).frame(height: 24).accessibilityHidden(true)
                Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(on ? AITheme.accent : Theme.ink)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(on ? Theme.soft : .clear, in: .capsule)
            .frame(height: 68)
            .contentShape(.rect)
        }
        .buttonStyle(BarPress())
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("tripTab-\(id)")
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }

    private var ai: some View {
        let on = tab == .ai
        let name = String(localized: "AI Concierge")
        return Button { tab = .ai } label: {
            VStack(spacing: 1) {
                Image(systemName: "sparkles").font(.system(size: 20)).accessibilityHidden(true)
                Text(String(localized: "tab.ai", defaultValue: "AI", comment: "Trip tab bar: the middle tab, the AI Concierge. Very short."))
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(on ? .white : AITheme.accent)
            .frame(width: 56, height: 56)
            .background(on ? AITheme.accent : .white, in: .circle)
            .overlay(Circle().strokeBorder(AITheme.accent, lineWidth: 2))
            .frame(maxWidth: .infinity)
            .frame(height: 68)
            .contentShape(.rect)
        }
        .buttonStyle(BarPress())
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("tripTab-ai")
        .accessibilityShowsLargeContentViewer { Label(name, systemImage: "sparkles") }
    }
}

/// Press feedback without a haptic of its own: changing tab already gives the selection one.
private struct BarPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Trip (people, documents, photos, notes, settings), at the top of every tab.
private struct TripButton: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    var narrow: Bool
    var open: () -> Void

    var body: some View {
        let title = String(localized: "tab.trip", defaultValue: "Trip", comment: "Trip tab bar: people, documents, photos, notes, settings")
        let warnings = model.full?.warningCount ?? 0
        let small = narrow || type.isAccessibilitySize
        return Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: "suitcase.rolling.fill").font(.system(size: 17, weight: .semibold))
                if !small { Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7) }
                if warnings > 0 {
                    Text(verbatim: "\(warnings)").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                        .frame(minWidth: 20, minHeight: 20).background(Theme.red, in: .capsule)
                }
            }
            .foregroundStyle(AITheme.accent)
            .padding(.horizontal, 10)
            .frame(minWidth: small ? 48 : 127, minHeight: 48)
            .background(.white, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.press)
        .accessibilityLabel(warnings > 0 ? "\(title), \(String(localized: "\(warnings) to check"))" : title)
        .accessibilityIdentifier("tripButton")
    }
}

/// Opens Trip from a tab's first screen. TripView sets it for the tabs; `tripToolbar` draws it.
struct TripBarItem: Sendable {
    var narrow: Bool
    var open: @MainActor @Sendable () -> Void
}
private struct TripBarItemKey: EnvironmentKey { static let defaultValue: TripBarItem? = nil }
extension EnvironmentValues {
    var tripBarItem: TripBarItem? {
        get { self[TripBarItemKey.self] }
        set { self[TripBarItemKey.self] = newValue }
    }
}

/// A tab's top corner. Trip and the screen's own (+) are declared here together, in this order: added by two separate
/// toolbars, Trip came out to the right of the (+).
private struct TripToolbar<Add: View>: ViewModifier {
    @Environment(\.tripBarItem) private var trip
    var hasAdd: Bool
    @ViewBuilder var add: Add

    func body(content: Content) -> some View {
        content.toolbar {
            if let trip {
                ToolbarItem(placement: .topBarTrailing) { TripButton(narrow: trip.narrow, open: trip.open) }
                    .sharedBackgroundVisibility(.hidden)
            }
            if hasAdd { ToolbarItem(placement: .topBarTrailing) { add } }
        }
    }
}

extension View {
    /// Trip alone, on the tabs without a (+).
    func tripToolbar() -> some View { modifier(TripToolbar(hasAdd: false) { EmptyView() }) }
    /// Trip, then the (+), which is always the rightmost. `when` is false for people who can't add here.
    func tripToolbar(when: Bool = true, id: String, add: @escaping () -> Void) -> some View {
        modifier(TripToolbar(hasAdd: when) {
            Button(action: add) { Image(systemName: "plus") }.accessibilityIdentifier(id)
        })
    }
}
