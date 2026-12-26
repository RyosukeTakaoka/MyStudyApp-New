import XCTest
@testable import PlanShift

final class GoogleSignInTests: XCTestCase {
    /// PKCE の決まり（RFC 7636）にのっている見本と同じ答えになる
    func testChallengeMatchesTheStandardExample() {
        XCTAssertEqual(GoogleSignIn.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        XCTAssertGreaterThanOrEqual(GoogleSignIn.makeVerifier().count, 43)
        XCTAssertNotEqual(GoogleSignIn.makeVerifier(), GoogleSignIn.makeVerifier())
    }

    func testOnlyOurOwnLinkGivesACode() {
        XCTAssertEqual(GoogleSignIn.code(in: URL(string: "mystudyapp-v2://login?code=abc")!), "abc")
        XCTAssertNil(GoogleSignIn.code(in: URL(string: "mystudyapp-v2://login?error=access_denied")!))
        XCTAssertNil(GoogleSignIn.code(in: URL(string: "https://example.com/login?code=abc")!))
    }
}
