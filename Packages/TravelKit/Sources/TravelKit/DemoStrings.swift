import Foundation

/// The demo trip in the App Store screenshots' language. The Store screens UI test passes the demo's own texts
/// translated, English to that language, in TRIPOLA_DEMO_STRINGS; without it (the app, previews, other tests) nothing changes.
enum DemoStrings {
    static let table: [String: String] = {
        guard let s = ProcessInfo.processInfo.environment["TRIPOLA_DEMO_STRINGS"], let d = s.data(using: .utf8),
              let t = try? JSONDecoder().decode([String: String].self, from: d) else { return [:] }
        return t
    }()

    static func json(_ j: JSON, _ t: [String: String]) -> JSON {
        switch j {
        case .string(let s): .string(t[s] ?? s)
        case .array(let a): .array(a.map { json($0, t) })
        case .object(let o): .object(o.mapValues { json($0, t) })
        default: j
        }
    }

    /// The same value with every text that is in the table swapped. Anything that doesn't round-trip stays as it was.
    static func apply<T: Codable>(_ v: T, _ t: [String: String] = table) -> T {
        guard !t.isEmpty, let data = try? JSONEncoder().encode(v), let j = try? JSONDecoder().decode(JSON.self, from: data),
              let back = try? JSONEncoder().encode(json(j, t)), let out = try? JSONDecoder().decode(T.self, from: back) else { return v }
        return out
    }
}
