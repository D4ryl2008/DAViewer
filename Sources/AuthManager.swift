import Foundation
import AuthenticationServices
import CryptoKit

@MainActor
class AuthManager: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    @Published var accessToken: String? {
        didSet { UserDefaults.standard.set(accessToken, forKey: "da_access_token") }
    }
    @Published var refreshToken: String? {
        didSet { UserDefaults.standard.set(refreshToken, forKey: "da_refresh_token") }
    }
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let clientID = "85788"
    private let redirectURI = "daviewer://oauth-callback"
    private var codeVerifier: String = ""
    private var authSession: ASWebAuthenticationSession?

    override init() {
        self.accessToken = UserDefaults.standard.string(forKey: "da_access_token")
        self.refreshToken = UserDefaults.standard.string(forKey: "da_refresh_token")
        super.init()
    }

    var isAuthenticated: Bool {
        accessToken != nil && !(accessToken?.isEmpty ?? true)
    }

    func login() {
        errorMessage = nil
        codeVerifier = generateCodeVerifier()
        let codeChallenge = generateCodeChallenge(from: codeVerifier)

        var components = URLComponents(string: "https://www.deviantart.com/oauth2/authorize")!
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: "browse user collection"),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]

        guard let authURL = components.url else { return }

        authSession = ASWebAuthenticationSession(
            url: authURL,
            callbackURLScheme: "daviewer"
        ) { [weak self] callbackURL, error in
            Task { @MainActor in
                guard let self = self else { return }
                if let error = error {
                    self.errorMessage = error.localizedDescription
                    return
                }
                guard let callbackURL = callbackURL,
                      let queryItems = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems,
                      let code = queryItems.first(where: { $0.name == "code" })?.value else {
                    self.errorMessage = "Failed to extract authorization code."
                    return
                }
                await self.exchangeCodeForToken(code: code)
            }
        }
        authSession?.presentationContextProvider = self
        authSession?.prefersEphemeralWebBrowserSession = false
        authSession?.start()
    }

    private func exchangeCodeForToken(code: String) async {
        isLoading = true
        defer { isLoading = false }

        let url = URL(string: "https://www.deviantart.com/oauth2/token")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let bodyParams = [
            "grant_type=authorization_code",
            "client_id=\(clientID)",
            "redirect_uri=\(redirectURI)",
            "code=\(code)",
            "code_verifier=\(codeVerifier)"
        ].joined(separator: "&")

        request.httpBody = bodyParams.data(using: .utf8)

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let tokenResponse = try JSONDecoder().decode(TokenResponse.self, from: data)
            self.accessToken = tokenResponse.access_token
            self.refreshToken = tokenResponse.refresh_token
        } catch {
            self.errorMessage = "Token exchange failed: \(error.localizedDescription)"
        }
    }

    func refreshAccessToken() async -> Bool {
        guard let refresh = refreshToken else { return false }
        let url = URL(string: "https://www.deviantart.com/oauth2/token")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let bodyParams = [
            "grant_type=refresh_token",
            "client_id=\(clientID)",
            "refresh_token=\(refresh)"
        ].joined(separator: "&")

        request.httpBody = bodyParams.data(using: .utf8)

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let tokenResponse = try JSONDecoder().decode(TokenResponse.self, from: data)
            self.accessToken = tokenResponse.access_token
            if let newRefresh = tokenResponse.refresh_token {
                self.refreshToken = newRefresh
            }
            return true
        } catch {
            return false
        }
    }

    func logout() {
        accessToken = nil
        refreshToken = nil
    }

    private func generateCodeVerifier() -> String {
        let chars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"
        return String((0..<64).map { _ in chars.randomElement()! })
    }

    private func generateCodeChallenge(from verifier: String) -> String {
        let data = Data(verifier.utf8)
        let hash = SHA256.hash(data: data)
        return Data(hash).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        ASPresentationAnchor()
    }
}
