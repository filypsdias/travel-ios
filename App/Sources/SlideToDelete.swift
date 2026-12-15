import SwiftUI
import TravelKit

/// A red track whose knob must be dragged all the way right to confirm, like "slide to power off".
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
                    .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
                    .overlay {
                        if busy { ProgressView().tint(Theme.red) }
                        else {
                            Image(systemName: p >= 0.9 ? "trash.fill" : "chevron.right.2")
                                .font(.system(size: 19, weight: .bold)).foregroundStyle(Theme.red)
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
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
