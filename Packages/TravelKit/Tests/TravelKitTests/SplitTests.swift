import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import TravelKit

final class SplitTests: XCTestCase {
    let people = [SplitPerson(id: 10, name: "Alex", userId: 1, splitOut: false, paid: 0, share: 0, balance: 0), SplitPerson(id: 11, name: "Maria", userId: 2, splitOut: false, paid: 0, share: 0, balance: 0),
                  SplitPerson(id: 12, name: "Rosa", userId: nil, splitOut: true, paid: 0, share: 0, balance: 0)]
    var info: SplitInfo { SplitInfo(on: true, mode: .equal, people: people, transfers: [], settlements: [], unassigned: 0) }

    /// The server's own cases (travel test/split.test.mjs): every split adds up, and the odd cent lands on the same person.
    func testPartsAddUp() {
        func w(_ v: [(Int, Double)]) -> [ExpenseShare] { v.map { ExpenseShare(travellerId: $0.0, weight: $0.1) } }
        XCTAssertEqual(SplitMath.shareOut(10_000, w([(1, 1), (2, 1), (3, 1)]), payer: 1), [1: 3334, 2: 3333, 3: 3333])
        XCTAssertEqual(SplitMath.shareOut(10_000, w([(1, 1), (2, 1), (3, 1)]), payer: 9), [1: 3334, 2: 3333, 3: 3333])
        XCTAssertEqual(SplitMath.shareOut(24_000, w([(1, 2), (2, 1)]), payer: 1), [1: 16_000, 2: 8000])
        XCTAssertEqual(SplitMath.shareOut(100, w([(1, 0.5), (2, 1), (3, 1)]), payer: 9).values.reduce(0, +), 100)
        XCTAssertEqual(SplitMath.shareOut(100, [], payer: 1), [:])
        XCTAssertEqual(SplitMath.units(1000, "JPY"), 1000)
        XCTAssertEqual(SplitMath.units(19.99, "BRL"), 1999)
    }

    func testDraftStartsAsUsualAndSaysWhatIsMissing() {
        var d = SplitDraft(info, me: 1)
        XCTAssertEqual(d.paidBy, 10)
        XCTAssertEqual(d.picks, [10, 11], "Rosa is left out by default")
        XCTAssertEqual(d.parts(240, "BRL"), [10: 120, 11: 120])
        XCTAssertNil(d.problem(240, "BRL"))
        XCTAssertEqual(d.body, ["paid_by": 10, "split": "equal", "shares": .array([["traveller_id": 10, "weight": 1], ["traveller_id": 11, "weight": 1]])])
        d.picks = []
        XCTAssertEqual(d.problem(240, "BRL"), .needPeople)
        d.mode = .shares; d.weights = [10: 2, 11: 1, 12: 0]
        XCTAssertEqual(d.parts(240, "BRL"), [10: 160, 11: 80])
        d.mode = .exact; d.exact = [10: "100", 11: "120.50"]
        XCTAssertEqual(d.problem(240, "BRL"), .mustAdd)
        XCTAssertEqual(d.left(240, "BRL"), 19.5)
        d.exact[12] = "19.50"
        XCTAssertNil(d.problem(240, "BRL"))
        d.exact[12] = "20"
        XCTAssertEqual(d.left(240, "BRL"), -0.5)
        d.mode = .me
        XCTAssertNil(d.problem(240, "BRL"))
        XCTAssertEqual(d.body["shares"], .array([]))
        d.paidBy = nil
        XCTAssertEqual(d.problem(240, "BRL"), .needPayer)
    }

    func testAnOldExpenseOpensAsItWasSaved() {
        var e = Expense(id: 1, category: "food", title: "Dinner", date: nil, amount: 90, currency: "BRL", payment: nil, brl: 90, notes: nil, createdByName: nil, createdBy: 2)
        XCTAssertEqual(SplitDraft(info, me: 1, expense: e).paidBy, 11, "never split: paid by whoever added it")
        XCTAssertEqual(e.parts(in: info, currency: "BRL").map(\.amount), [45, 45])
        e.split = "shares"; e.paidBy = 10; e.shares = [ExpenseShare(travellerId: 10, weight: 1), ExpenseShare(travellerId: 12, weight: 0.5)]
        let d = SplitDraft(info, me: 1, expense: e)
        XCTAssertEqual(d.mode, .shares); XCTAssertEqual(d.weights, [10: 1, 11: 0, 12: 0.5])
        e.split = "exact"; e.shares = [ExpenseShare(travellerId: 11, weight: 90)]
        XCTAssertEqual(SplitDraft(info, me: 1, expense: e).exact.keys.sorted(), [11])
        e.split = "equal"; e.shares = [ExpenseShare(travellerId: 12, weight: 1)]
        XCTAssertEqual(SplitDraft(info, me: 1, expense: e).picks, [12])
    }

