import SwiftUI
import TravelKit

/// A red track whose knob (the plane mascot, sadder the further it goes) must be dragged all the way right to confirm, like "slide to power off".
/// Letting go early springs it back. VoiceOver gets a plain "Delete" action instead of the drag.
struct SlideToDelete: View {
    var label = "Slide to delete"
    var action: () async -> Bool
    @State private var x: CGFloat = 0
    @State private var busy = false
    @State private var done = 0
    @State private var shine = false
    let knob: CGFloat = 54, pad: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            let maxX = max(1, geo.size.width - knob - pad * 2)
            let p = min(1, x / maxX)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.red.opacity(0.12))
                    .overlay(Capsule().strokeBorder(Theme.red.opacity(0.2), lineWidth: 1))
                Capsule().fill(Theme.red)
                    .frame(width: x + knob + pad * 2)
                Text(busy ? "Deleting…" : label)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(busy ? AnyShapeStyle(.white) : AnyShapeStyle(shineStyle))
                    .opacity(busy ? 1 : 1 - p * 1.4)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, knob * 0.8)
                    .allowsHitTesting(false)
                Circle().fill(.white)
                    .frame(width: knob, height: knob)
                    .overlay {
                        if busy { ProgressView().tint(Theme.red) }
                        else { SadPlane(sad: p).frame(width: knob, height: knob).clipShape(.circle) }
                    }
                    .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
                    .offset(x: pad + x)
                    .gesture(DragGesture(minimumDistance: 2)
                        .onChanged { g in if !busy { x = min(maxX, max(0, g.translation.width)) } }
                        .onEnded { _ in
                            guard !busy else { return }
                            if x / maxX >= 0.9 { confirm(maxX) } else { withAnimation(Theme.spring) { x = 0 } }
                        })
            }
            .frame(height: knob + pad * 2)
            .sensoryFeedback(.impact(weight: .medium), trigger: p >= 0.9) { _, new in new }
            .sensoryFeedback(.success, trigger: done)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityHint("Double-tap to delete. This can't be undone.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { confirm(maxX) }
            .accessibilityIdentifier("slideToDelete")
        }
        .frame(height: knob + pad * 2)
        .onAppear { withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) { shine = true } }
    }

    /// A soft light sweeping across the label.
    var shineStyle: some ShapeStyle {
        LinearGradient(stops: [.init(color: Theme.red, location: 0.4), .init(color: Theme.red.opacity(0.35), location: 0.5), .init(color: Theme.red, location: 0.6)],
                       startPoint: UnitPoint(x: shine ? -1 : 1, y: 0.5), endPoint: UnitPoint(x: shine ? 0 : 2, y: 0.5))
    }

    func confirm(_ maxX: CGFloat) {
        guard !busy else { return }
        withAnimation(Theme.spring) { x = maxX }
        busy = true
        Task {
            let ok = await action()
            busy = false
            if ok { done += 1 } else { withAnimation(Theme.spring) { x = 0 } }
        }
    }
}

