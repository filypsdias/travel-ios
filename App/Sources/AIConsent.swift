import SwiftUI
import UIKit
import TravelKit

/// Asks once before anything goes to the AI provider (consent, like the website). Any AI feature that answers
/// ai_consent_required opens it above whatever is showing (Ask or the planner sheet included); agreeing carries on.
@MainActor
enum AIConsentPrompt {
    private static var waiting: [CheckedContinuation<Bool, Never>] = []
    private static weak var host: UIViewController?

    static func install() { AIConsentGate.shared.ask = { await AIConsentPrompt.ask() } }

    static func ask() async -> Bool {
        await withCheckedContinuation { c in
            waiting.append(c)
            guard host == nil else { return }
            guard let top = top() else { finish(false); return }
            let h = UIHostingController(rootView: AIConsentSheet { finish($0) })
            h.presentationController?.delegate = SwipeDown.shared
            h.sheetPresentationController?.prefersGrabberVisible = true
            host = h
            top.present(h, animated: true)
        }
    }

    /// QA round D: Ask AI asks for consent when it opens (as the website does), not after the first message is typed.
    /// Already agreed, or the account can't be read right now: go ahead (the server still checks).
    static func ensure(_ service: any TravelService) async -> Bool {
        guard let user = try? await service.me().user, user.aiConsent != true else { return true }
        guard await ask() else { return false }
        return (try? await service.setAIConsent(true))?.aiConsent == true
    }

    static func finish(_ ok: Bool) {
        host?.dismiss(animated: true)
        host = nil
        let w = waiting
        waiting = []
        w.forEach { $0.resume(returning: ok) }
    }

    private static var root: UIViewController? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }?.keyWindow?.rootViewController
    }
    /// A sheet is still sliding away: UIKit shows nothing new until it's gone.
    static var busy: Bool {
        var vc = root
        while let next = vc?.presentedViewController { if next.isBeingDismissed { return true }; vc = next }
        return false
    }
    /// What's in front, to show a sheet on (the plans sheet too, PlanStore.swift).
    static func top() -> UIViewController? {
        var vc = root
        while let next = vc?.presentedViewController, !next.isBeingDismissed { vc = next }
        return vc
    }

    /// Swiping the sheet away is "Not now".
    private final class SwipeDown: NSObject, UIAdaptivePresentationControllerDelegate {
        static let shared = SwipeDown()
        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            AIConsentPrompt.host = nil
            AIConsentPrompt.finish(false)
        }
    }
}

/// Account → AI features: on (agreed) or off (nothing goes to an AI provider). Turning it off asks first.
struct AIFeaturesSection: View {
    var service: any TravelService
    @Binding var user: User?
    @State private var confirmOff = false
    @State private var error: String?

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { user?.aiConsent == true }, set: { on in
                if on { Task { if await AIConsentPrompt.ask() { await set(true) } } } else { confirmOff = true }
            })) {
                Label("AI features", systemImage: "sparkles")
            }
            .disabled(user == nil)
            .accessibilityIdentifier("aiFeatures")
            if let error { Text(error).font(Theme.small).foregroundStyle(Theme.red) }
        } footer: {
            if user?.aiConsent == true {
                Text("On. Planning with AI, Ask AI, place search and the trip review can send trip details to our AI provider.")
            } else {
                Text("Off. Nothing is sent to an AI provider. Turn on to plan with AI, ask questions, and read bookings and receipts.")
            }
        }
        .alert("Turn off AI features? Planning with AI, Ask AI, reading bookings and receipts, and the trip review stop until you turn them back on.", isPresented: $confirmOff) {
            Button("Turn off", role: .destructive) { Task { await set(false) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    func set(_ on: Bool) async {
        error = nil
        do { user = try await service.setAIConsent(on) } catch { self.error = error.localizedDescription }
    }
}

/// Which suggestions this person gets (travel #32) and the hours without notifications. Theirs alone: the others on a trip
/// keep their own. In Account → AI features, and from a trip's suggestions.
struct ProactiveSection: View {
    var service: any TravelService
    var title: LocalizedStringKey = "Suggestions"
    @State private var prefs: ProactivePrefs?
    @State private var error: String?

    var body: some View {
        Section {
            toggle("Weather alerts", "Rain or strong heat on a day with outdoor plans, with an indoor swap.", "cloud.rain", \.weather, id: "proactiveWeather")
            toggle("Closed venues", "A public holiday or closing day on a day with plans there.", "calendar.badge.exclamationmark", \.closures, id: "proactiveClosures")
            toggle("Days that are too full", "Many plans, tight connections, or a clash with nap or rest time.", "hourglass", \.rest, id: "proactiveRest")
            toggle("Missing bookings", "A hotel night or a flight that isn't on the trip yet.", "bed.double", \.gaps, id: "proactiveGaps")
            toggle("Morning brief", "At 7:00 on each trip day: today's plans, the weather and sunset.", "sunrise", \.morning, id: "proactiveMorning")
            if let error { Text(error).font(Theme.small).foregroundStyle(Theme.red) }
        } header: {
            Text(title)
        } footer: {
            Text("For weather alerts, your trip's places and dates are sent to Apple Weather. At most one suggestion notification per trip a day, outside your quiet hours.")
        }
        .task {
            do { prefs = try await service.proactiveSettings() } catch { self.error = error.localizedDescription }
        }
        Section {
            hour("quiet.from", \.quietFrom, id: "quietFrom")
            hour("quiet.to", \.quietTo, id: "quietTo")
        } header: {
            Text("Quiet hours")
        } footer: {
            Text("No suggestion notifications between these hours, where your phone is. Pick the same hour twice for none.")
        }
    }

    private func hour(_ title: LocalizedStringKey, _ key: WritableKeyPath<ProactivePrefs, Int>, id: String) -> some View {
        Picker(title, selection: bound(key, or: ProactivePrefs()[keyPath: key])) {
            ForEach(0..<24, id: \.self) { Text(verbatim: Fmt.time(String(format: "%02d:00", $0))).tag($0) }
        }
        .disabled(prefs == nil)
        .accessibilityIdentifier(id)
    }

    private func bound<V: Sendable>(_ key: WritableKeyPath<ProactivePrefs, V>, or: V) -> Binding<V> {
        Binding(get: { prefs?[keyPath: key] ?? or }, set: { new in
            guard var p = prefs else { return }
            let before = p
            p[keyPath: key] = new
            prefs = p
            Task {
                error = nil
                do { prefs = try await service.saveProactive(p) } catch { prefs = before; self.error = error.localizedDescription }
            }
        })
    }

    private func toggle(_ title: LocalizedStringKey, _ sub: LocalizedStringKey, _ symbol: String, _ key: WritableKeyPath<ProactivePrefs, Bool>, id: String) -> some View {
        Toggle(isOn: bound(key, or: true)) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(sub).font(Theme.small).foregroundStyle(Theme.muted)
                }
            } icon: { Image(systemName: symbol) }
        }
        .disabled(prefs == nil)
        .accessibilityIdentifier(id)
    }
}

/// Account → Privacy policy, Terms of Use and Support.
struct LegalSection: View {
    var body: some View {
        Section {
            Link(destination: Legal.url("privacy")) { Label("Privacy policy", systemImage: "hand.raised") }
            Link(destination: Legal.url("terms")) { Label("Terms of Use", systemImage: "doc.text") }
            Link(destination: Legal.url("support")) { Label("Support", systemImage: "questionmark.circle") }
        } header: {
            Text("About Tripola")
        }
    }
}
