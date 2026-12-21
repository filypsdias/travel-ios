import SwiftUI
import TravelKit

/// The illustration at the top of each intro page, drawn from shapes in the Perch style: one scene,
/// with small white info chips that pop in one after another when the page arrives.
struct OnboardingArt: View {
    var page: Int
    var shown: Bool

    var body: some View {
        ZStack {
            switch page {
            case 0: windowPage
            case 1: plannerPage
            case 2: mapPage
            default: togetherPage
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }

    // MARK: Pages

    var windowPage: some View {
        ZStack {
            PlaneWindow().popIn(shown, order: 0)
            InfoChip(icon: "creditcard.fill", tint: Theme.orange, label: String(localized: "Trip budget"), value: Fmt.wholeMoney(10_000))
                .offset(x: -88, y: -96).popIn(shown, order: 1)
            InfoChip(icon: "mappin.and.ellipse", tint: Theme.blue, label: String(localized: "Day 2"), value: "Central Park")
                .offset(x: 92, y: 34).popIn(shown, order: 2)
        }
    }

    var plannerPage: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Trip planner", systemImage: "sparkles").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.blue)
                .popIn(shown, order: 0)
            Text("Where do you want to go?").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Theme.paper, in: .rect(cornerRadius: 16))
                .popIn(shown, order: 1)
            Text("New York in May, with Theo").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Theme.blue, in: .rect(cornerRadius: 16))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .popIn(shown, order: 2)
            HStack(spacing: 6) {
                ForEach(0..<3) { i in Circle().fill(Theme.muted.opacity(0.5)).frame(width: 6, height: 6).typingDot(i, on: shown) }
                Text("Drafting 4 days").font(.system(size: 13)).foregroundStyle(Theme.muted).padding(.leading, 4)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Theme.paper, in: .rect(cornerRadius: 16))
            .popIn(shown, order: 3)
        }
        .padding(16)
        .frame(width: 290)
        .background(.white, in: .rect(cornerRadius: 28))
        .shadow(color: Theme.ink.opacity(0.08), radius: 18, y: 8)
        .overlay(alignment: .bottomLeading) {
            HStack(spacing: 8) {
                answerChip(String(localized: "In May, 4 days"))
                answerChip(Fmt.wholeMoney(10_000))
            }
            .offset(x: 6, y: 48)
            .popIn(shown, order: 4)
        }
        .offset(y: 4)
    }

    var mapPage: some View {
        ZStack {
            MiniMap(shown: shown)
                .padding(10)
                .frame(width: 290, height: 230)
                .background(.white, in: .rect(cornerRadius: 28))
                .shadow(color: Theme.ink.opacity(0.08), radius: 18, y: 8)
                .popIn(shown, order: 0)
            InfoChip(icon: "calendar", tint: Theme.blue, label: String(localized: "Day 2 of 4"), value: Fmt.date("2026-05-14").map { Fmt.formatter(template: "EEEdMMM").string(from: $0) } ?? "Thu, 14 May")
                .offset(x: 84, y: -118).popIn(shown, order: 1)
            InfoChip(icon: "ticket.fill", tint: Theme.color(for: .activity), label: "09:30", value: "Central Park Zoo")
                .offset(x: 70, y: 118).popIn(shown, order: 2)
        }
    }

    var togetherPage: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle.angled").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.green)
                    .frame(width: 36, height: 36).background(Theme.green.opacity(0.12), in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mom added 12 photos").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(verbatim: "Central Park Zoo").font(.system(size: 12)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
                Text("Shared").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 5).background(Theme.green, in: .capsule)
            }
            .padding(12)
            .frame(width: 270)
            .background(.white, in: .rect(cornerRadius: 22))
            .shadow(color: Theme.ink.opacity(0.07), radius: 14, y: 6)
            .offset(x: -14)
            .popIn(shown, order: 1)

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("New York with the family").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.ink)
                        Text("13–16 May · 3 travellers").font(.system(size: 13)).foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: -8) {
                    ForEach(Array(zip(["A", "M", "T"], [Theme.blue, Theme.orange, Theme.green])), id: \.0) { pair in
                        Text(pair.0).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 32, height: 32).background(pair.1, in: .circle)
                            .overlay { Circle().strokeBorder(.white, lineWidth: 2.5) }
                    }
                    Spacer()
                    Text(verbatim: Fmt.wholeMoney(10_000)).font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink)
                }
            }
            .padding(14)
            .frame(width: 270)
            .background(.white, in: .rect(cornerRadius: 22))
            .shadow(color: Theme.ink.opacity(0.07), radius: 14, y: 6)
            .offset(x: 16)
            .popIn(shown, order: 2)
        }
        .offset(y: 46)
    }

    func answerChip(_ t: String) -> some View {
        Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.blue)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.white, in: .capsule)
            .overlay { Capsule().strokeBorder(Theme.blue.opacity(0.3), lineWidth: 1) }
    }
}

