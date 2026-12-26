import XCTest
@testable import PlanShift

final class WebSignInTests: XCTestCase {
    /// PKCE の決まり（RFC 7636）にのっている見本と同じ答えになる
    func testChallengeMatchesTheStandardExample() {
        XCTAssertEqual(WebSignIn.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        XCTAssertGreaterThanOrEqual(WebSignIn.makeVerifier().count, 43)
        XCTAssertNotEqual(WebSignIn.makeVerifier(), WebSignIn.makeVerifier())
    }

    func testOnlyOurOwnLinkGivesACode() {
        XCTAssertEqual(WebSignIn.code(in: URL(string: "mystudyapp-v2://login?code=abc")!), "abc")
        XCTAssertNil(WebSignIn.code(in: URL(string: "mystudyapp-v2://login?error=access_denied")!))
        XCTAssertNil(WebSignIn.code(in: URL(string: "https://example.com/login?code=abc")!))
    }
}