    func testReadsTheServersBalances() throws {
        let b = try Coders.decoder.decode(BudgetData.self, from: Data(#"""
        {"currency":"BRL","split":{"on":true,"mode":"equal","people":[{"id":10,"name":"Alex","user_id":1,"split_out":false,"paid":240,"share":120,"balance":120},{"id":11,"name":"Maria","user_id":null,"split_out":false,"paid":0,"share":120,"balance":-120}],
         "transfers":[{"from":11,"to":10,"amount":120}],"settlements":[{"id":4,"from_id":11,"to_id":10,"amount":20.5,"date":"2027-04-24","created_by":2,"created_at":"2027-04-24T10:00:00Z"}],"unassigned":1},
         "categories":[],"total_budget":null,"overall":null,"categories_budget":0,"total_spent":240,"offers":[],
         "expenses":[{"id":1,"trip_id":3,"category":"food","title":"Dinner","date":"2027-04-24","amount":240,"currency":"BRL","brl":240,"paid_by":10,"split":"equal","created_by":1,"shares":[{"traveller_id":10,"weight":1},{"traveller_id":11,"weight":1}]}]}
        """#.utf8))
        let s = try XCTUnwrap(b.split)
        XCTAssertEqual(s.transfers, [SplitTransfer(from: 11, to: 10, amount: 120)])
        XCTAssertEqual(s.settlements.first?.amount, 20.5); XCTAssertEqual(s.unassigned, 1)
        XCTAssertEqual(b.expenses[0].parts(in: s, currency: "BRL").map(\.amount), [120, 120])
        XCTAssertNil(try Coders.decoder.decode(BudgetData.self, from: Data(#"{"categories":[],"expenses":[]}"#.utf8)).split, "an older server")
    }

    func testReadsAPixPaymentAndARefusal() throws {
        struct Box: Decodable { var pix: PixPay }
        let p = try Coders.decoder.decode(Box.self, from: Data(#"""
        {"pix":{"from":11,"to":10,"amount":120.5,"mine":false,"state":"ready","recipient":"Alex Demo","key":"a•••@example.com","code":"000201","qr":"<svg/>"}}
        """#.utf8)).pix
        XCTAssertEqual(p.state, .ready); XCTAssertEqual(p.amount, 120.5); XCTAssertEqual(p.code, "000201")
        let none = try Coders.decoder.decode(Box.self, from: Data(#"{"pix":{"from":11,"to":10,"amount":1,"mine":true,"state":"no_key","recipient":null,"key":null,"code":null,"qr":null}}"#.utf8)).pix
        XCTAssertEqual(none.state, .noKey); XCTAssertNil(none.code)
        let res = try XCTUnwrap(HTTPURLResponse(url: XCTUnwrap(URL(string: "https://example.com")), statusCode: 409, httpVersion: nil, headerFields: nil))
        XCTAssertThrowsError(try LiveService.check(Data(#"{"error":"Changed","code":"balance_changed","amount":50}"#.utf8), res)) {
            XCTAssertEqual(($0 as? APIError)?.reason, "balance_changed"); XCTAssertEqual(($0 as? APIError)?.amount, 50)
        }
    }

    func testTheDemoTripPaysWithPix() async throws {
        let demo = DemoService()
        let budget = try await demo.budget(trip: 1)
        let t = try XCTUnwrap(budget.split?.transfers.first)
        let pay = try await demo.pixPay(trip: 1, from: t.from, to: t.to)
        XCTAssertEqual(pay.state, .ready); XCTAssertFalse(pay.mine); XCTAssertEqual(pay.amount, t.amount)
        var key = try await demo.pixKey(); XCTAssertNil(key)
        key = try await demo.savePixKey(PixKey(kind: .email, key: "alex@example.com", name: "Alex Demo")); XCTAssertEqual(key?.kind, .email)
        try await demo.deletePixKey(); key = try await demo.pixKey(); XCTAssertNil(key)
        let body: Body = ["from_id": .number(Double(t.from)), "to_id": .number(Double(t.to)), "amount": .number(t.amount), "date": "2026-12-20"]
        var old = body; old["expected"] = .number(t.amount + 10)
        do { _ = try await demo.addSettlement(trip: 1, old); XCTFail("another balance was on screen") } catch let e as APIError { XCTAssertEqual(e.amount, t.amount) }
        var now = body; now["expected"] = .number(t.amount)
        let after = try await demo.addSettlement(trip: 1, now)
        XCTAssertEqual(after.split?.transfers, [])
        do { _ = try await demo.pixPay(trip: 1, from: t.from, to: t.to); XCTFail("nothing owed") } catch let e as APIError { XCTAssertEqual(e.reason, "balance_changed") }
    }

    func testTheDemoTripSplitsAndSettles() async throws {
        let demo = DemoService()
        var b = try await demo.budget(trip: 1)
        let first = try XCTUnwrap(b.split)
        XCTAssertEqual(first.people.reduce(0) { $0 + $1.balance }, 0, accuracy: 0.001)
        let t = try XCTUnwrap(first.transfers.first)
        XCTAssertEqual([t.from, t.to], [10, 11], "Maria paid more, so Alex owes")
        b = try await demo.addSettlement(trip: 1, ["from_id": .number(Double(t.from)), "to_id": .number(Double(t.to)), "amount": .number(t.amount), "date": "2026-12-20"])
        XCTAssertEqual(b.split?.transfers, [])
        b = try await demo.deleteSettlement(try XCTUnwrap(b.split?.settlements.first?.id))
        XCTAssertEqual(b.split?.transfers, [t])
        let spent = b.totalSpent ?? 0
        b = try await demo.addExpense(trip: 1, ["title": "Dinner", "amount": 100, "currency": "BRL", "category": "food", "paid_by": 10, "split": "me", "shares": .array([])])
        XCTAssertEqual(b.split?.transfers, [t], "only Alex's own: nobody owes more")
        let id = b.expenses[0].id
        b = try await demo.updateExpense(id, ["amount": 200, "currency": "BRL", "split": "equal", "paid_by": 11, "shares": .array([["traveller_id": 10, "weight": 1], ["traveller_id": 11, "weight": 1]])])
        XCTAssertEqual(b.split?.transfers.first?.amount ?? 0, t.amount + 100, accuracy: 0.001)
        b = try await demo.deleteExpense(id)
        XCTAssertEqual(b.totalSpent ?? 0, spent, accuracy: 0.001)
    }
}
