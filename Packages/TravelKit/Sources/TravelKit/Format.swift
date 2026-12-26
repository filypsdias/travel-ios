import Foundation

/// Dates, money and the day-by-day grouping: trip dates in the phone's own time zone, words and number styles in the app's language.
public enum Fmt {
    /// The phone's time zone at launch (QA B6: never a fixed São Paulo). Trip dates are plain days, so any one zone used
    /// both ways keeps them; reminders are saved with this zone's name so they ring at the time picked.
    public static let tz = TimeZone.current
    /// The open trip's currency (TripModel sets it on load): amounts and new prices without their own currency are in it.
    /// Before any trip, the phone region's currency when the server accepts it, else dollars.
    nonisolated(unsafe) public static var currency = regionCurrency
    /// The phone region's currency when the server accepts it, else dollars: where a new trip starts.
    public static let regionCurrency = Locale.current.currencyCode.flatMap { Currencies.codes.contains($0) ? $0 : nil } ?? "USD"
    public static let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = tz; c.locale = Locale(identifier: "en_US_POSIX"); return c }()

    /// The language dates and amounts are written in. The app sets it from its own localization at launch.
    nonisolated(unsafe) public static var locale = Locale(identifier: "en_GB") { didSet { lock.withLock { cache.removeAll() } } }
    /// Words Fmt writes itself ("Dates to choose"), looked up in the app's strings. English while unset.
    nonisolated(unsafe) public static var text: (String) -> String = { $0 }

    nonisolated(unsafe) static var cache: [String: Formatter] = [:]
    static let lock = NSLock()
    /// One formatter per style and language, made on first use.
    static func cached<F: Formatter>(_ key: String, _ make: () -> F) -> F {
        lock.withLock {
            if let f = cache[key] as? F { return f }
            let f = make(); cache[key] = f; return f
        }
    }
    public static func formatter(template: String) -> DateFormatter {
        cached("d|" + template) { let f = DateFormatter(); f.calendar = calendar; f.timeZone = tz; f.locale = locale; f.setLocalizedDateFormatFromTemplate(template); return f }
    }
    nonisolated(unsafe) static let ymdF: DateFormatter = {
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = tz; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    static var dayMonth: DateFormatter { formatter(template: "dMMM") }
    static var weekdayDay: DateFormatter { formatter(template: "EEEdMMM") }
    static var weekdayLong: DateFormatter { formatter(template: "EEEEdMMMM") }
    static var weekdayShort: DateFormatter { formatter(template: "EEE") }

    public static func date(_ ymd: String?) -> Date? { ymd.flatMap { ymdF.date(from: String($0.prefix(10))) } }
    public static func ymd(_ d: Date) -> String { ymdF.string(from: d) }
    public static func short(_ ymd: String?) -> String { date(ymd).map { dayMonth.string(from: $0) } ?? "" }
    public static func weekdayDate(_ ymd: String?) -> String { date(ymd).map { weekdayDay.string(from: $0) } ?? "" }
    public static func longDate(_ ymd: String?) -> String { date(ymd).map { weekdayLong.string(from: $0) } ?? "" }
    public static func weekday(_ d: Date) -> String { weekdayShort.string(from: d) }
    // Just the number: the "d" template adds 日 in Japanese and Chinese, which clips the calendar badges.
    public static func dayNum(_ d: Date) -> String { String(calendar.component(.day, from: d)) }

    /// "22 Apr – 2 May"
    public static func range(_ a: String?, _ b: String?) -> String {
        switch (date(a), date(b)) {
        case let (s?, e?): return "\(dayMonth.string(from: s)) – \(dayMonth.string(from: e))"
        case let (s?, nil): return dayMonth.string(from: s)
        default: return text("Dates to choose")
        }
    }

    /// "May 2027" from "2027-05"; empty when it isn't a month.
    public static func monthYear(_ ym: String?) -> String {
        guard let ym, ym.count >= 7, let d = date(String(ym.prefix(7)) + "-15") else { return "" }
        return formatter(template: "MMMMyyyy").string(from: d)
    }

    /// The trip's dates; a trip that only has a month says "May 2027 · dates to set".
    public static func tripDates(_ a: String?, _ b: String?, month: String?) -> String {
        if date(a) == nil, !monthYear(month).isEmpty { return String(format: text("%@ · dates to set"), monthYear(month)) }
        return range(a, b)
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

    /// One rounding rule for every budget percentage (78.7% shows as 79%).
    public static func percent(_ fraction: Double) -> String {
        let f: NumberFormatter = cached("p") { let f = NumberFormatter(); f.numberStyle = .percent; f.locale = locale; f.maximumFractionDigits = 0; return f }
        return f.string(from: NSNumber(value: (fraction * 100).rounded() / 100)) ?? "\(Int((fraction * 100).rounded()))%"
    }

    /// The amount in the app's language: "R$ 4.629,64" in Portuguese, "R$4,629.64" in English, "4.629,64 R$" in German. Dollars always say US$.
    /// Without a currency, the open trip's (`Fmt.currency`).
    public static func money(_ v: Double?, _ currency: String? = nil) -> String {
        guard let v else { return "" }
        let code = currency ?? Fmt.currency
        let f: NumberFormatter = cached("m|" + code) {
            let f = NumberFormatter(); f.numberStyle = .currency; f.locale = locale; f.currencyCode = code
            if code == "USD" { f.currencySymbol = "US$" }
            return f
        }
        return (f.string(from: NSNumber(value: v)) ?? "\(code) \(v)").replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }

    /// A round amount without cents, for budgets, in the app language's own way: "$7,800" in English,
    /// "US$ 7.800" and "R$ 7.800" in Portuguese. The one format of every planner budget (travel #121).
    public static func wholeMoney(_ v: Double, _ currency: String? = nil) -> String {
        let code = currency ?? Fmt.currency
        let f: NumberFormatter = cached("w|" + code) {
            let f = NumberFormatter(); f.numberStyle = .currency; f.locale = locale; f.currencyCode = code; f.minimumFractionDigits = 0; f.maximumFractionDigits = 0
            return f
        }
        return (f.string(from: NSNumber(value: v.rounded())) ?? "\(code) \(Int(v))").replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }

    /// The symbol `wholeMoney` writes for a currency: "$" for dollars in English, "US$" in Portuguese, "R$" for reais.
    public static func currencySymbol(_ code: String) -> String {
        let f: NumberFormatter = cached("w|" + code) {
            let f = NumberFormatter(); f.numberStyle = .currency; f.locale = locale; f.currencyCode = code; f.minimumFractionDigits = 0; f.maximumFractionDigits = 0
            return f
        }
        return f.currencySymbol ?? code
    }

    /// A round amount without its currency, for the number beside the budget's currency picker: "7,800", "7.800".
    public static func wholeNumber(_ v: Double) -> String {
        let f: NumberFormatter = cached("n0") {
            let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = locale; f.maximumFractionDigits = 0; f.usesGroupingSeparator = true
            return f
        }
        return (f.string(from: NSNumber(value: v.rounded())) ?? "\(Int(v))").replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }

    public static func time(_ hhmm: String?) -> String { hhmm.map { String($0.prefix(5)) } ?? "" }

    public static func fileSize(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
}

public extension TripFull {
    var days: [String] { Fmt.days(from: trip.startDate, to: trip.endDate) }

    /// "#1", "#2"… for a trip that only has a month: the planner's plans keep their day number until the trip has dates.
    var numberedDays: [String] {
        guard days.isEmpty, let last = items.compactMap(\.day).max(), last >= 1 else { return [] }
        return (1...last).map { "#\($0)" }
    }

    /// The dates of the trip, or its numbered days while it has none.
    var planDays: [String] { days.isEmpty ? numberedDays : days }

    /// Plans on a day, by time. Stays and car rentals also show on the days they span. A numbered day ("#2") has the plans kept by that number.
    func items(on day: String) -> [Item] {
        if day.hasPrefix("#"), let n = Int(day.dropFirst()) {
            return items.filter { $0.status != .cancelled && $0.startDate == nil && $0.day == n }.sorted { ($0.startTime ?? "99") < ($1.startTime ?? "99") }
        }
        return items.filter { i in
            guard i.status != .cancelled, let s = i.startDate else { return false }
            if s == day { return true }
            if (i.kind == .hotel || i.kind == .car), let e = i.endDate { return s < day && day <= e }
            return false
        }.sorted { ($0.startDate == day ? ($0.startTime ?? "99") : "00") < ($1.startDate == day ? ($1.startTime ?? "99") : "00") }
    }

    /// The trip's cities ("New York, Philadelphia, Washington"), as the web app lists them. An older server doesn't say, so
    /// they're read from the text, where a country counts as a city.
    var cities: [String] {
        if let known = trip.cities, !known.isEmpty { return known }
        let s = trip.destinations ?? ""
        return s.replacingOccurrences(of: #"\s*(?:[,;&·→|]| and | e | y | et | und )\s*"#, with: "\u{1F}", options: .regularExpression)
            .split(separator: "\u{1F}").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The city each day is in (QA F-23), as on the web: the trip city its plans name most (a part of their location
    /// counts most), else the day before's; a day that moves on reads "New York → Philadelphia". One city named: that one.
    func dayCities(_ order: [String]? = nil) -> [String: String] {
        let cities = self.cities, low = cities.map { $0.lowercased() }
        let order = order ?? planDays
        guard !cities.isEmpty else { return [:] }
        func score(_ i: Item) -> [Int] {
            let segs = (i.location ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            let text = "\(i.location ?? "") \(i.address ?? "")".lowercased()
            return low.map { c in segs.contains(c) ? 2 : text.contains(c) ? 1 : 0 }
        }
        var found = Set<Int>()
        let best: [Int] = order.map { d in
            var total = low.map { _ in 0 }
            // A stay's last day is when it ends, not where the day is.
            for i in items(on: d) where !((i.kind == .hotel || i.kind == .car) && i.endDate == d && i.startDate != d) {
                for (k, v) in score(i).enumerated() { total[k] += v }
            }
            guard let top = total.max(), top > 0, let k = total.lastIndex(of: top) else { return -1 }
            found.insert(k)
            return k
        }
        var out: [String: String] = [:]
        // A day outside the trip's dates (the return flight landing at home) shows a city only when its own plans name one (QA N-7).
        func outside(_ d: String) -> Bool { (trip.startDate.map { d < $0 } ?? false) || (trip.endDate.map { d > $0 } ?? false) }
        if found.count < 2 {
            for (n, d) in order.enumerated() where !outside(d) || best[n] >= 0 { out[d] = cities[0] }
            return out
        }
        var prev = best.first { $0 >= 0 } ?? 0
        for (n, d) in order.enumerated() {
            if outside(d) && best[n] < 0 { continue }
            let k = best[n] >= 0 ? best[n] : prev
            out[d] = k != prev && n > 0 ? "\(cities[prev]) → \(cities[k])" : cities[k]
            prev = k
        }
        return out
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

    /// Warnings for the Trip tab's badge and the documents tiles. QA F-75: the passport and visa rows a new trip
    /// starts with don't count until someone fills one in, so a new trip has no badge.
    var warningCount: Int { travellers.flatMap(\.documents).filter { !$0.untouched }.reduce(0) { $0 + ($1.warnings?.count ?? 0) } }

    var openTasks: [TripTask] { tasks.filter { !$0.done } }
}
