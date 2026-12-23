import Foundation

/// Typing a budget like money (travel #120): digits fill from the right, two decimals, and the app language's
/// separators, so 7-8-0-0-0-0 reads 7.800,00 in Portuguese and 7,800.00 in English.
public enum MoneyMask {
    /// At most this many digits (cents included): up to 9.999.999.999,99.
    public static let maxDigits = 12

    /// Only the digits of what was typed or pasted, without leading zeros, at most `maxDigits`.
    public static func digits(_ text: String) -> String {
        let d = String(text.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) && $0.isASCII }.map(Character.init))
        let trimmed = d.drop { $0 == "0" }
        return String(trimmed.prefix(maxDigits))
    }

    /// The amount the digits stand for (the last two are cents).
    public static func value(_ digits: String) -> Double { (Double(Self.digits(digits)) ?? 0) / 100 }

    /// The digits for an amount, so the field starts from the current value.
    public static func digits(for value: Double) -> String { digits(String(Int64((max(0, value) * 100).rounded()))) }

    /// "7.800,00" (pt-BR), "7,800.00" (en): grouping and decimal separators of `locale`, always two decimals.
    public static func format(_ digits: String, locale: Locale = Fmt.locale) -> String {
        let f = NumberFormatter()
        f.locale = locale; f.numberStyle = .decimal; f.usesGroupingSeparator = true
        f.minimumFractionDigits = 2; f.maximumFractionDigits = 2
        let v = value(digits)
        return (f.string(from: NSNumber(value: v)) ?? String(format: "%.2f", v))
            .replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }
}

/// The budget slider (travel #120): not linear, so small budgets get fine steps and big ones coarse ones,
/// and every stop is a round number (50s around 7.800, 500s around 24.000, 5.000s around 150.000).
public enum BudgetScale {
    /// A round step for amounts around `v`: a twentieth of its power of ten (7.800 → 50; 24.000 → 500).
    public static func step(for v: Double) -> Double {
        guard v.isFinite, v >= 1 else { return 1 }
        let mag = pow(10, floor(log10(v)))
        return max(1, mag / 20)
    }

    /// `v` rounded to its round step.
    public static func nice(_ v: Double) -> Double {
        guard v.isFinite, v > 0 else { return 0 }
        let s = step(for: v)
        return max(s, (v / s).rounded() * s)
    }

    /// The amount at slider position `t` (0…1) between `min` and `max`, on a log scale, rounded.
    public static func value(at t: Double, min lo: Double, max hi: Double) -> Double {
        let lo = Swift.max(1, lo), hi = Swift.max(lo + 1, hi)
        let x = Swift.min(1, Swift.max(0, t))
        let raw = lo * pow(hi / lo, x)
        return Swift.min(hi, Swift.max(lo, nice(raw)))
    }

    /// Where `v` sits on the slider (the inverse of `value(at:)`).
    public static func position(of v: Double, min lo: Double, max hi: Double) -> Double {
        let lo = Swift.max(1, lo), hi = Swift.max(lo + 1, hi)
        let x = Swift.min(hi, Swift.max(lo, v))
        return log(x / lo) / log(hi / lo)
    }
}

/// A planner turn running on the server (travel #120): the app starts it, gets an id at once and asks for it
/// again until it's done, also after coming back to the app. `result` is the normal planner reply.
public struct PlanJob: Codable, Sendable {
    public struct Progress: Codable, Sendable, Hashable {
        public var done: Int
        public var total: Int
        public init(done: Int = 0, total: Int = 0) { self.done = done; self.total = total }
    }
    public var job: String
    /// running, done or failed.
    public var status: String
    public var progress: Progress?
    public var result: PlanReply?
    public var error: String?
    /// The HTTP status the turn would have answered with, when it failed.
    public var http: Int?
    /// The server's short code for some refusals (an AI limit…).
    public var code: String?
    /// The trip brief as it stands while the days are drafted (the picks just sent), before `result` is there.
    public var brief: PlanBrief?
    /// Refused for want of a plan (http 402).
    public var need: PlanNeed?

    public init(job: String, status: String, progress: Progress? = nil, result: PlanReply? = nil, error: String? = nil, http: Int? = nil, code: String? = nil, brief: PlanBrief? = nil) {
        self.job = job; self.status = status; self.progress = progress; self.result = result; self.error = error; self.http = http; self.code = code; self.brief = brief
    }

    public var running: Bool { status == "running" }
    public var done: Bool { status == "done" }

    /// The failure as the error the app shows (like the same answer from a normal request); also a "done" without its reply.
    public var failure: APIError? {
        guard status == "failed" || (done && result == nil) else { return nil }
        return APIError(status: http ?? 500, message: need.flatMap(PlanNeed.words) ?? error ?? Fmt.text("The planner hit a problem. Try again."), reason: code, plan: need)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        job = try c.decode(String.self, forKey: .job)
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? "running"
        progress = (try? c.decodeIfPresent(Progress.self, forKey: .progress)) ?? nil
        result = (try? c.decodeIfPresent(PlanReply.self, forKey: .result)) ?? nil
        error = (try? c.decodeIfPresent(String.self, forKey: .error)) ?? nil
        http = (try? c.decodeIfPresent(Int.self, forKey: .http)) ?? nil
        code = (try? c.decodeIfPresent(String.self, forKey: .code)) ?? nil
        brief = (try? c.decodeIfPresent(PlanBrief.self, forKey: .brief)) ?? nil
    }
}
