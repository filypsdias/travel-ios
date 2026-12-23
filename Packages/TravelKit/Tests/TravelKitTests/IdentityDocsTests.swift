import XCTest
@testable import TravelKit

/// Passports, visas and the like: neither shown nor offered until the server says it keeps them.
final class IdentityDocsTests: XCTestCase {
    override func setUp() { UserDefaults.standard.removeObject(forKey: IdentityDocs.key) }
    override func tearDown() { UserDefaults.standard.removeObject(forKey: IdentityDocs.key) }

    private func traveller() throws -> Traveller {
        let json = #"{"id":3,"name":"A","sort":0,"user_id":7,"documents":[{"id":1,"kind":"passport","status":"have","expires":"2031-01-01"},"#
            + #"{"id":2,"kind":"visa","status":"todo"},{"id":4,"kind":"insurance","status":"have"},{"id":5,"kind":"other","label":"Car rental","status":"have"}]}"#
        return try Coders.decoder.decode(Traveller.self, from: Data(json.utf8))
    }

    func testOffByDefault() throws {
        XCTAssertFalse(IdentityDocs.on)
        XCTAssertEqual(DocKind.offered, [.insurance, .other])
        let t = try traveller()
        XCTAssertEqual(t.userId, 7)
        XCTAssertEqual(t.documents.map(\.id), [4, 5], "Also for a trip saved on the phone before the switch")
    }

    func testOnWhenTheServerSaysSo() throws {
        IdentityDocs.on = true
        XCTAssertEqual(DocKind.offered, DocKind.allCases)
        XCTAssertEqual(try traveller().documents.count, 4)
    }

    func testMe() throws {
        let user = #""user":{"id":1,"email":"a@example.com","name":"A","is_admin":false,"has_password":true}"#
        XCTAssertNil(try Coders.decoder.decode(Me.self, from: Data("{\(user)}".utf8)).identityDocuments, "A server that doesn't know the switch")
        XCTAssertEqual(try Coders.decoder.decode(Me.self, from: Data("{\(user),\"identity_documents\":true}".utf8)).identityDocuments, true)
    }

    func testDemoHasNone() {
        XCTAssertFalse(DemoData.trip().travellers.flatMap(\.documents).contains { $0.kind.isIdentity })
    }
}
