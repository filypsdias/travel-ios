import XCTest
@testable import TravelKit

final class TripRatesTests: XCTestCase {
    func full(_ extra: String, currency: String = "USD", shopping: String = "[]") throws -> TripFull {
        try Coders.decoder.decode(TripFull.self, from: Data(#"{"trip":{"id":5,"title":"Rio","currency":"\#(currency)"},"members":[],"items":[],"photos":[],"travellers":[],"tasks":[],"shopping":\#(shopping)\#(extra)}"#.utf8))
    }
    let list = #"""
    [{"id":1,"title":"A","price":500,"currency":"BRL","bought":false},{"id":2,"title":"B","price":60,"currency":"USD","qty":2,"bought":false},
     {"id":3,"title":"C","price":80,"currency":"EUR","bought":false},{"id":4,"title":"D","price":900,"currency":"JPY","bought":false}]
    """#

    func testEverythingInTheTripsCurrency() throws {
        let f = try full(#","rates":{"to":"USD","quoted":"2026-12-23","rates":{"BRL":0.18,"EUR":1.1}}"#, shopping: list)
        XCTAssertEqual(f.exchange.rates["BRL"], 0.18, "Currency codes survive the decoder")
        XCTAssertEqual(f.toBuy.total, 298, "90 + 120 + 88, and no IOF outside reais")
        XCTAssertEqual(f.toBuy.unconverted, [CurrencySum(currency: "JPY", amount: 900)])
        XCTAssertEqual(f.toBuy.count, 4)
        XCTAssertEqual(f.exchange.currencies, ["USD", "EUR", "BRL"], "An expense can be in what has a rate")
    }

    func testAnOlderServer() throws {
        let fx = #","fx":{"rate":5,"quoted":"2026-12-23"}"#
        XCTAssertEqual(try full(fx, currency: "BRL").exchange.convert(100, from: "USD"), 517.5)
        XCTAssertNil(try full(fx, currency: "BRL").exchange.convert(100, from: "EUR"))
        XCTAssertNil(try full(fx).exchange.convert(100, from: "BRL"), "The dollar in reais isn't used on a trip in dollars")
        XCTAssertNil(try full(#","fx":null"#, currency: "BRL").exchange.convert(100, from: "USD"))
        XCTAssertEqual(try full("", currency: "BRL").exchange.currencies, ["BRL"])
    }

    func testNeverAGuess() throws {
        let r = TripRates(to: "BRL", rates: ["USD": 0, "EUR": 6])
        XCTAssertNil(r.convert(10, from: "USD"), "A zero rate is no rate")
        XCTAssertEqual(r.convert(10, from: "BRL"), 10)
        XCTAssertEqual(r.convert(10, from: "EUR"), 62.1)
        XCTAssertEqual(r.convert(10, from: "EUR", iof: false), 60)
        XCTAssertEqual(TripRates(to: "JPY", rates: ["USD": 151.33]).convert(10, from: "USD"), 1513, "Yen have no cents")
        // Rates into another currency than the trip's (it was just changed) aren't used.
        XCTAssertNil(try full(#","rates":{"to":"BRL","rates":{"EUR":6}}"#).exchange.convert(1, from: "EUR"))
    }

    func testAGoalsAcceptedThings() throws {
        let f = try full(#","rates":{"to":"USD","rates":{"EUR":1.1}}"#, shopping: #"""
        [{"id":1,"title":"A","price":10,"currency":"EUR","bought":true,"goal_id":7,"ai":"accepted"},{"id":2,"title":"B","price":5,"currency":"USD","bought":false,"goal_id":7,"ai":"accepted"},
         {"id":3,"title":"C","price":5,"currency":"USD","bought":false,"goal_id":7,"ai":"pending"},{"id":4,"title":"D","price":5,"currency":"GBP","bought":false,"goal_id":7,"ai":"accepted"},
         {"id":5,"title":"E","price":5,"currency":"USD","bought":false}]
        """#)
        XCTAssertEqual(f.cost(goal: 7).amount, 16)
        XCTAssertEqual(f.cost(goal: 7).unconverted, [CurrencySum(currency: "GBP", amount: 5)])
    }

    func testDemoConvertsExpenses() async throws {
        let demo = DemoService(), before = try await demo.budget(trip: 1).totalSpent ?? 0
        let rates = try await demo.trip(1).exchange
        XCTAssertEqual(rates.rate("USD") ?? 0, 5.42, accuracy: 1e-9)
        let b = try await demo.addExpense(trip: 1, ["title": .string("Tea"), "amount": .number(100), "currency": .string("EUR"), "payment": .string("card")])
        let want = try XCTUnwrap(rates.convert(100, from: "EUR"))
        XCTAssertEqual(b.expenses.first?.brl, want)
        XCTAssertEqual(b.totalSpent ?? 0, before + want, accuracy: 0.001)
        do { _ = try await demo.addExpense(trip: 1, ["title": .string("Tea"), "amount": .number(100), "currency": .string("THB")]); XCTFail("No rate") } catch let e as APIError { XCTAssertEqual(e.reason, "no_rate") }
        let after = try await demo.budget(trip: 1)
        XCTAssertEqual(after.expenses.count, b.expenses.count, "Nothing was saved without a rate")
    }
}
