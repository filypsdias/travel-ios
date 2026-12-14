import SwiftUI

/// The first-launch intro: four swipeable glass pages over a colour wash, with the plane flying a step
/// further along its dashed path on each page. Ends with the account choices (or, when replayed, the planner).
struct OnboardingView: View {
    @Environment(AppModel.self) private var app
    var signedIn = false
    var onPlan: (() -> Void)? = nil
    @State private var page = 0

    struct Slide { var title: String; var text: String; var colors: [Color] }
    let slides = [
        Slide(title: "Every trip in one place", text: "Plans, bookings, maps, checklists and the budget in R$, for the whole family.", colors: [Color(hex: 0x0A84FF), Color(hex: 0x5AC8FA)]),
        Slide(title: "Tell the AI where you want to go", text: "Say the place, the dates and who's going. It asks what you like and drafts a day-by-day plan of real places.", colors: [Color(hex: 0x5E5CE6), Color(hex: 0xBF5AF2)]),
        Slide(title: "Day by day, on the map", text: "Every place pinned on the map, with directions, times and reminders before you leave.", colors: [Color(hex: 0x30B0C7), Color(hex: 0x34C759)]),
        Slide(title: "Plan it together", text: "Share a trip with family. Everyone sees the same plans, photos and documents.", colors: [Color(hex: 0xFF9F0A), Color(hex: 0xFF375F)]),
    ]
    var last: Bool { page == slides.count - 1 }

    var body: some View {
        ZStack {
            LinearGradient(colors: slides[page].colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
                .animation(.smooth(duration: 0.6), value: page)
            Circle().fill(.white.opacity(0.18)).frame(width: 420).blur(radius: 60).offset(x: 160, y: -320).allowsHitTesting(false)
            FlightTrail(step: page)

            VStack(spacing: 18) {
                HStack {
                    Label("Travel", systemImage: "airplane.departure").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    Spacer()
                    if !last {
                        Button("Skip") { withAnimation(Theme.spring) { page = slides.count - 1 } }
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                            .accessibilityIdentifier("introSkip")
                    }
                }
                .padding(.horizontal, 24).padding(.top, 8)

                TabView(selection: $page) {
                    ForEach(slides.indices, id: \.self) { i in card(i).tag(i).padding(.horizontal, 20) }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .sensoryFeedback(.selection, trigger: page)

                HStack(spacing: 8) {
                    ForEach(slides.indices, id: \.self) { i in
                        Capsule().fill(.white.opacity(i == page ? 1 : 0.5)).frame(width: i == page ? 24 : 8, height: 8)
                    }
                }
                .animation(Theme.spring, value: page)
                .accessibilityElement().accessibilityLabel("Page \(page + 1) of \(slides.count)")

                buttons.padding(.horizontal, 24).padding(.bottom, 12)
            }
        }
        .preferredColorScheme(.light)
    }

    func card(_ i: Int) -> some View {
        VStack(spacing: 26) {
            art(i).frame(minHeight: 110)
            VStack(spacing: 10) {
                Text(slides[i].title).font(.system(size: 28, weight: .bold)).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Text(slides[i].text).font(.system(size: 17)).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 36)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular.tint(.white.opacity(0.55)), in: .rect(cornerRadius: Theme.rXl))
        .accessibilityIdentifier("introPage-\(i)")
    }

    @ViewBuilder
    func art(_ i: Int) -> some View {
        switch i {
        case 0: chips([("Days", "calendar"), ("Checklist", "checklist"), ("Budget", "creditcard.fill")])
        case 1:
            VStack(spacing: 10) {
                Text("Where do you want to go?").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(Theme.soft, in: .rect(cornerRadius: 18))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("New York in May, with Theo").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(Theme.blue, in: .rect(cornerRadius: 18))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        case 2: chips([("Central Park Zoo", "mappin.circle.fill"), ("MoMA", "mappin.circle.fill")])
        default: chips([("Family", "person.2.fill"), ("AI planner", "sparkles")])
        }
    }

    func chips(_ items: [(String, String)]) -> some View {
        HStack(spacing: 8) {
            ForEach(items, id: \.0) { t, s in
                Label(t, systemImage: s).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 13).padding(.vertical, 9)
                    .background(.white.opacity(0.9), in: .capsule)
            }
        }
    }

    @ViewBuilder
    var buttons: some View {
        VStack(spacing: 6) {
            if !last {
                whiteButton("Next", symbol: "arrow.right", id: "introNext") { withAnimation(Theme.spring) { page += 1 } }
            } else if signedIn {
                whiteButton("Plan a trip with AI", symbol: "sparkles", id: "introPlan") { app.replayIntro = false; onPlan?() }
                plainButton("Done", id: "introDone") { app.replayIntro = false }
            } else {
                whiteButton("Create account", symbol: nil, id: "introCreate") { finish(.register) }
                plainButton("I have an account", id: "introSignIn") { finish(.signIn) }
                Button("Try the demo") { withAnimation { app.startDemo() } }
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.8))
                    .accessibilityIdentifier("introDemo")
            }
        }
        .animation(Theme.spring, value: last)
    }

    func whiteButton(_ title: String, symbol: String?, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                if let symbol { Image(systemName: symbol) }
            }
            .font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity).frame(height: 54)
            .background(.white, in: .capsule)
            .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier(id)
    }

    func plainButton(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: 48).contentShape(.capsule)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier(id)
    }

    func finish(_ mode: AppModel.AuthMode) {
        app.authMode = mode
        withAnimation { app.introSeen = true }
    }
}

/// The dashed flight path across the intro, with the plane moving one stop along it per page.
struct FlightTrail: View {
    var step: Int
    let stops: [(CGFloat, CGFloat, Double)] = [(0.14, 0.80, -30), (0.38, 0.58, -38), (0.64, 0.40, -32), (0.86, 0.20, -40)]

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            Path { p in
                p.move(to: CGPoint(x: -0.04 * w, y: 0.92 * h))
                p.addCurve(to: CGPoint(x: 0.5 * w, y: 0.5 * h), control1: CGPoint(x: 0.18 * w, y: 0.72 * h), control2: CGPoint(x: 0.32 * w, y: 0.58 * h))
                p.addCurve(to: CGPoint(x: 1.04 * w, y: 0.1 * h), control1: CGPoint(x: 0.70 * w, y: 0.40 * h), control2: CGPoint(x: 0.85 * w, y: 0.22 * h))
            }
            .stroke(.white.opacity(0.45), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 9]))

            let s = stops[min(step, stops.count - 1)]
            Image(systemName: "airplane")
                .font(.system(size: 30, weight: .semibold)).foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                .rotationEffect(.degrees(s.2))
                .phaseAnimator([0, -6]) { v, y in v.offset(y: y) } animation: { _ in .easeInOut(duration: 1.6) }
                .position(x: s.0 * w, y: s.1 * h)
                .animation(.spring(response: 0.9, dampingFraction: 0.75), value: step)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
