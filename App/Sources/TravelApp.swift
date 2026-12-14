import SwiftUI
import TravelKit

@main
struct TravelApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .tint(Theme.blue)
                .preferredColorScheme(.light)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if let service = app.service {
                HomeView(service: service)
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            } else {
                PairView()
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.45), value: app.service == nil)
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

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-demo") {
            startDemo()
        } else if let token = Keychain.read("device-token"), let url = URL(string: server) {
            service = LiveService(server: url, token: token, cache: .standard())
            userName = UserDefaults.standard.string(forKey: "userName") ?? ""
        }
    }

    func startDemo() {
        service = DemoService()
        userName = "Alex"
    }

    func pair(server: String, code: String) async throws {
        var s = server.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.hasPrefix("http") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        guard let url = URL(string: s) else { throw APIError(status: 400, message: "That server address doesn't look right.") }
        let result = try await LiveService.pair(server: url, code: code, deviceName: UIDevice.current.name)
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
        service = nil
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
