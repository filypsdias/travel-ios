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
                if on { Task { await set(true) } } else { confirmOff = true }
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

/// Account → AI features: the trip cards the server prepares (travel #32), each also a push at most once a day per trip.
struct ProactiveSection: View {
    var service: any TravelService
    @State private var prefs: ProactivePrefs?
    @State private var error: String?

    var body: some View {
        Section {
            toggle("Weather alerts", "cloud.rain", \.weather, id: "proactiveWeather")
            toggle("Missing bookings", "bed.double", \.gaps, id: "proactiveGaps")
            toggle("Morning brief", "sunrise", \.morning, id: "proactiveMorning")
            if let error { Text(error).font(Theme.small).foregroundStyle(Theme.red) }
        } header: {
            Text("Trip cards")
        } footer: {
            Text("Rain on a day with outdoor plans, nights without a stay, and each trip day's plan at 7:00. For weather, the trip's places and dates are sent to Apple Weather.")
        }
        .task {
            do { prefs = try await service.proactiveSettings() } catch { self.error = error.localizedDescription }
        }
    }

    func toggle(_ title: LocalizedStringKey, _ symbol: String, _ key: WritableKeyPath<ProactivePrefs, Bool>, id: String) -> some View {
        Toggle(isOn: Binding(get: { prefs?[keyPath: key] ?? true }, set: { on in
            guard var p = prefs else { return }
            let before = p
            p[keyPath: key] = on
            prefs = p
            Task {
                error = nil
                do { prefs = try await service.saveProactive(p) } catch { prefs = before; self.error = error.localizedDescription }
            }
        })) {
            Label(title, systemImage: symbol)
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
