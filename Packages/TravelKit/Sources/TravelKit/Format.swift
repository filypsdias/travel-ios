import Foundation

/// Dates, money and the day-by-day grouping, the same way the web app shows them (Brasília time, BRL).
public enum Fmt {
    public static let tz = TimeZone(identifier: "America/Sao_Paulo")!
    public static let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = tz; c.locale = Locale(identifier: "en_US"); return c }()

    static func formatter(_ format: String, locale: String = "en_US") -> DateFormatter {
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = tz; f.locale = Locale(identifier: locale); f.dateFormat = format; return f
    }
    nonisolated(unsafe) static let ymdF = formatter("yyyy-MM-dd")
    nonisolated(unsafe) static let dayMonth = formatter("d MMM")
    nonisolated(unsafe) static let weekdayDay = formatter("EEE d MMM")
    nonisolated(unsafe) static let weekdayLong = formatter("EEEE, d MMMM")
    nonisolated(unsafe) static let weekdayShort = formatter("EEE")
    nonisolated(unsafe) static let dayNumber = formatter("d")

    public static func date(_ ymd: String?) -> Date? { ymd.flatMap { ymdF.date(from: String($0.prefix(10))) } }
    public static func ymd(_ d: Date) -> String { ymdF.string(from: d) }
    public static func short(_ ymd: String?) -> String { date(ymd).map { dayMonth.string(from: $0) } ?? "" }
    public static func weekdayDate(_ ymd: String?) -> String { date(ymd).map { weekdayDay.string(from: $0) } ?? "" }
    public static func longDate(_ ymd: String?) -> String { date(ymd).map { weekdayLong.string(from: $0) } ?? "" }
    public static func weekday(_ d: Date) -> String { weekdayShort.string(from: d) }
    public static func dayNum(_ d: Date) -> String { dayNumber.string(from: d) }

    /// "22 Apr – 2 May"
    public static func range(_ a: String?, _ b: String?) -> String {
        switch (date(a), date(b)) {
        case let (s?, e?): return "\(dayMonth.string(from: s)) – \(dayMonth.string(from: e))"
        case let (s?, nil): return dayMonth.string(from: s)
        default: return "Dates to choose"
        }
    }

    public static func today(_ now: Date = Date()) -> String { ymd(now) }

    /// Whole days from today until the trip starts (negative once it has started).
    public static func daysUntil(_ ymd: String?, now: Date = Date()) -> Int? {
        guard let d = date(ymd), let t = date(today(now)) else { return nil }
        return calendar.dateComponents([.day], from: t, to: d).day
    }

    /// Every date of the trip, start to end.
    public static func days(from a: String?, to b: String?) -> [String] {
        guard let s = date(a) else { return [] }
        let e = date(b) ?? s
        var out: [String] = []
        var d = s
        while d <= e, out.count < 120 { out.append(ymd(d)); d = calendar.date(byAdding: .day, value: 1, to: d)! }
        return out
    }

    static let brl: NumberFormatter = { let f = NumberFormatter(); f.numberStyle = .currency; f.locale = Locale(identifier: "pt_BR"); f.currencyCode = "BRL"; return f }()
    static let usd: NumberFormatter = { let f = NumberFormatter(); f.numberStyle = .currency; f.locale = Locale(identifier: "en_US"); f.currencyCode = "USD"; return f }()

    /// "R$ 4.629,64" or "US$ 120.00"
    /// One rounding rule for every budget percentage (78.7% shows as 79%).
    public static func percent(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))%" }

    public static func money(_ v: Double?, _ currency: String? = "BRL") -> String {
        guard let v else { return "" }
        if currency == "USD" { return "US" + (usd.string(from: NSNumber(value: v)) ?? "$\(v)") }
        return (brl.string(from: NSNumber(value: v)) ?? "R$ \(v)").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    public static func time(_ hhmm: String?) -> String { hhmm.map { String($0.prefix(5)) } ?? "" }

    public static func fileSize(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
}

public extension TripFull {
    var days: [String] { Fmt.days(from: trip.startDate, to: trip.endDate) }

    /// Plans on a day, by time. Stays and car rentals also show on the days they span.
    func items(on day: String) -> [Item] {
        items.filter { i in
            guard i.status != .cancelled, let s = i.startDate else { return false }
            if s == day { return true }
            if (i.kind == .hotel || i.kind == .car), let e = i.endDate { return s < day && day <= e }
            return false
        }.sorted { ($0.startDate == day ? ($0.startTime ?? "99") : "00") < ($1.startDate == day ? ($1.startTime ?? "99") : "00") }
    }

    /// The first day of the trip that is today or later, or the first day.
    func currentDay(now: Date = Date()) -> String? {
        let t = Fmt.today(now)
        return days.first { $0 >= t } ?? days.first
    }

    /// Next booked or planned things from today.
    func upcoming(limit: Int = 3, now: Date = Date()) -> [Item] {
        let t = Fmt.today(now)
        return items.filter { $0.kind != .note && $0.status != .cancelled && ($0.startDate ?? "") >= t }
            .sorted { (($0.startDate ?? "") + ($0.startTime ?? "")) < (($1.startDate ?? "") + ($1.startTime ?? "")) }
            .prefix(limit).map { $0 }
    }

    var bookings: [Item] { items.filter { $0.kind.isBooking && $0.status != .cancelled }.sorted { ($0.startDate ?? "~") < ($1.startDate ?? "~") } }

    var warningCount: Int { travellers.flatMap(\.documents).reduce(0) { $0 + ($1.warnings?.count ?? 0) } }

    var openTasks: [TripTask] { tasks.filter { !$0.done } }
}
