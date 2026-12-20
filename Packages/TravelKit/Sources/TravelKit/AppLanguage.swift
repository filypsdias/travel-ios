import Foundation

/// The language Tripola shows, chosen in the app (first launch, then Account → App language) instead of iPhone
/// Settings. Empty means Automatic: follow the iPhone. Kept on the phone and, when signed in, on the account
/// (`users.lang`), which the server also uses for emails, notifications and the AI's replies.
public enum AppLanguage {
    public struct Option: Sendable, Hashable, Identifiable {
        /// BCP 47, as the server and the String Catalog name it ("pt-BR", "zh-Hans").
        public var code: String
        /// The language in its own words ("Deutsch", "日本語").
        public var name: String
        public var id: String { code }
    }

    /// The app's 10 languages, each written in itself. Keep in step with the server's LANGS (src/users.mjs).
    public static let all: [Option] = [
        Option(code: "en", name: "English"),
        Option(code: "pt-BR", name: "Português (Brasil)"),
        Option(code: "pt-PT", name: "Português (Portugal)"),
        Option(code: "es-419", name: "Español (Latinoamérica)"),
        Option(code: "es-ES", name: "Español (España)"),
        Option(code: "fr", name: "Français"),
        Option(code: "de", name: "Deutsch"),
        Option(code: "it", name: "Italiano"),
        Option(code: "ja", name: "日本語"),
        Option(code: "zh-Hans", name: "简体中文"),
    ]
    public static let codes = all.map(\.code)

    static let key = "appLanguage"
    nonisolated(unsafe) static var defaults: UserDefaults = .standard

    /// The language picked in the app, or nil for Automatic.
    public static var chosen: String? {
        get { defaults.string(forKey: key).flatMap { codes.contains($0) ? $0 : nil } }
        set { if let v = newValue, codes.contains(v) { defaults.set(v, forKey: key) } else { defaults.removeObject(forKey: key) } }
    }

    /// The app's language for a list of preferred languages (the iPhone's, most wanted first): the first one the app
    /// has, matched exactly, then by language and script or region ("pt" → pt-BR, "es-MX" → es-419, "zh-Hant" stays out),
    /// else English.
    public static func match(_ preferred: [String]) -> String {
        for raw in preferred {
            let p = raw.replacingOccurrences(of: "_", with: "-")
            if let exact = codes.first(where: { $0.caseInsensitiveCompare(p) == .orderedSame }) { return exact }
            let parts = p.split(separator: "-").map(String.init)
            guard let lang = parts.first?.lowercased() else { continue }
            let rest = parts.dropFirst().map { $0.lowercased() }
            switch lang {
            case "pt": return rest.contains("pt") ? "pt-PT" : "pt-BR"
            case "es": return rest.contains("es") || rest.isEmpty ? "es-ES" : "es-419"
            case "zh": if rest.contains("hant") || rest.contains("tw") || rest.contains("hk") || rest.contains("mo") { continue } else { return "zh-Hans" }
            default: if codes.contains(lang) { return lang }
            }
        }
        return "en"
    }

    /// What the app shows now: the chosen language, or the iPhone's best match.
    public static func current(preferred: [String] = Locale.preferredLanguages) -> String { chosen ?? match(preferred) }
}
