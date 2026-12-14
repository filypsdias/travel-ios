import SwiftUI

/// Travel's mascot: a chubby little plane drawn from shapes. How it looks and moves lives only here,
/// so a Rive animation can replace this one view later without touching the screens that use it.
struct PlaneMascot: View {
    enum Mood: Equatable { case idle, wave, fly, cheer }
    var mood: Mood = .idle
    /// Bump to make it hop for joy once.
    var cheer: Int = 0
    var size: CGFloat = 200

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let body1 = Color(hex: 0x4DA3FF), body2 = Theme.blue, belly = Color(hex: 0xD9ECFF)
    static let wing = Color(hex: 0x0066D6), cheek = Color(hex: 0xFF8FA3), sun = Color(hex: 0xFFC83D)

    struct Hop { var y: CGFloat = 0; var sx: CGFloat = 1; var sy: CGFloat = 1; var r: Double = 0 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { ctx in
            plane(reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate)
        }
        .frame(width: 200, height: 150)
        .keyframeAnimator(initialValue: Hop(), trigger: reduceMotion ? 0 : cheer) { v, hop in
            v.scaleEffect(x: hop.sx, y: hop.sy, anchor: .bottom)
                .rotationEffect(.degrees(hop.r))
                .offset(y: hop.y)
        } keyframes: { _ in
            // Squash, leap, stretch, land with one settle overshoot.
            KeyframeTrack(\.y) {
                SpringKeyframe(6, duration: 0.08, spring: Spring(stiffness: 620, damping: 36))
                SpringKeyframe(-38, duration: 0.24, spring: Spring(stiffness: 620, damping: 36))
                SpringKeyframe(0, duration: 0.55, spring: Spring(stiffness: 280, damping: 22))
            }
            KeyframeTrack(\.sy) {
                SpringKeyframe(0.84, duration: 0.08, spring: Spring(stiffness: 620, damping: 36))
                SpringKeyframe(1.12, duration: 0.2, spring: Spring(stiffness: 620, damping: 36))
                SpringKeyframe(0.94, duration: 0.24, spring: Spring(stiffness: 520, damping: 16))
                SpringKeyframe(1, duration: 0.35, spring: Spring(stiffness: 280, damping: 22))
            }
            KeyframeTrack(\.sx) {
                SpringKeyframe(1.12, duration: 0.08, spring: Spring(stiffness: 620, damping: 36))
                SpringKeyframe(0.92, duration: 0.2, spring: Spring(stiffness: 620, damping: 36))
                SpringKeyframe(1.06, duration: 0.24, spring: Spring(stiffness: 520, damping: 16))
                SpringKeyframe(1, duration: 0.35, spring: Spring(stiffness: 280, damping: 22))
            }
            KeyframeTrack(\.r) {
                SpringKeyframe(-8, duration: 0.2, spring: Spring(stiffness: 620, damping: 36))
                SpringKeyframe(6, duration: 0.24, spring: Spring(stiffness: 190, damping: 19))
                SpringKeyframe(0, duration: 0.4, spring: Spring(stiffness: 280, damping: 22))
            }
        }
        .overlay { Sparkles(trigger: reduceMotion ? 0 : cheer) }
        .scaleEffect(size / 200)
        .frame(width: size, height: size * 0.75)
        .accessibilityHidden(true)
    }

    func plane(_ t: Double) -> some View {
        let flying = mood == .fly
        let bob = flying ? sin(t * 7) * 2 : sin(t * 2.2) * 4
        let tilt = flying ? -8 : sin(t * 1.1) * 2
        let wing: Double = switch mood {
        case .idle: -16 + sin(t * 3) * 4
        case .wave: 4 + sin(t * 13) * 26
        case .fly: -6 + sin(t * 10) * 10
        case .cheer: 18 + sin(t * 18) * 14
        }
        let blinkPhase = t.truncatingRemainder(dividingBy: 3.7)
        let blink = blinkPhase < 0.14 ? max(0.1, abs(blinkPhase - 0.07) / 0.07) : 1
        let prop = t * (flying ? 38 : 12)
        let look = CGSize(width: flying ? 2.5 : 1 + sin(t * 0.7) * 1.5, height: flying ? 0 : 1)
        let happy = mood == .cheer

        return ZStack {
            Ellipse().fill(.black.opacity(0.08)).frame(width: 112 - bob * 2, height: 12).offset(y: 72)

            ZStack {
                if flying {
                    ForEach(0..<3) { i in
                        Capsule().fill(Theme.blue.opacity(0.18))
                            .frame(width: 34 + CGFloat(i) * 8, height: 5)
                            .offset(x: -104 - CGFloat(i) * 6 + CGFloat(sin(t * 20 + Double(i)) * 4), y: -14 + CGFloat(i) * 14)
                    }
                }
                // Far wing, peeking over the back.
                RoundedRectangle(cornerRadius: 10).fill(Self.wing.opacity(0.75))
                    .frame(width: 46, height: 18)
                    .rotationEffect(.degrees(-wing * 0.6 - 24), anchor: .trailing)
                    .offset(x: -6, y: -34)
                // Tail.
                RoundedRectangle(cornerRadius: 10).fill(Self.body2)
                    .frame(width: 26, height: 46)
                    .rotationEffect(.degrees(-22))
                    .offset(x: -62, y: -28)
                Capsule().fill(Self.wing).frame(width: 38, height: 12).offset(x: -64, y: 2)

                fuselage
                face(blink: blink, look: look, happy: happy, open: mood != .idle)

                // Propeller seen from the side: the blade shortens as it turns.
                Capsule().fill(Theme.ink.opacity(0.7))
                    .frame(width: 7, height: 62)
                    .scaleEffect(x: 1, y: 0.12 + 0.88 * abs(cos(prop)))
                    .offset(x: 86)
                Circle().fill(Self.sun).frame(width: 16, height: 16).offset(x: 82)

                // Near wing, rooted at the belly and sweeping back below it; it waves and flaps.
                RoundedRectangle(cornerRadius: 12).fill(Self.wing)
                    .frame(width: 60, height: 22)
                    .overlay(alignment: .top) { Capsule().fill(.white.opacity(0.25)).frame(width: 46, height: 4).padding(.top, 4) }
                    .rotationEffect(.degrees(wing), anchor: .trailing)
                    .offset(x: -14, y: 30)
            }
            .rotationEffect(.degrees(tilt))
            .offset(y: bob)
        }
    }

