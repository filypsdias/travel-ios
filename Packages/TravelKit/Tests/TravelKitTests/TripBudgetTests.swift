import XCTest
@testable import TravelKit

final class TripBudgetTests: XCTestCase {
    func budget(_ json: String) throws -> BudgetData { try Coders.decoder.decode(BudgetData.self, from: Data(json.utf8)) }
    /// A trip in dollars with things priced in reais (5 to the dollar), a third currency and one without a rate.
    func trip(sunscreenBought: Bool = false, rates: String = #"{"to":"USD","rates":{"BRL":0.2,"EUR":1.25}}"#) throws -> TripFull {
        try Coders.decoder.decode(TripFull.self, from: Data(#"""
        {"trip":{"id":5,"title":"Rio","currency":"USD"},"members":[],"items":[],"photos":[],"travellers":[],"tasks":[],"rates":\#(rates),"shopping":[
         {"id":1,"title":"Sunscreen","price":50,"qty":2,"currency":"BRL","bought":\#(sunscreenBought)},
         {"id":2,"title":"Charger","price":80,"currency":"EUR","bought":false},
         {"id":3,"title":"Mine","price":500,"currency":"USD","bought":false,"private":true},
         {"id":4,"title":"Idea","price":500,"currency":"USD","bought":false,"ai":"pending"},
         {"id":5,"title":"Hat","currency":"USD","bought":false}]}
        """#.utf8))
    }
    func left(_ limit: Double, spent: Double, _ t: TripFull) -> Double {
        BudgetPace(BudgetData(categories: [], totalBudget: limit, totalSpent: spent, expenses: []), start: nil, end: nil, toBuy: t.toBuy.total).left()
    }

    func testShoppingInAnotherCurrencyComesOffTheBudgetOnce() throws {
        let open = try trip()
        XCTAssertEqual(open.toBuy.total, 120); XCTAssertEqual(open.toBuy.unpriced, 1)
        XCTAssertEqual(left(1500, spent: 600, open), 780)
        // Bought: from the list to the expenses, the same money left. Not bought after all: back again.
        let bought = try trip(sunscreenBought: true)
        XCTAssertEqual(bought.toBuy.total, 100)
        XCTAssertEqual(left(1500, spent: 620, bought), 780)
        XCTAssertEqual(left(1500, spent: 600, try trip()), 780)
        XCTAssertEqual(left(1600, spent: 600, open), 880)
    }

    func testARowsConvertedAmount() throws {
        let t = try trip(), x = t.exchange, s = try XCTUnwrap(t.shopping)
        XCTAssertEqual(s[0].cost(in: x), 20); XCTAssertEqual(s[1].cost(in: x), 100)
        XCTAssertNil(s[4].cost(in: x)); XCTAssertFalse(s[4].isPriced)
        let none = try trip(rates: #"{"to":"USD","rates":{"EUR":1.25}}"#)
        XCTAssertNil(none.shopping![0].cost(in: none.exchange), "No rate: never one to one")
        XCTAssertEqual(none.toBuy.unconverted, [CurrencySum(currency: "BRL", amount: 100)])
        XCTAssertEqual(none.toBuy.total, 100)
        // The other way round, with the tax on a trip in reais.
        XCTAssertEqual(ShopItem(id: 1, title: "A", price: 10, currency: "USD", qty: 3, bought: false).cost(in: TripRates(to: "BRL", rates: ["USD": 5])), 155.25)
    }

    func testTheDrawingStopsAtTheWholeBudget() {
        func pace(_ limit: Double?, _ spent: Double, _ toBuy: Double) -> BudgetPace {
            BudgetPace(BudgetData(categories: [], totalBudget: limit, totalSpent: spent, expenses: []), start: nil, end: nil, toBuy: toBuy)
        }
        XCTAssertEqual(pace(1000, 500, 250).bar.spent, 0.5); XCTAssertEqual(pace(1000, 500, 250).bar.toBuy, 0.25)
        let over = pace(1000, 800, 500)
        XCTAssertEqual(over.bar.spent + over.bar.toBuy, 1, accuracy: 1e-9); XCTAssertEqual(over.over, 300); XCTAssertEqual(over.left(), -300)
        XCTAssertEqual(pace(1000, 2000, 5).bar.spent, 1); XCTAssertEqual(pace(1000, 2000, 5).bar.toBuy, 0)
        XCTAssertEqual(pace(1000, 900, 100).left(), 0); XCTAssertEqual(pace(1000, 900, 100).over, 0)
        XCTAssertEqual(pace(nil, 900, 100).bar.spent, 0)
    }

    func testWhichLimitItIs() throws {
        let own = try budget(#"{"categories":[{"id":"food","budget":300,"spent":0}],"expenses":[],"total_budget":1500,"overall":1500}"#)
        XCTAssertEqual(own.tripLimit, 1500); XCTAssertFalse(own.categoriesOnly)
        let sum = try budget(#"{"categories":[{"id":"food","budget":300,"spent":0},{"id":"hotels","budget":700,"spent":0},{"id":"other","budget":null,"spent":0}],"expenses":[],"total_budget":1000,"overall":null}"#)
        XCTAssertNil(sum.tripLimit); XCTAssertTrue(sum.categoriesOnly)
        XCTAssertEqual(sum.limits(total: 1200), ["total": .number(1200), "food": .number(300), "hotels": .number(700)], "Every category's limit is kept")
        XCTAssertEqual(try budget(#"{"categories":[{"id":"food","budget":300,"spent":0}],"expenses":[],"total_budget":1500}"#).tripLimit, 1500, "An older server")
        let none = try budget(#"{"categories":[],"expenses":[],"total_budget":0}"#)
        XCTAssertNil(none.tripLimit); XCTAssertFalse(none.categoriesOnly)
    }

    func testTheDraft() throws {
        let own = BudgetDraft(try budget(#"{"categories":[],"expenses":[],"total_budget":1500,"overall":1500}"#))
        XCTAssertEqual(own.text, "1500"); XCTAssertEqual(own.total, 1500); XCTAssertNil(own.fromCategories)
        var d = BudgetDraft(try budget(#"{"categories":[{"id":"food","budget":300,"spent":0}],"expenses":[],"total_budget":300,"overall":null}"#))
        XCTAssertEqual(d.text, ""); XCTAssertEqual(d.fromCategories, 300); XCTAssertEqual(d.preview, 300); XCTAssertNil(d.total); XCTAssertFalse(d.invalid)
        for bad in ["0", "-5", "abc", "0.001"] { d.text = bad; XCTAssertNil(d.total, bad); XCTAssertTrue(d.invalid, bad); XCTAssertNil(d.preview, bad) }
        d.text = "1600.50"; XCTAssertEqual(d.total, 1600.5); XCTAssertEqual(d.preview, 1600.5)
        XCTAssertNil(BudgetDraft(nil).total)
    }

    func testDemoSavesTheLimitAndKeepsTheCategories() async throws {
        let demo = DemoService(), before = try await demo.budget(trip: 1)
        let b = try await demo.setBudget(trip: 1, before.limits(total: 60_000))
        XCTAssertEqual(b.tripLimit, 60_000); XCTAssertEqual(b.totalBudget, 60_000)
        XCTAssertEqual(b.categories.map(\.budget), before.categories.map(\.budget)); XCTAssertEqual(b.totalSpent, before.totalSpent)
        let shared = try await demo.trips().first { $0.role == .viewer }
        do { _ = try await demo.setBudget(trip: try XCTUnwrap(shared).id, ["total": .number(1)]); XCTFail("A viewer") } catch let e as APIError { XCTAssertEqual(e.status, 403) }
    }
}
