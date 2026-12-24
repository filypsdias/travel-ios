import SwiftUI
import TravelKit

/// Airbnb-style tokens with the Tripola blue accent: light, photo-led, generous whitespace, modest weights.
enum Theme {
    static let blue = Color(hex: 0x0A84FF)
    static let ink = Color(hex: 0x0B1220)
    static let paper = Color(hex: 0xF5F6F8)
    static let muted = Color(hex: 0x526078)
    static let soft = Color(hex: 0xE5F1FF)
    static let line = Color(hex: 0xE6E8EE)
    static let green = Color(hex: 0x1F9D55)
    static let orange = Color(hex: 0xF08C00)
    static let red = Color(hex: 0xE5484D)
    /// For words and amounts on white: actions, money that's left, money that's over, and what the AI suggests.
    static let action = Color(hex: 0x005ABF)
    static let positive = Color(hex: 0x10694D)
    static let overage = Color(hex: 0xB42318)
    static let ai = Color(hex: 0x6041BD)

    // Radii (DESIGN.md): sm 8, md 14 cards, lg 20, xl 32, pills full.
    static let rSm: CGFloat = 8, rMd: CGFloat = 14, rLg: CGFloat = 20, rXl: CGFloat = 32

    static func display(_ size: CGFloat = 28) -> Font { .system(size: size, weight: .semibold) }
    static let title = Font.system(size: 17, weight: .semibold)
    static let body = Font.system(size: 16)
    static let small = Font.system(size: 14)
    static let badge = Font.system(size: 11, weight: .semibold)

    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.82)

    static func color(for kind: ItemKind) -> Color {
        switch kind {
        case .flight: blue
        case .hotel: Color(hex: 0x7A5AF8)
        case .activity: Color(hex: 0xF5A524)
        case .food: Color(hex: 0xE5484D)
        case .transport: Color(hex: 0x12A594)
        case .car: Color(hex: 0x0E7490)
        case .note: muted
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
    init?(hexString: String?) {
        guard var s = hexString?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(hex: v)
    }
}

/// Press feedback on every tappable card: a gentle squeeze and a light haptic.
struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { _, new in new }
    }
}

extension ButtonStyle where Self == PressStyle {
    static var press: PressStyle { PressStyle() }
}

struct Card: ViewModifier {
    var radius: CGFloat = Theme.rMd
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: .rect(cornerRadius: radius))
            .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
    }
}

extension View {
    func card(radius: CGFloat = Theme.rMd, padding: CGFloat = 16) -> some View { modifier(Card(radius: radius, padding: padding)) }

    /// A floating Liquid Glass surface.
    func glassPill(tint: Color? = nil, interactive: Bool = true) -> some View {
        glassEffect(interactive ? .regular.tint(tint).interactive() : .regular.tint(tint), in: .capsule)
    }

    func screenBackground() -> some View { background(Theme.paper.ignoresSafeArea()) }

    /// The screen's main button, kept at the bottom while the rest scrolls. See `BottomAction`.
    func bottomAction<Actions: View>(on paper: Color = Theme.paper, @ViewBuilder _ actions: () -> Actions) -> some View {
        let buttons = actions()
        return safeAreaInset(edge: .bottom, spacing: 0) { BottomAction(paper: paper) { buttons } }
    }
}

/// The main button at the bottom of a screen: as wide as its words, not the screen (long words wrap), on a strip in the
/// screen's own colour. Rows end at the strip, so none is ever behind the button, and the last one scrolls clear of it.
struct BottomAction<Actions: View>: View {
    var paper = Theme.paper
    @ViewBuilder var actions: Actions

    /// Where the rows fade out, above the button.
    private let fade: CGFloat = 16

    var body: some View {
        VStack(spacing: 6) { actions }
            .buttonStyle(.glassProminent).tint(Theme.blue).controlSize(.large)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20).padding(.top, fade).padding(.bottom, 10)
            .frame(maxWidth: .infinity)
            .background {
                VStack(spacing: 0) {
                    LinearGradient(colors: [paper.opacity(0), paper], startPoint: .top, endPoint: .bottom).frame(height: fade)
                    paper
                }
                .ignoresSafeArea()
            }
    }
}

extension Color {
    /// Behind a `Form` or a grouped `List`.
    static let form = Color(uiColor: .systemGroupedBackground)
}

struct SectionTitle: View {
    var title: LocalizedStringKey
    var action: LocalizedStringKey? = nil
    var onAction: (() -> Void)? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
            Spacer()
            if let action, let onAction {
                Button(action, action: onAction).font(.system(size: 15, weight: .medium))
            }
        }
        .padding(.top, 8)
    }
}

struct Badge: View {
    var text: Text
    var color: Color = Theme.blue
    init(text: LocalizedStringKey, color: Color = Theme.blue) { self.text = Text(text); self.color = color }
    init(verbatim: String, color: Color = Theme.blue) { self.text = Text(verbatim: verbatim); self.color = color }
    var body: some View {
        text.textCase(.uppercase)
            .font(Theme.badge).kerning(0.4)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .foregroundStyle(color)
            .background(color.opacity(0.12), in: .capsule)
    }
}

struct KindIcon: View {
    var kind: ItemKind
    var size: CGFloat = 40
    var body: some View {
        Image(systemName: kind.symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(Theme.color(for: kind))
            .frame(width: size, height: size)
            .background(Theme.color(for: kind).opacity(0.12), in: .rect(cornerRadius: size * 0.3))
    }
}

struct EmptyState: View {
    var symbol: String
    var title: LocalizedStringKey
    var text: LocalizedStringKey
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 34, weight: .medium)).foregroundStyle(Theme.blue)
                .symbolEffect(.bounce, options: .nonRepeating)
            Text(title).font(Theme.title).foregroundStyle(Theme.ink)
            Text(text).font(Theme.small).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 40).padding(.horizontal, 24)
    }
}

struct ErrorBanner: View {
    @Binding var message: String?
    var body: some View {
        if let message {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.orange)
                Text(message).font(Theme.small).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                Button { withAnimation { self.message = nil } } label: { Image(systemName: "xmark").font(.footnote.weight(.semibold)) }
                    .tint(Theme.muted)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .glassEffect(.regular, in: .rect(cornerRadius: Theme.rLg))
            .padding(.horizontal, 16)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// Spring presets from the D3 Motion guide: physical motion always uses one of these, never linear or plain ease.
enum Motion {
    /// Tracks a finger or a moving target: no overshoot, no lag.
    static let follow = Animation.interpolatingSpring(stiffness: 900, damping: 50)
    /// Landing on a value: one small overshoot.
    static let settle = Animation.interpolatingSpring(stiffness: 280, damping: 22)
    /// Large things: pages, sheets, the mascot's flight.
    static let soft = Animation.interpolatingSpring(stiffness: 260, damping: 24)
    /// The first of a group to move, and the ones trailing behind it.
    static let lead = Animation.interpolatingSpring(stiffness: 620, damping: 36)
    static let trail = Animation.interpolatingSpring(stiffness: 190, damping: 19)
    /// An icon or badge popping in.
    static let pop = Animation.interpolatingSpring(stiffness: 520, damping: 16)
}