/// A small white card with a tinted icon, a label and a bold value, floating over the illustration.
struct InfoChip: View {
    var icon: String
    var tint: Color
    var label: String
    var value: String

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 30, height: 30).background(tint.opacity(0.13), in: .rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.system(size: 11)).foregroundStyle(Theme.muted)
                Text(value).font(.system(size: 14, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink)
            }
        }
        .padding(.leading, 7).padding(.trailing, 12).padding(.vertical, 7)
        // Concentric: 8 inner + 7 padding.
        .background(.white, in: .rect(cornerRadius: 15))
        .shadow(color: Theme.ink.opacity(0.1), radius: 12, y: 5)
        .fixedSize()
    }
}

/// An airplane window looking out on a sunset over Rio's rounded hills.
struct PlaneWindow: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 96).fill(.white)
                .frame(width: 196, height: 262)
                .shadow(color: Theme.ink.opacity(0.1), radius: 20, y: 10)
            ZStack {
                LinearGradient(colors: [Color(hex: 0x9CC8FF), Color(hex: 0xFFD8A8), Color(hex: 0xFF9E6B)], startPoint: .top, endPoint: .bottom)
                Circle().fill(Color(hex: 0xFFF3CF)).frame(width: 64).offset(x: 22, y: 6)
                Capsule().fill(.white.opacity(0.8)).frame(width: 64, height: 14).offset(x: -34, y: -62)
                Capsule().fill(.white.opacity(0.6)).frame(width: 42, height: 10).offset(x: 40, y: -40)
                // Sugarloaf-style rounded hills, far to near.
                Ellipse().fill(Color(hex: 0x8C93C9)).frame(width: 120, height: 150).offset(x: -46, y: 70)
                Ellipse().fill(Color(hex: 0x6C74B4)).frame(width: 70, height: 120).offset(x: 54, y: 64)
                Rectangle().fill(Color(hex: 0x4E8FD6)).frame(height: 54).offset(y: 92)
                Ellipse().fill(Color(hex: 0x3D467F)).frame(width: 110, height: 70).offset(x: -60, y: 100)
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach([18, 30, 22, 40, 26, 34, 16], id: \.self) { h in
                        Rectangle().fill(Color(hex: 0x2B3366)).frame(width: 10, height: CGFloat(h))
                    }
                }
                .offset(x: 34, y: 96)
            }
            .frame(width: 166, height: 232)
            .clipShape(.rect(cornerRadius: 81))
            Capsule().fill(Theme.line).frame(width: 46, height: 6).offset(y: -112)
        }
    }
}