/// The mascot's face, close up, for the slide-to-delete knob. `sad` runs 0 → 1 as the knob slides: the brows lift,
/// the lids droop, the frown deepens, and past halfway a tear rolls down. `sad` is animatable, so when the knob
/// springs back the face cheers up with it. It also blinks, sways more the sadder it gets, the lip trembles near the
/// end and the tear keeps dripping. Mirrors SadPlane in the web app's sky.tsx (same 90×90 drawing).
struct SadPlane: View, Animatable {
    var sad: Double
    var animatableData: Double { get { sad } set { sad = newValue } }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { tl in
            let t = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in draw(&ctx, size, min(1, max(0, sad)), t) }
        }
        .accessibilityHidden(true)
    }

    func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ s: Double, _ t: Double) {
        let ink = Theme.ink, b1 = PlaneMascot.body1, b2 = PlaneMascot.body2
        let fill = GraphicsContext.Shading.linearGradient(Gradient(colors: [b1, b2]), startPoint: CGPoint(x: 0, y: -43), endPoint: CGPoint(x: 0, y: 43))
        ctx.scaleBy(x: size.width / 90, y: size.height / 90)
        ctx.translateBy(x: 3, y: 45)
        ctx.fill(Path(CGRect(x: -3, y: -45, width: 90, height: 90)), with: fill)
        let rise = 4 + s * 7, lift = s * 3, lid = 0.18 + s * 0.3, frown = 3 + s * 8, tear = max(0, (s - 0.4) / 0.6)

        // Sway (wider when sadder) and the slight sad tilt, both about the face's middle.
        var face = ctx
        let sway = sin(t * 2 * .pi / 1.8) * (1 + s * 4)
        face.translateBy(x: 41, y: 0); face.rotate(by: .degrees(sway)); face.translateBy(x: -41, y: 0)
        face.translateBy(x: 40, y: 0); face.rotate(by: .degrees(s * 5)); face.translateBy(x: -40, y: 0)

        var hull = face
        hull.clip(to: Path(roundedRect: CGRect(x: -72, y: -43, width: 152, height: 86), cornerRadius: 43))
        hull.fill(Path(CGRect(x: -72, y: -43, width: 152, height: 86)), with: fill)
        hull.fill(Path(ellipseIn: CGRect(x: 12 - 66, y: 34 - 20, width: 132, height: 40)), with: .color(PlaneMascot.belly))

        // A quick blink every 3.6 s.
        let ph = t.truncatingRemainder(dividingBy: 3.6) / 3.6
        let blink = ph < 0.9 ? 1 : 1 - 0.92 * (1 - abs(ph - 0.94) / 0.04).clamped
        for x in [28.0, 56.0] {
            let inner = x < 42 ? 1.0 : -1.0
            let eyeRect = CGRect(x: x - 10, y: -18, width: 20, height: 24)
            var eye = face
            eye.translateBy(x: x, y: -6); eye.scaleBy(x: 1, y: blink); eye.translateBy(x: -x, y: 6)
            eye.fill(Path(ellipseIn: eyeRect), with: .color(.white))
            eye.fill(Path(ellipseIn: CGRect(x: x + inner - 5, y: -1 + s * 3 - 6, width: 10, height: 12)), with: .color(ink))
            eye.fill(Path(ellipseIn: CGRect(x: x + inner + 1.8 - 1.8, y: -4 + s * 3 - 1.8, width: 3.6, height: 3.6)), with: .color(.white))
            // The upper lid, lower on the outer side, so the eyes droop.
            var lidCtx = eye
            lidCtx.clip(to: Path(ellipseIn: eyeRect))
            lidCtx.translateBy(x: x, y: -6); lidCtx.rotate(by: .degrees(-inner * (10 + s * 12))); lidCtx.translateBy(x: -x, y: 6)
            lidCtx.fill(Path(CGRect(x: x - 16, y: -34, width: 32, height: 10 + 24 * lid)), with: fill)
            // Brows: the inner ends climb as it gets sadder.
            var brow = Path()
            brow.move(to: CGPoint(x: x - inner * 9, y: -21 - lift))
            brow.addQuadCurve(to: CGPoint(x: x + inner * 8, y: -23 - lift - rise), control: CGPoint(x: x, y: -23 - lift - rise / 2))
            face.stroke(brow, with: .color(ink), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
            face.fill(Path(ellipseIn: CGRect(x: x - inner * 5 - 6, y: 13 - 3.2, width: 12, height: 6.4)), with: .color(PlaneMascot.cheek.opacity(0.6 - s * 0.3)))
        }

        // The frown, trembling near the end.
        let quiver = sin(t * 2 * .pi / 0.22) * max(0, s - 0.6) * 2.5
        var mouth = Path()
        mouth.move(to: CGPoint(x: 34, y: 16 + frown * 0.35 + quiver))
        mouth.addQuadCurve(to: CGPoint(x: 50, y: 16 + frown * 0.35 + quiver), control: CGPoint(x: 42, y: 16 - frown + quiver))
        face.stroke(mouth, with: .color(ink), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))

        if tear > 0 {
            // The tear grows and slides down the cheek with `sad`, and keeps dripping.
            let u = t.truncatingRemainder(dividingBy: 1.4) / 1.4
            let a = reduceMotion ? 1 : (u < 0.2 ? u / 0.2 : u > 0.75 ? (1 - u) / 0.25 : 1)
            var drop = face
            drop.translateBy(x: 20 - tear * 1.5, y: 8 + tear * 16); drop.scaleBy(x: 0.9 + tear * 0.6, y: 0.9 + tear * 0.6)
            if !reduceMotion { drop.translateBy(x: 0, y: -4 + 16 * u); drop.scaleBy(x: 0.6 + 0.45 * u, y: 0.6 + 0.45 * u) }
            drop.opacity = min(1, tear * 2.5) * a
            var d = Path()
            d.move(to: CGPoint(x: 0, y: -6))
            d.addQuadCurve(to: CGPoint(x: 0, y: 5), control: CGPoint(x: 5, y: 1))
            d.addQuadCurve(to: CGPoint(x: 0, y: -6), control: CGPoint(x: -5, y: 1))
            drop.fill(d, with: .color(Color(hex: 0x8FD0FF)))
            drop.stroke(d, with: .color(Color(hex: 0x1E7BE0)), lineWidth: 1.2)
        }

        face.fill(Path(roundedRect: CGRect(x: 82.5, y: -26, width: 7, height: 52), cornerRadius: 3.5), with: .color(ink.opacity(0.55)))
        face.fill(Path(ellipseIn: CGRect(x: 74, y: -8, width: 16, height: 16)), with: .color(PlaneMascot.sun))
    }
}

