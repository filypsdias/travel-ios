import Foundation
import Security
import LocalAuthentication
import TravelKit

/// What the share menu needs from the app: who is signed in, the language, and whether the app lock is on.
/// It's its own Keychain item in a group only Tripola's app and share menu can open. The app's own sign-in item
/// stays where it was. Only the app writes it; signing out deletes it.
struct SharedLogin: Codable, Equatable {
    var token: String
    var server: String
    /// The language picked in the app; nil follows the iPhone.
    var language: String?
    var locked: Bool

    private static let account = "shared-login"
    /// With the team's prefix, filled in when the app is built (Info.plist).
    private static var group: String? { Bundle.main.object(forInfoDictionaryKey: "KeychainGroup") as? String }
    private static var query: [String: Any]? {
        group.map { [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account, kSecAttrAccessGroup as String: $0] }
    }

    static func read() -> SharedLogin? {
        guard var q = query else { return nil }
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return try? JSONDecoder().decode(SharedLogin.self, from: d)
    }

    /// nil when signed out.
    static func save(_ login: SharedLogin?) {
        guard var q = query, login != read() else { return }
        SecItemDelete(q as CFDictionary)
        guard let login, let d = try? JSONEncoder().encode(login) else { return }
        q[kSecValueData as String] = d
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    var service: LiveService? { URL(string: server).map { LiveService(server: $0, token: token, cache: .standard()) } }

    /// Face ID, or the iPhone's passcode, as when the app itself opens.
    static func unlock() async -> Bool {
        let reason = String(localized: "Unlock Tripola to see your trips.")
        do { return try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) } catch { return false }
    }
}
