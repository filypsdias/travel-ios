import Foundation

/// Amounts as people type them, the same rules as the web app's web/src/amount.ts: one parser for every money field.
/// "1,850.50", "1850.50", "1850", "US$ 1,850" and, in comma languages, "1.850,50" all work; anything else is nil
/// (shown as an error), never a silent 0 or an empty price.
public enum Amount {
    /// "," in pt, es, fr, de, it; "." in en, ja, zh.
    public static func decimalMark(_ locale: Locale = Fmt.locale) -> Character {
        (locale.decimalSeparator ?? ".") == "," ? "," : "."
    }

    public static func parse(_ raw: String, locale: Locale = Fmt.locale) -> Double? {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Currency signs and codes around the number, and spaces used as thousands separators.
        t = t.replacingOccurrences(of: #"^(?:[A-Z]{0,3}[^\w\s.,-]+|[A-Z]{3})\s*"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s*(?:[^\w\s.,]+|[A-Z]{3})$"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "[\\s\u{00a0}\u{202f}']", with: "", options: .regularExpression)
        guard !t.isEmpty, t.range(of: #"^-?[\d.,]+$"#, options: .regularExpression) != nil, t.contains(where: \.isNumber) else { return nil }
        let dot = t.lastIndex(of: "."), comma = t.lastIndex(of: ",")
        var dec: Character?
        if let d = dot, let c = comma { dec = d > c ? "." : "," }
        else if dot != nil || comma != nil {
            let m: Character = dot != nil ? "." : ","
            let parts = t.split(separator: m, omittingEmptySubsequences: false)
            if parts.count > 2 { dec = nil } // "1.850.000": thousands
            else if parts[1].count == 3 && !parts[0].replacingOccurrences(of: "-", with: "").isEmpty { dec = decimalMark(locale) == m ? m : nil }
            else { dec = m }
        }
        var int = t, frac = ""
        if let dec, let i = t.lastIndex(of: dec) { int = String(t[..<i]); frac = String(t[t.index(after: i)...]) }
        let whole = int.filter { $0 != "." && $0 != "," }
        if frac.contains(where: { $0 == "." || $0 == "," }) || (whole.isEmpty && frac.isEmpty) { return nil }
        // Thousands groups must be three digits ("1,85,0" isn't an amount).
        if int.contains(where: { $0 == "." || $0 == "," }), int.range(of: #"^-?\d{1,3}([.,]\d{3})+$"#, options: .regularExpression) == nil { return nil }
        return Double("\(whole.isEmpty ? "0" : whole).\(frac.isEmpty ? "0" : frac)")
    }

    /// A number put back in a field for editing, the way the language types it: 1850.5 → "1850.50" or "1850,50".
    public static func input(_ n: Double?, locale: Locale = Fmt.locale) -> String {
        guard let n, n.isFinite else { return "" }
        let f = NumberFormatter()
        f.locale = locale; f.numberStyle = .decimal; f.usesGroupingSeparator = false
        f.minimumFractionDigits = n.rounded() == n ? 0 : 2; f.maximumFractionDigits = 2
        return f.string(from: NSNumber(value: n)) ?? ""
    }
}