private extension Double { var clamped: Double { Swift.min(1, Swift.max(0, self)) } }

/// The owner's "Delete trip" sheet: what goes with the trip, then the slider.
struct DeleteTripSheet: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var onDeleted: () -> Void

    var body: some View {
        let full = model.full
        let plans = full?.items.count ?? 0, photos = full?.photos.count ?? 0, others = max(0, (full?.members.count ?? 1) - 1)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.red)
                            .frame(width: 46, height: 46).background(Theme.red.opacity(0.14), in: .circle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(full?.trip.title ?? "This trip").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                            if let d = full?.trip.destinations, !d.isEmpty { Text(d).font(Theme.small).foregroundStyle(Theme.muted).lineLimit(1) }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .background(Theme.red.opacity(0.07), in: .rect(cornerRadius: 20))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Everything in it goes too").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
                        if plans > 0 { row("calendar", plans == 1 ? "1 plan" : "\(plans) plans") }
                        if photos > 0 { row("camera", photos == 1 ? "1 photo" : "\(photos) photos") }
                        row("person.2", others == 0 ? "Only you have access" : others == 1 ? "Access for 1 other person" : "Access for \(others) other people")
                        Text("Plus its checklist, budget, bookings, documents and notes.")
                            .font(.system(size: 13)).foregroundStyle(Theme.muted).padding(.leading, 30)
                    }

                    if let e = model.error { Text(e).font(Theme.small).foregroundStyle(Theme.red) }

                    SlideToDelete {
                        let ok = await model.run { try await model.service.deleteTrip(model.id) }
                        if ok { dismiss(); onDeleted() }
                        return ok
                    }
                    .padding(.top, 4)

                    Button("Cancel") { dismiss() }
                        .font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("cancelDeleteTrip")
                }
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 24)
            }
            .background(Theme.paper.ignoresSafeArea())
            .navigationTitle("Delete trip?")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    func row(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(Theme.muted).frame(width: 18)
            Text(text).font(.system(size: 16)).foregroundStyle(Theme.ink)
        }
    }
}
