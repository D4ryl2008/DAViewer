import Foundation
import Combine

@MainActor
final class AuthManager: ObservableObject {
    static let shared = AuthManager()

    private let tokenKey = "da_viewer_access_token"
    private let legacyTokenKey = "da_access_token"

    @Published var accessToken: String?
    @Published var isAuthenticated: Bool = false
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

    init() {
        let saved = UserDefaults.standard.string(forKey: tokenKey)
            ?? UserDefaults.standard.string(forKey: legacyTokenKey)
        if let token = saved, !token.isEmpty {
            self.accessToken = token
            self.isAuthenticated = true
        }
    }

    func setToken(_ token: String) {
        let cleaned = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        accessToken = cleaned
        isAuthenticated = true
        errorMessage = nil
        UserDefaults.standard.set(cleaned, forKey: tokenKey)
    }

    func login() {
        errorMessage = nil
        isLoading = true
        // Sign-in is completed via the in-app DeviantArt login sheet or pasted token in LoginView.
        isLoading = false
    }

    func logout() {
        accessToken = nil
        isAuthenticated = false
        isLoading = false
        errorMessage = nil
        UserDefaults.standard.removeObject(forKey: tokenKey)
        UserDefaults.standard.removeObject(forKey: legacyTokenKey)
    }
}
