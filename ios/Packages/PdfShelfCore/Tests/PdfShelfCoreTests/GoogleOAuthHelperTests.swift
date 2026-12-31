import Foundation
import XCTest
import PdfShelfCore

final class GoogleOAuthHelperTests: XCTestCase {
    let id = "1234567890-xxxx.apps.googleusercontent.com"

    func testAuthorization() throws {
        XCTAssertEqual(try GoogleOAuthHelper.scheme(id), "com.googleusercontent.apps.1234567890-xxxx")
        XCTAssertThrowsError(try GoogleOAuthHelper.scheme("bad.apps.googleusercontent.com"))
        XCTAssertFalse(GoogleOAuthHelper.isValid("$(GOOGLE_OAUTH_CLIENT_ID)"))
        let url = try GoogleOAuthHelper.authorizationURL(clientID: id, challenge: "pkce", state: "random")
        XCTAssertEqual(url.host, "accounts.google.com")
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let params = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(params["redirect_uri"], "com.googleusercontent.apps.1234567890-xxxx:/oauth2redirect/google")
        XCTAssertEqual(params["code_challenge"], "pkce")
        XCTAssertEqual(params["code_challenge_method"], "S256")
        XCTAssertEqual(params["access_type"], "offline")
        XCTAssertEqual(params["prompt"], "consent")
        XCTAssertEqual(params["state"], "random")
        XCTAssertEqual(params["scope"], "openid email profile https://www.googleapis.com/auth/drive.file")
    }

    func testCallback() throws {
        let base = try GoogleOAuthHelper.redirectURI(id)
        func parse(_ query: String) throws -> String {
            try GoogleOAuthHelper.code(from: XCTUnwrap(URL(string: base + query)), clientID: id, state: "abc")
        }
        XCTAssertEqual(try parse("?code=a%2Fb&state=abc"), "a/b")
        XCTAssertThrowsError(try parse("?code=a&state=wrong"))
        XCTAssertThrowsError(try parse("?code=a&state=abc&state=wrong"))
        XCTAssertThrowsError(try parse("?error=access_denied&state=abc"))
        XCTAssertThrowsError(try parse("/wrong?code=a&state=abc"))
    }

    func testDrivePermissionRequiresExactScope() {
        XCTAssertFalse(GoogleOAuthHelper.grantsDriveAccess(nil))
        XCTAssertFalse(GoogleOAuthHelper.grantsDriveAccess("openid email"))
        XCTAssertFalse(GoogleOAuthHelper.grantsDriveAccess("https://www.googleapis.com/auth/drive.file.other"))
        XCTAssertTrue(GoogleOAuthHelper.grantsDriveAccess("openid https://www.googleapis.com/auth/drive.file email"))
    }
}