    var fuselage: some View {
        ZStack {
            LinearGradient(colors: [Self.body1, Self.body2], startPoint: .top, endPoint: .bottom)
            Ellipse().fill(Self.belly).frame(width: 128, height: 40).offset(x: 8, y: 30)
            HStack(spacing: 7) {
                ForEach(0..<3) { _ in Circle().fill(.white.opacity(0.75)).frame(width: 10, height: 10) }
            }
            .offset(x: -30, y: -14)
        }
        .frame(width: 152, height: 86)
        .clipShape(.capsule)
        .overlay { Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 2).padding(3).mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .center)) }
        .offset(x: 4)
    }

    func face(blink: Double, look: CGSize, happy: Bool, open: Bool) -> some View {
        ZStack {
            ForEach([30.0, 56.0], id: \.self) { x in
                if happy {
                    // ^ ^ eyes when it's thrilled.
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: 8)); p.addQuadCurve(to: CGPoint(x: 18, y: 8), control: CGPoint(x: 9, y: -6))
                    }
                    .stroke(Theme.ink, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .frame(width: 18, height: 10)
                    .offset(x: x, y: -8)
                } else {
                    ZStack {
                        Ellipse().fill(.white).frame(width: 22, height: 26)
                        Ellipse().fill(Theme.ink).frame(width: 11, height: 13).offset(look)
                        Circle().fill(.white).frame(width: 4, height: 4).offset(x: look.width + 2.5, y: look.height - 3.5)
                    }
                    .scaleEffect(x: 1, y: blink)
                    .offset(x: x, y: -8)
                }
                Ellipse().fill(Self.cheek.opacity(0.6)).frame(width: 13, height: 7).offset(x: x + (x < 40 ? -6 : 6), y: 12)
            }
            if open {
                ZStack(alignment: .bottom) {
                    HalfDisc().fill(Theme.ink).frame(width: 16, height: 10)
                    Ellipse().fill(Self.cheek).frame(width: 9, height: 4).offset(y: -1)
                }
                .clipShape(HalfDisc())
                .offset(x: 43, y: 15)
            } else {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: 0)); p.addQuadCurve(to: CGPoint(x: 12, y: 0), control: CGPoint(x: 6, y: 7))
                }
                .stroke(Theme.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .frame(width: 12, height: 6)
                .offset(x: 43, y: 14)
            }
        }
    }
}

/// The bottom half of a circle: an open, happy mouth.
struct HalfDisc: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY), control: CGPoint(x: r.midX, y: r.maxY * 2 - r.minY))
            p.closeSubpath()
        }
    }
}

/// Little stars that burst out of the mascot when it cheers, then fade.
private struct Sparkles: View {
    var trigger: Int
    let rays: [(Double, CGFloat, Color)] = [(-150, 90, PlaneMascot.sun), (-110, 104, Theme.blue), (-70, 96, PlaneMascot.cheek), (-30, 92, PlaneMascot.sun), (-90, 70, PlaneMascot.cheek)]

    var body: some View {
        KeyframeAnimator(initialValue: 0.0, trigger: trigger) { p in
            ZStack {
                ForEach(rays.indices, id: \.self) { i in
                    let ray = rays[i]
                    let a = CGFloat(ray.0 * .pi / 180), q = CGFloat(p), dist = ray.1, color = ray.2
                    Image(systemName: i % 2 == 0 ? "sparkle" : "star.fill")
                        .font(.system(size: i % 2 == 0 ? 18 : 12, weight: .bold))
                        .foregroundStyle(color)
                        .scaleEffect(0.4 + p * 0.8)
                        .rotationEffect(.degrees(p * 90))
                        .offset(x: cos(a) * dist * q, y: sin(a) * dist * q + 10)
                        .opacity(p <= 0 || p >= 1 ? 0 : sin(p * .pi))
                }
            }
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(0.001, duration: 0.01)
                SpringKeyframe(0.85, duration: 0.45, spring: Spring(stiffness: 520, damping: 16))
                CubicKeyframe(1, duration: 0.3)
            }
        }
        .allowsHitTesting(false)
    }
}
