import Foundation
import XCTest
@testable import TravelKit

/// QA B4: the same amounts as the web parser (test/amount.test.mjs).
final class AmountTests: XCTestCase {
    func testAmountsAsPeopleTypeThem() {
        let en = Locale(identifier: "en_GB"), pt = Locale(identifier: "pt_BR"), fr = Locale(identifier: "fr_FR"), de = Locale(identifier: "de_DE")
        let cases: [(String, Locale, Double)] = [
            ("1,850.50", en, 1850.5), ("1850.50", en, 1850.5), ("1850", en, 1850), ("1.850,50", pt, 1850.5), ("1.850,50", en, 1850.5),
            ("1.850", pt, 1850), ("1,850", en, 1850), ("1850,5", en, 1850.5), ("US$ 1,850", en, 1850), ("R$ 1.234,56", pt, 1234.56),
            ("1 850,50", fr, 1850.5), ("0,99", de, 0.99), ("1.000.000", en, 1_000_000), ("€12", fr, 12), ("12 USD", en, 12), ("79.50", pt, 79.5),
            ("1,850.50", pt, 1850.5), ("1850.50", de, 1850.5),
        ]
        for (s, l, want) in cases { XCTAssertEqual(Amount.parse(s, locale: l), want, "\(s) in \(l.identifier)") }
        for s in ["abc", "12abc", "1,85,0", "", "  ", "1.2.3,4,5"] { XCTAssertNil(Amount.parse(s, locale: en), s) }
    }

    func testAmountsRoundTripThroughTheField() {
        for id in ["en_GB", "pt_BR", "pt_PT", "es_419", "es_ES", "fr_FR", "de_DE", "it_IT", "ja_JP", "zh_Hans"] {
            let l = Locale(identifier: id)
            for n in [0.99, 12, 1850.5, 123456.78] { XCTAssertEqual(Amount.parse(Amount.input(n, locale: l), locale: l), n, "\(n) in \(id)") }
        }
    }
}
