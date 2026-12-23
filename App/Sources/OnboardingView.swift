import SwiftUI
import TravelKit

/// The first-launch intro in the Perch style: a light page with an illustration on top, the plane mascot
/// flying along a dotted path from page to page, and a left-aligned headline over one blue button.
/// Ends with the account choices (or, when replayed, the planner). Signed out, Sign up is at the top of
/// every page, with Sign in beside it on the first, and Skip asks which of the two you want rather than assuming a new account.
struct OnboardingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var signedIn = false
    var onPlan: (() -> Void)? = nil
    @State private var page = 0
    @State private var flight = 0.0
    @State private var appeared = false
    @State private var mood: PlaneMascot.Mood = .idle
    @State private var cheer = 0
    @State private var moodTask: Task<Void, Never>?
    /// Skip was tapped: the account choice covers the tour, which stays on its page underneath.
    @State private var choosing = false
    @State private var signupOpen = true

    struct Slide { var title: String; var text: String }
    let slides = [
        Slide(title: String(localized: "Every trip in one place."), text: String(localized: "Plans, bookings, maps, checklists and the budget, for everyone on the trip.")),
        Slide(title: String(localized: "Tell the AI where you want to go."), text: String(localized: "Say the place, the dates and who's going. It asks what you like and drafts a day-by-day plan of real places.")),
        Slide(title: String(localized: "Day by day, on the map."), text: String(localized: "Every place pinned on the map, with directions, times and reminders before you leave.")),
        Slide(title: String(localized: "Plan it together."), text: String(localized: "Share a trip with family. Everyone sees the same plans, photos and documents.")),
    ]
    /// Where the mascot perches on each page, as fractions of the illustration area.
    let perches: [CGPoint] = [CGPoint(x: 0.22, y: 0.8), CGPoint(x: 0.8, y: 0.13), CGPoint(x: 0.17, y: 0.84), CGPoint(x: 0.5, y: 0.13)]
    var last: Bool { page == slides.count - 1 }
    static let background = Color(hex: 0xF3F5FA)

    var body: some View {
        Group {
            if choosing { choice } else { tour }
        }
        .background {
            ZStack {
                Self.background
                // Sky at the top fading into the page, with clouds drifting past the window.
                LinearGradient(colors: [Color(hex: 0xCFE3FF), Color(hex: 0xE6F0FF), Self.background], startPoint: .top, endPoint: .center)
                SkyClouds().frame(maxHeight: .infinity, alignment: .top).padding(.bottom, 300)
            }
            .ignoresSafeArea()
        }
        .preferredColorScheme(.light)
        .task {
            guard !signedIn, let url = try? AppModel.serverURL(app.server).1 else { return }
            signupOpen = await LiveService.signupOpen(server: url)
            // Skip was tapped before the answer came: with sign-up closed there is nothing to choose.
            if !signupOpen && choosing { finish(.signIn) }
        }
    }

    var tour: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { g in
                let art = CGSize(width: g.size.width, height: min(360, max(230, g.size.height * 0.6)))
                ZStack(alignment: .topLeading) {
                    FlightPath(stops: stops(in: art)).allowsHitTesting(false)
                    TabView(selection: $page) {
                        ForEach(slides.indices, id: \.self) { i in pageView(i, artHeight: art.height).tag(i) }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    indicator.padding(.leading, 24).offset(y: art.height + 14)
                    mascot.modifier(Flying(progress: flight, stops: stops(in: art)))
                }
            }
            buttons.padding(.horizontal, 24).padding(.bottom, 8)
        }
        .sensoryFeedback(.selection, trigger: page)
        .sensoryFeedback(.impact(weight: .medium), trigger: cheer)
        .onAppear {
            appeared = true
            play([(.wave, 1.6), (.idle, 0)])
        }
        .onChange(of: page) { _, new in
            if reduceMotion {
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { flight = Double(new) }
            } else {
                withAnimation(Motion.soft) { flight = Double(new) }
                play(new == slides.count - 1 ? [(.fly, 0.6), (.cheer, 1.4), (.idle, 0)] : [(.fly, 0.6), (.wave, 1.2), (.idle, 0)])
            }
        }
    }

    var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "airplane").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                .frame(width: 30, height: 30).background(Theme.blue, in: .rect(cornerRadius: 9))
            Wordmark(height: 21)
            Spacer()
            if !signedIn && page == 0 {
                Button("Sign in") { finish(.signIn) }
                    .font(.system(size: 16, weight: .semibold))
                    .tint(PairView.link)
                    .frame(minWidth: 44, minHeight: 44)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .accessibilityIdentifier("introHeaderSignIn")
            }
            if !signedIn && signupOpen {
                Button { finish(.register) } label: {
                    Text("Sign up").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .background(PairView.link, in: .capsule)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("introHeaderSignUp")
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 4)
    }

    var choice: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 12) {
                    PlaneMascot(mood: .idle, cheer: 0, size: 150).accessibilityHidden(true)
                    Wordmark(height: 30)
                    Text("Ready to travel?").font(.system(size: 30, weight: .bold)).kerning(-0.6).foregroundStyle(Theme.ink)
                        .padding(.top, 24)
                    Text("Choose how to continue.").font(.system(size: 16)).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24).padding(.top, 72)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 12) {
                primary(String(localized: "Sign in"), symbol: "person", id: "choiceSignIn") { finish(.signIn) }
                primary(String(localized: "Create account"), symbol: "airplane.departure", id: "choiceCreate") { finish(.register) }
                secondary(String(localized: "Back to intro"), id: "choiceBack") { withAnimation { choosing = false } }
            }
            .padding(.horizontal, 24).padding(.bottom, 8)
        }
    }

    func pageView(_ i: Int, artHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            OnboardingArt(page: i, shown: appeared && page == i)
                .scaleEffect(min(1, artHeight / 340))
                .frame(height: artHeight)
            Spacer().frame(height: 40)
            Text(slides[i].title).font(.system(size: 30, weight: .bold)).kerning(-0.6).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(slides[i].text).font(.system(size: 16)).lineSpacing(2).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("introPage-\(i)")
    }

    /// Short blue capsule for this page, grey dots for the rest; the capsule stretches across with a lead/trail spring.
    var indicator: some View {
        HStack(spacing: 6) {
            ForEach(slides.indices, id: \.self) { i in
                Capsule().fill(i == page ? Theme.blue : Theme.line)
                    .frame(width: i == page ? 22 : 6, height: 6)
                    .animation(i == page ? Motion.lead : Motion.trail, value: page)
            }
        }
        .accessibilityElement().accessibilityLabel("Page \(page + 1) of \(slides.count)")
    }

    var mascot: some View {
        PlaneMascot(mood: mood, cheer: cheer, size: 120)
            .contentShape(.rect)
            .onTapGesture {
                cheer += 1
                if !reduceMotion { play([(.cheer, 1.2), (.idle, 0)]) }
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    var buttons: some View {
        VStack(spacing: 4) {
            if !last {
                primary(String(localized: "Next"), symbol: "airplane", id: "introNext") {
                    cheer += 1
                    withAnimation(Motion.soft) { page += 1 }
                }
                // Signed out, Skip asks which account step you want; replaying the intro, it goes back to the trips.
                secondary(String(localized: "Skip"), id: "introSkip") {
                    if signedIn { app.replayIntro = false }
                    else if signupOpen { withAnimation { choosing = true } }
                    else { finish(.signIn) }
                }
                    .transition(.opacity)
            } else if signedIn {
                primary(String(localized: "Plan a trip with AI"), symbol: "sparkles", id: "introPlan") { app.replayIntro = false; onPlan?() }
                secondary(String(localized: "Done"), id: "introDone") { app.replayIntro = false }
            } else if signupOpen {
                primary(String(localized: "Create account"), symbol: "airplane.departure", id: "introCreate") { finish(.register) }
                secondary(String(localized: "Sign in"), id: "introSignIn") { finish(.signIn) }
            } else {
                primary(String(localized: "Sign in"), symbol: "person", id: "introSignIn") { finish(.signIn) }
            }
        }
        .frame(minHeight: 150, alignment: .top)
        .animation(Motion.lead, value: last)
    }

    func primary(_ title: String, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).contentTransition(.opacity)
                Image(systemName: symbol)
            }
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: 56)
                .background(Theme.blue, in: .rect(cornerRadius: 18))
                .shadow(color: Theme.blue.opacity(0.25), radius: 14, y: 8)
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .accessibilityIdentifier(id)
    }

    func secondary(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity).frame(height: 46).contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier(id)
    }

    func stops(in art: CGSize) -> [CGPoint] {
        perches.map { CGPoint(x: $0.x * art.width, y: $0.y * art.height) }
    }

    /// Plays mood steps in order; each step lasts its seconds, the last one stays.
    func play(_ steps: [(PlaneMascot.Mood, Double)]) {
        moodTask?.cancel()
        guard !reduceMotion else { mood = .idle; return }
        moodTask = Task { @MainActor in
            for (m, seconds) in steps {
                if m == .cheer && mood != .cheer { cheer += 1 }
                mood = m
                guard seconds > 0 else { return }
                try? await Task.sleep(for: .seconds(seconds))
                if Task.isCancelled { return }
            }
        }
    }

    func finish(_ mode: AppModel.AuthMode) {
        app.authMode = mode
        withAnimation { app.introSeen = true }
    }
}

