import SwiftUI
import LocalAuthentication

/// The optional app lock (Account → Lock with Face ID). With it on, Tripola asks for Face ID (Touch ID, or the
/// iPhone's passcode when that isn't set up) when it opens and when it comes back after a minute away, and covers
/// the trips in the app switcher. Only for a signed-in account: the sign-in screen and the demo never lock.
@MainActor @Observable
final class AppLock {
    static let shared = AppLock()
    /// How long Tripola can be away (another app, the lock screen) before it asks again.
    static let grace: TimeInterval = 60

    var enabled: Bool = UserDefaults.standard.bool(forKey: "appLock") { didSet { UserDefaults.standard.set(enabled, forKey: "appLock") } }
    /// Waiting for Face ID: on a cold start, and after `grace` in the background.
    var locked: Bool
    /// Hidden while the app isn't in front, so the app switcher shows the cover, not the trips.
    var covered = false
    /// Face ID was already asked for this time; cancelling it leaves the Unlock button instead of asking again and again.
    var asked = false
    private var leftAt: Date?

    init() { locked = UserDefaults.standard.bool(forKey: "appLock") }

    // MARK: What this iPhone has

    static var biometry: LABiometryType {
        let c = LAContext()
        _ = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return c.biometryType
    }
    /// Face ID, Touch ID or Optic ID, else the passcode; false only on a phone with no passcode at all.
    static var available: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }
    static var methodName: String {
        switch biometry {
        case .faceID: "Face ID"
        case .touchID: "Touch ID"
        case .opticID: "Optic ID"
        default: String(localized: "Passcode")
        }
    }
    static var symbol: String {
        switch biometry {
        case .faceID: "faceid"
        case .touchID: "touchid"
        case .opticID: "opticid"
        default: "lock.fill"
        }
    }

    // MARK: Asking

    /// Face ID (or the passcode); false when cancelled or failed.
    static func authenticate(_ reason: String) async -> Bool {
        let c = LAContext()
        do { return try await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) } catch { return false }
    }

    func unlock() async {
        guard locked else { return }
        if await Self.authenticate(String(localized: "Unlock Tripola to see your trips.")) {
            withAnimation(.smooth(duration: 0.3)) { locked = false }
        }
    }

    /// Turning the lock on or off asks first, so it's the phone's owner who changes it.
    func set(_ on: Bool) async {
        let reason = on ? String(localized: "Confirm it's you to turn on the lock.") : String(localized: "Confirm it's you to turn off the lock.")
        guard on != enabled, await Self.authenticate(reason) else { return }
        enabled = on
        locked = false
    }

    // MARK: Following the app

    /// `active`: someone is signed in (not the demo), so there is something to protect.
    func phaseChanged(_ phase: ScenePhase, active: Bool) {
        guard enabled, active else { covered = false; locked = false; leftAt = nil; return }
        switch phase {
        case .background:
            if leftAt == nil { leftAt = .now }
            asked = false
            covered = true
        case .inactive:
            // Also while the Face ID sheet itself is up; that isn't leaving, so nothing locks.
            covered = true
        case .active:
            if let t = leftAt, Date.now.timeIntervalSince(t) >= Self.grace { locked = true }
            leftAt = nil
            covered = false
        @unknown default: break
        }
    }

    /// Whether the cover is up: only with the lock on and someone signed in (not the demo).
    func shown(signedIn: Bool) -> Bool { enabled && signedIn && (locked || covered) }

    /// Signing out (or deleting the account) leaves the setting but drops the lock for the sign-in screen.
    func signedOut() { locked = false; covered = false; asked = false; leftAt = nil }
}

/// What covers the app while it's locked, and in the app switcher.
struct LockScreen: View {
    @Environment(AppLock.self) private var lock

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            OnboardingView.background.opacity(0.85).ignoresSafeArea()
            VStack(spacing: 18) {
                PlaneMascot(mood: lock.locked ? .shy : .idle, cheer: 0, shake: 0, gaze: 0, size: 132)
                Text(verbatim: "Tripola").font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(Theme.ink)
                if lock.locked {
                    Text("Locked to keep your trips private.")
                        .font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center)
                    Button { Task { await lock.unlock() } } label: {
                        Label(String(localized: "Unlock with \(AppLock.methodName)"), systemImage: AppLock.symbol)
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: 280, minHeight: 52)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.blue)
                    .padding(.top, 8)
                    .accessibilityIdentifier("unlockApp")
                }
            }
            .padding(32)
        }
        .accessibilityIdentifier("lockScreen")
    }
}

/// The cover also goes in a window of its own above everything: an open sheet (Account, a trip's form) sits above
/// the app's own views, so an overlay alone would leave it showing.
@MainActor
enum LockWindow {
    private static var window: UIWindow?

    static func set(_ shown: Bool, app: AppModel, lock: AppLock) {
        guard shown else { window?.isHidden = true; window = nil; return }
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState != .unattached }) else { return }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        let host = UIHostingController(rootView: LockScreen().environment(app).environment(lock))
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.isHidden = false
        window = w
    }
}

/// Account → the lock switch, named after what this iPhone has (Face ID, Touch ID, passcode).
struct AppLockSection: View {
    @Environment(AppLock.self) private var lock

    var body: some View {
        if AppLock.available {
            Section {
                Toggle(isOn: Binding(get: { lock.enabled }, set: { on in Task { await lock.set(on) } })) {
                    Label(String(localized: "Lock with \(AppLock.methodName)"), systemImage: AppLock.symbol)
                }
                .accessibilityIdentifier("appLockToggle")
            } footer: {
                Text("Tripola asks for it when it opens and after a minute away, and hides your trips in the app switcher.")
            }
        }
    }
}
