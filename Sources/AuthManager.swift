import Foundation
import SwiftUI
import AuthenticationServices
import CryptoKit

@MainActor
class AuthManager: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    @Published var isAuthenticated = false
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let clientId = "85788"
    private let redirectURI = "daviewer://oauth-callback"
    private let callbackScheme = "daviewer"

    private var codeVerifier: String?
    private var authSession: ASWebAuthenticationSession?

    private let accessTokenKey = "da_access_token"
    private let refreshTokenKey = "da_refresh_token"
    private let expiryKey = "da_token_expiry"

    var accessToken: String? {
        get async {
            if let exp = UserDefaults.standard.object(forKey: expiryKey) as? Date,
               Date() >= exp.addingTimeInterval(-60) {
                _ = await refreshAccessToken()
            }
            return UserDefaults.standard.string(forKey: accessTokenKey)
        }
    }

    override init() {
        super.init()
        if let token = UserDefaults.standard.string(forKey: accessTokenKey), !token.isEmpty {
            isAuthenticated = true
        }
    }

    func makeAuthURL() -> URL? {
        errorMessage = nil
        let verifier = generateCodeVerifier()
        self.codeVerifier = verifier
        let challenge = generateCodeChallenge(from: verifier)

        var components = URLComponents(string: "https://www.deviantart.com/oauth2/authorize")!
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: "browse user collection"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]
        return components.url
    }

    func openInExternalBrowser() {
        guard let url = makeAuthURL() else {
            errorMessage = "Failed to build authorization URL."
            return
        }
        UIApplication.shared.open(url)
    }

    func handleCallback(url: URL) {
        guard url.scheme?.lowercased() == callbackScheme.lowercased() else { return }
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            errorMessage = "Invalid callback URL."
            return
        }
        if let err = items.first(where: { $0.name == "error" })?.value {
            errorMessage = "DeviantArt auth error: \(err)"
            return
        }
        guard let code = items.first(where: { $0.name == "code" })?.value else {
            errorMessage = "No authorization code received."
            return
        }
        Task {
            await exchangeCodeForToken(code: code)
        }
    }

    func login() {
        errorMessage = nil
        isLoading = true

        guard let authURL = makeAuthURL() else {
            errorMessage = "Failed to build authorization URL."
            isLoading = false
            return
        }

        let session = ASWebAuthenticationSession(url: authURL, callbackURLScheme: callbackScheme) { [weak self] callbackURL, error in
            Task { @MainActor in
                guard let self = self else { return }
                self.isLoading = false

                if let error = error as? ASWebAuthenticationSessionError,
                   error.code == .canceledLogin {
                    self.errorMessage = "Sign-in was cancelled."
                    return
                }

                if let error = error {
                    self.errorMessage = error.localizedDescription
                    return
                }

                guard let callbackURL = callbackURL else {
                    self.errorMessage = "No callback URL received."
                    return
                }

                self.handleCallback(url: callbackURL)
            }
        }

        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        self.authSession = session

        if !session.start() {
            errorMessage = "Could not start web authentication session."
            isLoading = false
        }
    }

    private func exchangeCodeForToken(code: String) async {
        guard let verifier = codeVerifier else {
            errorMessage = "Missing PKCE code verifier."
            return
        }

        isLoading = true
        defer { isLoading = false }

        var request = URLRequest(url: URL(string: "https://www.deviantart.com/oauth2/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let bodyParams = [
            "grant_type=authorization_code",
            "client_id=\(clientId)",
            "code=\(urlEncode(code))",
            "redirect_uri=\(urlEncode(redirectURI))",
            "code_verifier=\(urlEncode(verifier))"
        ]
        request.httpBody = bodyParams.joined(separator: "&").data(using: .utf8)

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let tokenRes = try JSONDecoder().decode(TokenResponse.self, from: data)
            saveTokens(tokenRes)
            isAuthenticated = true
        } catch {
            errorMessage = "Token exchange failed: \(error.localizedDescription)"
        }
    }

    func refreshAccessToken() async -> Bool {
        guard let refreshToken = UserDefaults.standard.string(forKey: refreshTokenKey),
              !refreshToken.isEmpty else {
            return false
        }

        var request = URLRequest(url: URL(string: "https://www.deviantart.com/oauth2/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let bodyParams = [
            "grant_type=refresh_token",
            "client_id=\(clientId)",
            "refresh_token=\(urlEncode(refreshToken))"
        ]
        request.httpBody = bodyParams.joined(separator: "&").data(using: .utf8)

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let tokenRes = try JSONDecoder().decode(TokenResponse.self, from: data)
            saveTokens(tokenRes)
            return true
        } catch {
            return false
        }
    }

    func logout() {
        UserDefaults.standard.removeObject(forKey: accessTokenKey)
        UserDefaults.standard.removeObject(forKey: refreshTokenKey)
        UserDefaults.standard.removeObject(forKey: expiryKey)
        isAuthenticated = false
    }

    private func saveTokens(_ token: TokenResponse) {
        UserDefaults.standard.set(token.access_token, forKey: accessTokenKey)
        if let refresh = token.refresh_token {
            UserDefaults.standard.set(refresh, forKey: refreshTokenKey)
        }
        let ttl = TimeInterval(token.expires_in ?? 3600)
        UserDefaults.standard.set(Date().addingTimeInterval(ttl), forKey: expiryKey)
    }

    private func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func generateCodeChallenge(from verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func urlEncode(_ string: String) -> String {
        string.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)?
            .replacingOccurrences(of: "&", with: "%26")
            .replacingOccurrences(of: "=", with: "%3D")
            .replacingOccurrences(of: "+", with: "%2B") ?? string
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }
                .first { $0.isKeyWindow } ?? ASPresentationAnchor()
        }
    }
}