/// The curve the mascot flies along: a gentle upward arc from each perch to the next.
enum FlightCurve {
    static func control(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: min(a.y, b.y) - 70)
    }

    /// The point and the direction of travel at a fractional page.
    static func at(_ progress: Double, stops: [CGPoint]) -> (point: CGPoint, angle: Double, leftward: Bool, f: Double) {
        guard stops.count > 1 else { return (stops.first ?? .zero, 0, false, 0) }
        let p = min(max(progress, 0), Double(stops.count - 1))
        let i = min(Int(p.rounded(.down)), stops.count - 2)
        let f = p - Double(i)
        let a = stops[i], b = stops[i + 1], c = control(a, b), t = CGFloat(f)
        let u = 1 - t
        let point = CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
        let dx = 2 * u * (c.x - a.x) + 2 * t * (b.x - c.x), dy = 2 * u * (c.y - a.y) + 2 * t * (b.y - c.y)
        let leftward = b.x < a.x
        var angle = atan2(Double(dy), Double(abs(dx))) * 180 / .pi
        angle = min(max(angle, -28), 28)
        return (point, angle, leftward, f)
    }
}

/// The faint dotted path the mascot follows across the pages.
struct FlightPath: View {
    var stops: [CGPoint]
    var body: some View {
        Path { p in
            guard let first = stops.first else { return }
            p.move(to: first)
            for i in 1..<max(stops.count, 1) where i < stops.count {
                p.addQuadCurve(to: stops[i], control: FlightCurve.control(stops[i - 1], stops[i]))
            }
        }
        .stroke(Theme.blue.opacity(0.22), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [1, 9]))
        .accessibilityHidden(true)
    }
}

/// Places the mascot on the flight path at a fractional page, leaning into the climb and turning to face
/// the way it flies; animating `progress` makes it fly the curve instead of a straight line.
struct Flying: ViewModifier, Animatable {
    var progress: Double
    var stops: [CGPoint]
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let s = FlightCurve.at(progress, stops: stops)
        let inFlight = sin(s.f * .pi)
        let facing = s.leftward ? 1 - 2 * inFlight : 1
        content
            .scaleEffect(x: CGFloat(facing), y: 1)
            .rotationEffect(.degrees(s.angle * inFlight * (s.leftward ? -1 : 1)))
            .position(s.point)
    }
}
