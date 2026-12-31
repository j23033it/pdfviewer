import Foundation

public enum GoogleOAuthHelper {
    public enum Failure: Error { case invalidClient, invalidCallback, denied(String) }

    public static func grantsDriveAccess(_ scope: String?) -> Bool {
        scope?.split(separator: " ").contains("https://www.googleapis.com/auth/drive.file") == true
    }

    public static func isValid(_ id: String) -> Bool {
        id.range(of: #"^[0-9]+-[a-zA-Z0-9-]+\.apps\.googleusercontent\.com\z"#,
                 options: .regularExpression) != nil
    }

    public static func scheme(_ id: String) throws -> String {
        guard isValid(id) else { throw Failure.invalidClient }
        return id.split(separator: ".").reversed().joined(separator: ".")
    }

    public static func redirectURI(_ id: String) throws -> String {
        try scheme(id) + ":/oauth2redirect/google"
    }

    public static func authorizationURL(clientID: String, challenge: String, state: String) throws -> URL {
        var url = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        let params = ["client_id": clientID, "redirect_uri": try redirectURI(clientID),
                      "response_type": "code", "code_challenge": challenge, "code_challenge_method": "S256",
                      "state": state, "access_type": "offline", "prompt": "consent",
                      "scope": "openid email profile https://www.googleapis.com/auth/drive.file"]
        url.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let result = url.url else { throw Failure.invalidClient }
        return result
    }

    public static func code(from url: URL, clientID: String, state: String) throws -> String {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw Failure.invalidCallback }
        let items = parts.queryItems ?? []
        parts.query = nil
        func values(_ name: String) -> [String] { items.filter { $0.name == name }.map { $0.value ?? "" } }
        guard parts.string == (try redirectURI(clientID)), !state.isEmpty, values("state") == [state] else {
            throw Failure.invalidCallback
        }
        if let error = values("error").first { throw Failure.denied(error) }
        guard values("code").count == 1, let code = values("code").first, !code.isEmpty else {
            throw Failure.invalidCallback
        }
        return code
    }
}
