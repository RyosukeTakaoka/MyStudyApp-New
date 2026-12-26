import XCTest
@testable import PlanShift

final class GoogleSignInTests: XCTestCase {
    /// PKCE の決まり（RFC 7636）にのっている見本と同じ答えになる
    func testChallengeMatchesTheStandardExample() {
        XCTAssertEqual(AccountAPI.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        XCTAssertGreaterThanOrEqual(AccountAPI.makeVerifier().count, 43)
        XCTAssertNotEqual(AccountAPI.makeVerifier(), AccountAPI.makeVerifier())
    }

    func testOnlyOurOwnLinkGivesACode() {
        XCTAssertEqual(AccountAPI.code(in: URL(string: "mystudyapp-v2://login?code=abc")!), "abc")
        XCTAssertNil(AccountAPI.code(in: URL(string: "mystudyapp-v2://login?error=access_denied")!))
        XCTAssertNil(AccountAPI.code(in: URL(string: "https://example.com/login?code=abc")!))
    }
}
