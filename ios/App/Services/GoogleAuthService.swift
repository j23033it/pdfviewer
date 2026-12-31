import AuthenticationServices
import CryptoKit
import PdfShelfCore
import UIKit

enum GoogleAuthError: Error { case reauthenticationRequired, drivePermissionDenied }

private final class LoginCallback: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?

    init(_ continuation: CheckedContinuation<URL, Error>) { self.continuation = continuation }

    func finish(_ result: Result<URL, Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(with: result)
    }
}

@MainActor
final class GoogleAuthService: NSObject, ASWebAuthenticationPresentationContextProviding {
    private struct Tokens: Decodable {
        let scope: String?
        let access_token: String
        let refresh_token: String?
        let expires_in: Double
    }
    private struct Profile: Decodable { let email: String; let name: String? }
    enum Failure: Error { case otherAccount, authentication }
    private var browser: ASWebAuthenticationSession?
    private var refresh: Task<String, Error>?
    private(set) var session: GoogleAuthSession?
    private let bundledClientID: String? = {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "GoogleOAuthClientID") as? String else { return nil }
        let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return GoogleOAuthHelper.isValid(id) ? id : nil
    }()
    var hasBundledClientID: Bool { bundledClientID != nil }
    private(set) var clientID = ""
    private var sessionClientID = ""
    private let network = URLSession(configuration: .ephemeral)

    func restore() throws {
        guard PDFStorageManager.demoRoot == nil else { return }
        let savedID: String = try KeychainStore.read("clientID") ?? ""
        clientID = bundledClientID ?? savedID
        session = try KeychainStore.read("session")
        sessionClientID = session == nil ? "" : savedID
        if let session { UserDefaults.standard.set(session.email, forKey: "shelfOwner") }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .compactMap(\.keyWindow).first ?? UIWindow()
    }

    private func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    private func post(_ path: String, _ fields: [String: String]) async throws -> Data {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/" + path)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(fields.map {
            $0.key + "=" + ($0.value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
        }.joined(separator: "&").utf8)
        return try await send(request, refreshing: fields["grant_type"] == "refresh_token")
    }

    private func send(_ request: URLRequest, refreshing: Bool = false) async throws -> Data {
        guard PDFStorageManager.demoRoot == nil else { throw CancellationError() }
        let (data, response) = try await network.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            struct OAuthFailure: Decodable { let error: String }
            if let code = (try? JSONDecoder().decode(OAuthFailure.self, from: data))?.error,
               code == "invalid_grant" || (refreshing && ["unauthorized_client", "invalid_client"].contains(code)) {
                throw GoogleAuthError.reauthenticationRequired
            }
            throw Failure.authentication
        }
        return data
    }

    func signIn(_ id: String) async throws {
        guard PDFStorageManager.demoRoot == nil, browser == nil, session == nil else { throw Failure.authentication }
        let scheme = try GoogleOAuthHelper.scheme(id)
        let verifier = base64URL(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = UUID().uuidString
        let url = try GoogleOAuthHelper.authorizationURL(clientID: id, challenge: challenge, state: state)
        defer { browser = nil }
        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let callback = LoginCallback(continuation)
            let web = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { url, error in
                if let url { callback.finish(.success(url)) }
                else { callback.finish(.failure(error ?? Failure.authentication)) }
            }
            browser = web
            web.presentationContextProvider = self
            if !web.start() { callback.finish(.failure(Failure.authentication)) }
        }
        let code: String
        do { code = try GoogleOAuthHelper.code(from: callback, clientID: id, state: state) }
        catch GoogleOAuthHelper.Failure.denied("access_denied") { throw GoogleAuthError.drivePermissionDenied }
        let data = try await post("token", ["client_id": id, "code": code, "grant_type": "authorization_code",
                                            "code_verifier": verifier, "redirect_uri": try GoogleOAuthHelper.redirectURI(id)])
        let tokens = try JSONDecoder().decode(Tokens.self, from: data)
        guard GoogleOAuthHelper.grantsDriveAccess(tokens.scope) else {
            throw GoogleAuthError.drivePermissionDenied
        }
        guard let refreshToken = tokens.refresh_token else { throw Failure.authentication }
        var request = URLRequest(url: URL(string: "https://openidconnect.googleapis.com/v1/userinfo")!)
        request.setValue("Bearer " + tokens.access_token, forHTTPHeaderField: "Authorization")
        let profile = try JSONDecoder().decode(Profile.self, from: try await send(request))
        if let owner = UserDefaults.standard.string(forKey: "shelfOwner"), owner != profile.email {
            throw Failure.otherAccount
        }
        let value = GoogleAuthSession(accessToken: tokens.access_token, refreshToken: refreshToken,
                                      expiresAt: Date().addingTimeInterval(tokens.expires_in),
                                      email: profile.email, displayName: profile.name)
        try KeychainStore.save(id, key: "clientID")
        try KeychainStore.save(value, key: "session")
        UserDefaults.standard.set(profile.email, forKey: "shelfOwner")
        clientID = id
        sessionClientID = id
        session = value
    }

    func token(rejected: String? = nil) async throws -> String {
        guard var value = session, PDFStorageManager.demoRoot == nil else { throw Failure.authentication }
        if let refresh { return try await refresh.value }
        if value.expiresAt.timeIntervalSinceNow > 60, rejected != value.accessToken { return value.accessToken }
        let refreshID = sessionClientID.isEmpty ? clientID : sessionClientID
        let task = Task {
            let data = try await post("token", ["client_id": refreshID, "grant_type": "refresh_token",
                                                "refresh_token": value.refreshToken])
            try Task.checkCancellation()
            let tokens = try JSONDecoder().decode(Tokens.self, from: data)
            value.accessToken = tokens.access_token
            value.refreshToken = tokens.refresh_token ?? value.refreshToken
            value.expiresAt = Date().addingTimeInterval(tokens.expires_in)
            try KeychainStore.save(value, key: "session")
            session = value
            return value.accessToken
        }
        refresh = task
        defer { refresh = nil }
        return try await task.value
    }

    func signOut(revoke: Bool) async throws {
        guard let old = session else { return }
        refresh?.cancel()
        if revoke { _ = try await post("revoke", ["token": old.refreshToken]) }
        try KeychainStore.remove("session")
        session = nil
        sessionClientID = ""
    }
}
