import SwiftUI
import TravelKit

/// The colours of the tab bar's selection and the AI tab (travel#145). The app is light only.
enum AITheme {
    static let accent = Color(hex: 0x005ABF)
    static let hero = Color(hex: 0x104CBC)
    static let wardrobe = Color(hex: 0x6041BD)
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
        // Icon only where the name would push the (+) off the bar; VoiceOver says it either way.
        return Button(action: open) {
            if narrow || type.isAccessibilitySize {
                Image(systemName: "suitcase.rolling.fill")
            } else {
                Label(title, systemImage: "suitcase.rolling.fill").labelStyle(.titleAndIcon)
            }
        }
        .badge(warnings)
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

/// A tab's top corner. Trip and the screen's own (+) are one group, in this order: added by two separate toolbars, Trip came
/// out to the right of the (+).
private struct TripToolbar<Add: View>: ViewModifier {
    @Environment(\.tripBarItem) private var trip
    var hasAdd: Bool
    @ViewBuilder var add: Add

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let trip { TripButton(narrow: trip.narrow, open: trip.open) }
                if hasAdd { add }
            }
        }
    }
}

extension View {
    /// Trip alone, on the tabs without a (+).
    func tripToolbar() -> some View { modifier(TripToolbar(hasAdd: false) { EmptyView() }) }
    /// Trip, then the (+), which is always the rightmost. `label` is what VoiceOver says it adds. `when` is false for
    /// people who can't add here.
    func tripToolbar(when: Bool = true, id: String, label: LocalizedStringKey, add: @escaping () -> Void) -> some View {
        modifier(TripToolbar(hasAdd: when) {
            Button(label, systemImage: "plus", action: add).labelStyle(.iconOnly).accessibilityIdentifier(id)
        })
    }
}
