import StoreKit
import SwiftUI
import UIKit
import TravelKit

/// Buys plans with Apple's in-app purchase and hands every purchase to the server, which checks Apple's signature and
/// unlocks the plan for the account, here and on the web. A purchase is finished only once the server has it, so one that
/// couldn't be handed over (offline, the app closed) comes back by itself the next time the app is open.
/// Does nothing while the server's payments switch is off.
@MainActor @Observable
final class PlanStore {
    static let shared = PlanStore()

    /// Plans are on sale for the signed-in account (`me.payments`).
    private(set) var enabled = false
    /// The server has a flight price provider, so Price Watch can be offered (`me.price_watch`).
    private(set) var priceWatch = false
    private(set) var billing: Billing?
    /// App Store products by the server's plan id.
    private(set) var products: [String: Product] = [:]
    /// Buying works here: always in Apple's test environments, in the App Store only once real payments are on.
    private(set) var canBuy = false
    /// Goes up when a plan starts or moves to a trip; open screens load again.
    private(set) var version = 0

    enum Outcome { case bought, waiting, cancelled }
    /// The App Store took the payment and the server doesn't have it yet.
    struct NotUnlockedYet: LocalizedError {
        var errorDescription: String? { String(localized: "The App Store has your payment, but Tripola couldn't unlock the plan yet. It tries again by itself when you open the app.") }
    }

    /// While signed in with the app in front: purchases that never reached the server, then new ones made elsewhere
    /// (another device, one a parent approved, a renewal, a refund). Runs until its task is cancelled.
    func follow(_ service: (any TravelService)?) async {
        guard let service else { return clear() }
        // Offline, or the app just stepped back (the App Store's own sheet does that): keep what's on screen.
        guard let me = try? await service.me() else { return }
        guard me.payments == true else { return clear() }
        enabled = true
        priceWatch = me.priceWatch == true
        for await r in StoreKit.Transaction.unfinished {
            if Task.isCancelled { return }
            _ = try? await hand(r, to: service)
        }
        for await r in StoreKit.Transaction.updates {
            if Task.isCancelled { return }
            _ = try? await hand(r, to: service)
        }
    }

    private func clear() { enabled = false; priceWatch = false; billing = nil; products = [:]; canBuy = false }

    /// The account's plans from the server, and what the App Store sells here.
    func load(_ service: any TravelService) async throws {
        let b = try await service.billing()
        billing = b
        guard b.enabled else { return }
        let ids = Dictionary((b.products ?? []).compactMap { p in b.onSale(p.id)?.appleProductId.map { ($0, p.id) } }, uniquingKeysWith: { a, _ in a })
        let environment = await Self.environment()
        canBuy = environment != AppStore.Environment.production.rawValue || b.live == true
        // Nothing to sell yet, or the App Store can't be reached: the sheet says so.
        let found = (try? await Product.products(for: ids.keys)) ?? []
        products = Dictionary(found.compactMap { p in ids[p.id].map { ($0, p) } }, uniquingKeysWith: { a, _ in a })
    }

    /// Sandbox (TestFlight), Xcode (tests) or Production. When Apple can't say, it counts as the real App Store.
    static func environment() async -> String {
        guard let r = try? await AppTransaction.shared else { return AppStore.Environment.production.rawValue }
        switch r { case .verified(let t), .unverified(let t, _): return t.environment.rawValue }
    }

    /// The server first says whose purchase it will be and for which trip, then the App Store asks for the payment.
    func buy(_ plan: String, trip: Int?, service: any TravelService, scene: UIScene) async throws -> Outcome {
        guard let product = products[plan] else { throw APIError(status: 403, message: "", reason: "not_for_sale") }
        let token = try await service.appleIntent(product: plan, trip: trip, environment: await Self.environment())
        switch try await product.purchase(confirmIn: scene, options: [.appAccountToken(token)]) {
        case .success(let r):
            do { try await hand(r, to: service) } catch let e as APIError where e.reason == "other_account" { throw e } catch { throw NotUnlockedYet() }
            return .bought
        case .pending: return .waiting
        case .userCancelled: return .cancelled
        @unknown default: return .cancelled
        }
    }

    /// Restore purchases: asks the App Store for everything this Apple Account bought here and hands it over again.
    /// Every transaction, not only current entitlements, which list just the newest Trip Pass. Returns how many count.
    func restore(_ service: any TravelService) async throws -> Int {
        try await AppStore.sync()
        var n = 0, refused: Error?
        for await r in StoreKit.Transaction.all {
            do { try await hand(r, to: service); n += 1 } catch { refused = error }
        }
        if n == 0, let refused { throw refused }
        return n
    }

    func use(pass: Int, trip: Int, service: any TravelService) async throws {
        billing = try await service.usePass(pass, trip: trip)
        version += 1
    }

    private func hand(_ r: VerificationResult<StoreKit.Transaction>, to service: any TravelService) async throws {
        // The server checks the signature itself, so what this phone thinks of it doesn't matter.
        let t = r.unsafePayloadValue
        // The renewal info says whether an annual plan renews. (Transaction.subscriptionStatus is nil for a Trip Pass.)
        let renewal = await t.subscriptionStatus?.renewalInfo.jwsRepresentation
        do {
            billing = try await service.applePurchase(transaction: r.jwsRepresentation, renewal: renewal)
        } catch let e as APIError where e.reason == "other_account" {
            // The server kept it for the account it was bought with: nothing left to do for this phone.
            await t.finish()
            throw e
        }
        await t.finish()
        version += 1
    }
}

/// Shows the plans sheet above whatever is open (Ask or the planner included), and waits: true once a plan is in place.
@MainActor
enum PlansPrompt {
    private static var waiting: [CheckedContinuation<Bool, Never>] = []
    private static weak var host: UIViewController?
    private static var opening = false
    /// Who the sheet buys for; RootView keeps it to the signed-in service.
    static var service: (any TravelService)?

    static func install() {
        PlanWords.install()
        PlanGate.shared.ask = { await PlansPrompt.show($0) }
    }

    @discardableResult
    static func show(_ need: PlanNeed) async -> Bool {
        guard let service else { return false }
        // The AI consent sheet may still be sliding away; nothing can be shown on top of it until it's gone.
        if host == nil, !opening {
            opening = true
            defer { opening = false }
            for _ in 0..<20 where AIConsentPrompt.busy { try? await Task.sleep(for: .milliseconds(100)) }
            guard let top = AIConsentPrompt.top(), let scene = top.view.window?.windowScene else { finish(false); return false }
            let root = PlansSheet(need: need, service: service, scene: scene) { finish($0) }
                .environment(\.locale, Locale(identifier: AppModel.resolvedLanguage))
                .tint(Theme.blue)
                .preferredColorScheme(.light)
            let h = UIHostingController(rootView: root)
            h.presentationController?.delegate = SwipeDown.shared
            h.sheetPresentationController?.prefersGrabberVisible = true
            host = h
            top.present(h, animated: true)
        }
        return await withCheckedContinuation { waiting.append($0) }
    }

    static func finish(_ ok: Bool) {
        host?.dismiss(animated: true)
        host = nil
        SwipeDown.shared.done = false
        let w = waiting
        waiting = []
        w.forEach { $0.resume(returning: ok) }
    }

    /// The sheet says when a plan is in place, so swiping it away after that still carries on.
    static func bought() { SwipeDown.shared.done = true }

    private final class SwipeDown: NSObject, UIAdaptivePresentationControllerDelegate {
        static let shared = SwipeDown()
        var done = false
        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            PlansPrompt.finish(done)
        }
    }
}
