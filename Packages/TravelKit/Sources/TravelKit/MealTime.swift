import Foundation

/// The time a restaurant is offered at, from the meal the person asked for ("Lunch in Belém"), in the app's languages.
/// The website has the same list (web/src/trip/mealTime.ts).
public enum MealTime {
    static let meals: [(hour: Int, minute: Int, words: String)] = [
        (9, 0, "breakfast|cafe da manha|pequeno[- ]almoco|desayun|petit[- ]dejeuner|fruhstuck|colazione|朝食|朝ごはん|モーニング|早餐|早饭"),
        (11, 0, "brunch|ブランチ|早午餐"),
        (12, 30, "lunch|midday meal|almoc|almuerz|almorz|comida (?:del |de |al )?medio ?dia|dejeuner|repas de midi|mittagessen|mittagstisch|(?:zu |am )mittag|pranz|昼食|昼ごはん|お昼|ランチ|午餐|午饭"),
        (19, 0, "dinner|supper|jantar|cena|diner|abendessen|夕食|夕飯|晩ごはん|夜ごはん|ディナー|晚餐|晚饭"),
    ]
    /// The first meal named, or nil when none is.
    public static func of(_ text: String?) -> (hour: Int, minute: Int)? {
        // Kana keep their marks (ご), so the words match as written.
        let s = String((text ?? "").decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300...0x36f).contains($0.value) }.map(Character.init))
            .precomposedStringWithCanonicalMapping.lowercased()
        // Whole-word starts for the Latin ones: "escena" isn't "cena".
        return meals.compactMap { m in s.range(of: "(?<![a-z])(?:\(m.words))", options: .regularExpression).map { (at: $0.lowerBound, m: m) } }
            .min { $0.at < $1.at }.map { ($0.m.hour, $0.m.minute) }
    }

    /// The time to offer on a day for a restaurant. A meal the person named wins. Otherwise dinner, unless the day already
    /// has a meal within two hours of it; then lunch, then breakfast, by the same rule, and dinner when all three are taken.
    public static func offered(named: (hour: Int, minute: Int)?, day items: [Item]) -> (hour: Int, minute: Int) {
        if let named { return named }
        let taken = items.filter { $0.kind == .food && $0.status != .cancelled }.compactMap(\.startTime).map(PlanTime.minutes)
        return [(19, 0), (12, 30), (9, 0)].first { slot in !taken.contains { abs($0 - (slot.0 * 60 + slot.1)) < 120 } } ?? (19, 0)
    }
}
