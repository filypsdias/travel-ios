import XCTest
@testable import TravelKit

final class BudgetPaceTests: XCTestCase {
    func pace(_ budget: Double?, _ spent: Double, _ today: String, start: String? = "2027-04-22", end: String? = "2027-04-28") -> BudgetPace {
        BudgetPace(BudgetData(categories: [], totalBudget: budget, totalSpent: spent, expenses: []), start: start, end: end, today: today)
    }
    func testDaysCountToday() {
        XCTAssertEqual(pace(5000, 3800, "2027-04-25").days, 4)
        XCTAssertEqual(pace(5000, 3800, "2027-04-25").perDay(), 300)
        XCTAssertEqual(pace(5000, 3800, "2027-01-01").days, 7, "before it starts: the whole trip")
        XCTAssertEqual(pace(5000, 3800, "2027-04-28").days, 1)
    }
    func testAfterTheTripAndWithoutDates() {
        let p = pace(5000, 3800, "2027-04-29")
        XCTAssertNil(p.days); XCTAssertNil(p.perDay()); XCTAssertTrue(p.ended); XCTAssertEqual(p.left(), 1200)
        let q = pace(5000, 0, "2027-04-29", start: nil, end: nil)
        XCTAssertNil(q.days); XCTAssertFalse(q.ended)
    }
    func testTryingACost() {
        let p = pace(5000, 3800, "2027-04-25")
        XCTAssertEqual(p.left(after: 400), 800); XCTAssertEqual(p.perDay(after: 400), 200)
        XCTAssertEqual(p.left(after: 1400), -200); XCTAssertEqual(p.perDay(after: 1400), 0)
        XCTAssertEqual(p.step, 10); XCTAssertGreaterThanOrEqual(p.top, 1200)
        XCTAssertEqual(pace(600_000, 450_000, "2027-04-25").step, 1000)
        XCTAssertEqual(pace(10, 0, "2027-04-25").step, 1)
        XCTAssertFalse(pace(nil, 100, "2027-04-25").isSet)
        XCTAssertGreaterThan(pace(1000, 2000, "2027-04-25").top, 0, "already over: the slider still moves")
    }
    func testTheShoppingListComesOffWhatsLeft() {
        let b = BudgetData(categories: [], totalBudget: 5000, totalSpent: 3800, expenses: [])
        let p = BudgetPace(b, start: "2027-04-22", end: "2027-04-28", today: "2027-04-25", toBuy: 400)
        XCTAssertEqual(p.left(), 800); XCTAssertEqual(p.perDay(), 200); XCTAssertEqual(p.left(after: 900), -100)
        XCTAssertEqual(p.spent, 3800, "Not spent yet")
    }
    func testReadsBookedPlans() throws {
        let b = try Coders.decoder.decode(BudgetData.self, from: Data(#"{"categories":[],"expenses":[],"offers":[{"id":4,"kind":"hotel","title":"Inn","price":90,"currency":"USD","start_date":null,"category":"hotels"}]}"#.utf8))
        XCTAssertEqual(b.offers?.count, 1)
    }
    /// Booked plans count before anyone adds them as expenses; one without a rate is named, never added.
    func testBookedPlansComeOffWhatsLeft() throws {
        let b = try Coders.decoder.decode(BudgetData.self, from: Data(#"{"categories":[],"expenses":[],"total_budget":5000,"total_spent":1000,"offers":[{"id":4,"price":200,"currency":"USD","converted":1000},{"id":5,"price":90,"currency":"XPF","converted":null},{"id":6,"price":10,"currency":"XPF","converted":null}]}"#.utf8))
        let p = BudgetPace(b, start: nil, end: nil, toBuy: 500)
        XCTAssertEqual(p.booked, 1000); XCTAssertEqual(p.left(), 2500)
        XCTAssertEqual(p.bar.spent, 0.2, accuracy: 0.001); XCTAssertEqual(p.bar.booked, 0.2, accuracy: 0.001); XCTAssertEqual(p.bar.toBuy, 0.1, accuracy: 0.001)
        XCTAssertEqual(b.uncounted(with: ToBuy([], rates: TripRates(to: "BRL", rates: [:]))), [CurrencySum(currency: "XPF", amount: 100)])
    }
}