/// A tiny city map with three numbered stops joined by a dashed route.
struct MiniMap: View {
    var shown: Bool
    let pins: [CGPoint] = [CGPoint(x: 0.22, y: 0.7), CGPoint(x: 0.5, y: 0.34), CGPoint(x: 0.8, y: 0.58)]

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                Color(hex: 0xEEF2F6)
                RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0xCFEBD3)).frame(width: w * 0.36, height: h * 0.5).position(x: w * 0.5, y: h * 0.36)
                Rectangle().fill(Color(hex: 0xBFDDF7)).frame(width: 26, height: h * 1.4).rotationEffect(.degrees(24)).position(x: w * 0.92, y: h * 0.5)
                ForEach(0..<4) { i in
                    Capsule().fill(.white).frame(width: w * 1.2, height: 7).rotationEffect(.degrees(-28)).position(x: w * 0.5, y: h * (0.15 + 0.25 * CGFloat(i)))
                }
                Path { p in
                    p.move(to: CGPoint(x: pins[0].x * w, y: pins[0].y * h))
                    p.addQuadCurve(to: CGPoint(x: pins[1].x * w, y: pins[1].y * h), control: CGPoint(x: 0.26 * w, y: 0.3 * h))
                    p.addQuadCurve(to: CGPoint(x: pins[2].x * w, y: pins[2].y * h), control: CGPoint(x: 0.74 * w, y: 0.22 * h))
                }
                .trim(from: 0, to: shown ? 1 : 0)
                .stroke(Theme.blue, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 7]))
                .animation(Motion.soft.delay(0.25), value: shown)
                ForEach(pins.indices, id: \.self) { i in
                    Text(verbatim: "\(i + 1)").font(.system(size: 14, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                        .frame(width: 30, height: 30).background(Theme.blue, in: .circle)
                        .overlay { Circle().strokeBorder(.white, lineWidth: 3) }
                        .shadow(color: Theme.blue.opacity(0.3), radius: 6, y: 3)
                        .position(x: pins[i].x * w, y: pins[i].y * h)
                        .popIn(shown, order: i + 1)
                }
            }
        }
        .clipShape(.rect(cornerRadius: 18))
    }
}

extension View {
    /// Pops in when its page arrives: the first item leads, the rest trail behind it, a beat apart.
    func popIn(_ shown: Bool, order: Int) -> some View { modifier(PopIn(shown: shown, order: order)) }

    func typingDot(_ i: Int, on: Bool) -> some View { modifier(TypingDot(index: i, on: on)) }
}

struct PopIn: ViewModifier {
    var shown: Bool
    var order: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let on = shown || reduceMotion
        content
            .scaleEffect(on ? 1 : 0.6)
            .offset(y: on ? 0 : 14)
            .opacity(on ? 1 : 0)
            .animation((order == 0 ? Motion.lead : Motion.trail).delay(shown ? 0.1 + Double(order) * 0.08 : 0), value: shown)
    }
}

/// The "…" of the AI typing: three dots taking turns to hop.
struct TypingDot: ViewModifier {
    var index: Int
    var on: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion || !on {
            content
        } else {
            content.phaseAnimator([0, 1, 2]) { v, phase in
                v.offset(y: phase == 1 ? -4 : 0).opacity(phase == 1 ? 1 : 0.6)
            } animation: { _ in Motion.pop.delay(Double(index) * 0.12) }
        }
    }
}

/// A soft morning sky behind the intro: clouds drifting slowly past, as if seen from the plane.
struct SkyClouds: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // Lane height (fraction), width, speed in points per second, start offset.
    let clouds: [(y: CGFloat, w: CGFloat, speed: Double, start: Double, alpha: Double)] = [
        (0.08, 120, 9, 0, 0.9), (0.3, 80, 14, 160, 0.75), (0.55, 150, 6, 260, 0.6), (0.72, 70, 11, 60, 0.8), (0.92, 110, 8, 330, 0.55),
    ]

    var body: some View {
        GeometryReader { g in
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { ctx in
                let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
                ZStack {
                    ForEach(clouds.indices, id: \.self) { i in
                        let c = clouds[i]
                        let span = Double(g.size.width + c.w * 2)
                        let x = CGFloat((c.start + t * c.speed).truncatingRemainder(dividingBy: span)) - c.w
                        Cloud().fill(.white.opacity(c.alpha))
                            .frame(width: c.w, height: c.w * 0.42)
                            .position(x: x, y: c.y * g.size.height)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A flat cartoon cloud: three bumps on a rounded base.
struct Cloud: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        p.addRoundedRect(in: CGRect(x: r.minX, y: r.minY + h * 0.45, width: w, height: h * 0.55), cornerSize: CGSize(width: h * 0.27, height: h * 0.27))
        p.addEllipse(in: CGRect(x: r.minX + w * 0.12, y: r.minY + h * 0.25, width: w * 0.36, height: h * 0.6))
        p.addEllipse(in: CGRect(x: r.minX + w * 0.34, y: r.minY, width: w * 0.42, height: h * 0.8))
        p.addEllipse(in: CGRect(x: r.minX + w * 0.6, y: r.minY + h * 0.3, width: w * 0.28, height: h * 0.5))
        return p
    }
}
