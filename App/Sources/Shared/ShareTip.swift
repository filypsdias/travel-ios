import Foundation
import Security

/// The one-time "add Tripola to your share menu" tip, shown after the first import made inside the app.
enum ShareTip {
    /// Only builds that carry the share menu (SHARE_MENU=YES) may mention it.
    static var built: Bool {
        Bundle.main.builtInPlugInsURL.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("TripolaShare.appex").path) } == true
    }

    /// The share menu saved something: whoever did that doesn't need the tip. Kept in the group the app can read too.
    static func usedShareMenu() {
        guard Bundle.main.bundlePath.hasSuffix(".appex"), var q = query else { return }
        q[kSecValueData as String] = Data("1".utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func wanted(user: Int) -> Bool {
        guard built, !UserDefaults.standard.bool(forKey: "shareTip-\(user)"), let q = query else { return false }
        return SecItemCopyMatching(q as CFDictionary, nil) != errSecSuccess
    }

    static func shown(user: Int) { UserDefaults.standard.set(true, forKey: "shareTip-\(user)") }

    private static var query: [String: Any]? {
        (Bundle.main.object(forInfoDictionaryKey: "KeychainGroup") as? String).map {
            [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: "share-used", kSecAttrAccessGroup as String: $0]
        }
    }
}
