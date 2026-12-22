import Foundation
import ObjectiveC

/// Makes NSLocalizedString and String(localized:) answer in the language picked in the app, straight away:
/// Bundle.main looks its strings up in that language's .lproj. SwiftUI's Text follows the root's `locale`.
final class LanguageBundle: Bundle {
    nonisolated(unsafe) static var chosen: Bundle?

    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        if let b = Self.chosen { return b.localizedString(forKey: key, value: value, table: tableName) }
        return super.localizedString(forKey: key, value: value, table: tableName)
    }

    /// nil for Automatic: the phone's own order of languages again.
    static func use(_ code: String?) {
        if object_getClass(Bundle.main) != LanguageBundle.self { object_setClass(Bundle.main, LanguageBundle.self) }
        chosen = code.flatMap { c in
            (Bundle.main.path(forResource: c, ofType: "lproj") ?? (c == "en" ? Bundle.main.path(forResource: "Base", ofType: "lproj") : nil)).flatMap(Bundle.init(path:))
        }
    }

    /// `key` in `code`, read straight from that language's .lproj: String(localized:) can miss the swap above.
    static func string(_ key: String, in code: String) -> String {
        let path = Bundle.main.path(forResource: code, ofType: "lproj") ?? (code == "en" ? Bundle.main.path(forResource: "Base", ofType: "lproj") : nil)
        return path.flatMap(Bundle.init(path:))?.localizedString(forKey: key, value: key, table: nil) ?? key
    }
}
