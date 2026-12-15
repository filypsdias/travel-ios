import SwiftUI
import UserNotifications
import TravelKit

@main
struct TravelApp: App {
    @State private var app = AppModel()

    init() { UNUserNotificationCenter.current().delegate = NotificationDelegate.shared }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .tint(Theme.blue)
                .preferredColorScheme(.light)
        }
        .backgroundTask(.appRefresh(FlightNotifications.refreshTask)) { [app] in
            await FlightNotifications.refreshInBackground(app)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if let service = app.service {
                HomeView(service: service)
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            } else if !app.introSeen {
                OnboardingView()
                    .transition(.opacity)
            } else {
                PairView()
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.45), value: app.service == nil)
        .animation(.smooth(duration: 0.45), value: app.introSeen)
        // Flight alerts: check every 2 minutes while open; ask iOS for background checks when leaving.
        .task(id: "\(phase)-\(app.service == nil)") {
            if phase == .background { FlightNotifications.scheduleRefresh() }
            guard phase == .active, let service = app.service else { return }
            while !Task.isCancelled {
                await FlightNotifications.sync(service)
                try? await Task.sleep(for: .seconds(120))
            }
        }
    }
}

/// Who is signed in and how the app talks to the server. The device token lives in the Keychain;
/// `-demo` on launch (UI tests, screen recordings) uses the made-up trip and never touches the network.
@MainActor @Observable
final class AppModel {
    static let defaultServer = "https://travel.filipe-apps.duckdns.org"

    var service: (any TravelService)?
    var userName: String = ""
    var server: String = UserDefaults.standard.string(forKey: "server") ?? AppModel.defaultServer
    /// The four-page intro shows once before the first sign-in; the account menu can replay it.
    var introSeen: Bool = UserDefaults.standard.bool(forKey: "introSeen") { didSet { UserDefaults.standard.set(introSeen, forKey: "introSeen") } }
    var replayIntro = false
    /// Which form the sign-in screen opens on, picked at the end of the intro.
    var authMode: AuthMode = .register

    enum AuthMode: String, CaseIterable { case register = "Create account", signIn = "Sign in", code = "Code" }

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-intro") {
            // UI tests: start signed out on the first intro page.
            introSeen = false
        } else if args.contains("-demo") {
            startDemo()
        } else if let token = Keychain.read("device-token"), let url = URL(string: server) {
            service = LiveService(server: url, token: token, cache: .standard())
            userName = UserDefaults.standard.string(forKey: "userName") ?? ""
        }
    }

    func startDemo() {
        introSeen = true
        service = DemoService()
        userName = "Alex"
    }

    static func serverURL(_ server: String) throws -> (String, URL) {
        var s = server.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { s = defaultServer }
        if !s.hasPrefix("http") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        guard let url = URL(string: s) else { throw APIError(status: 400, message: "That server address doesn't look right.") }
        return (s, url)
    }

    func pair(server: String, code: String) async throws {
        let (s, url) = try Self.serverURL(server)
        finish(try await LiveService.pair(server: url, code: code, deviceName: UIDevice.current.name), s, url)
    }

    func register(server: String, name: String, email: String, password: String) async throws {
        let (s, url) = try Self.serverURL(server)
        finish(try await LiveService.register(server: url, name: name, email: email, password: password, deviceName: UIDevice.current.name), s, url)
    }

    func signIn(server: String, email: String, password: String) async throws {
        let (s, url) = try Self.serverURL(server)
        finish(try await LiveService.signIn(server: url, email: email, password: password, deviceName: UIDevice.current.name), s, url)
    }

    private func finish(_ result: PairResult, _ s: String, _ url: URL) {
        introSeen = true
        Keychain.save("device-token", result.token)
        UserDefaults.standard.set(s, forKey: "server")
        UserDefaults.standard.set(result.user.name, forKey: "userName")
        self.server = s
        userName = result.user.name
        service = LiveService(server: url, token: result.token, cache: .standard())
    }

    func signOut() async {
        if let service { await service.signOut() }
        Keychain.delete("device-token")
        Reminders.clearAll()
        FlightNotifications.clear()
        service = nil
    }

    /// The server already removed the account and its devices: forget the token and go back to the sign-in screen.
    func accountDeleted() async {
        (service as? LiveService)?.cache.clear()
        Keychain.delete("device-token")
        UserDefaults.standard.removeObject(forKey: "userName")
        Reminders.clearAll()
        FlightNotifications.clear()
        userName = ""
        authMode = .register
        service = nil
    }

    /// Signed out, so this goes straight to the server address on the sign-in screen.
    func forgotPassword(server: String, email: String) async throws {
        try await LiveService.forgotPassword(server: try Self.serverURL(server).1, email: email)
    }
}

enum Keychain {
    static func save(_ key: String, _ value: String) {
        delete(key)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecValueData as String: Data(value.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(q as CFDictionary, nil)
    }
    static func read(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func delete(_ key: String) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key] as CFDictionary)
    }
}
