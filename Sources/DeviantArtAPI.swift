import Foundation

enum DeviantArtAPIError: LocalizedError {
    case missingToken
    case invalidURL
    case badStatus(Int)

    var errorDescription: String? {
        switch self {
        case .missingToken:
            return "No DeviantArt access token found. Please sign in or paste an access token."
        case .invalidURL:
            return "Could not construct the DeviantArt API request URL."
        case .badStatus(let code):
            return "DeviantArt API returned HTTP \(code)."
        }
    }
}

final class DeviantArtAPI {
    static let shared = DeviantArtAPI()

    private init() {}

    func get<T: Decodable>(_ endpoint: String, params: [String: String] = [:]) async throws -> T {
        let token = await MainActor.run { AuthManager.shared.accessToken }
        guard let accessToken = token, !accessToken.isEmpty else {
            throw DeviantArtAPIError.missingToken
        }

        let cleanEndpoint = endpoint.hasPrefix("/") ? String(endpoint.dropFirst()) : endpoint
        guard var components = URLComponents(string: "https://www.deviantart.com/api/v1/oauth2/\(cleanEndpoint)") else {
            throw DeviantArtAPIError.invalidURL
        }

        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "access_token", value: accessToken)
        ]
        for (key, value) in params {
            queryItems.append(URLQueryItem(name: key, value: value))
        }
        components.queryItems = queryItems

        guard let url = components.url else {
            throw DeviantArtAPIError.invalidURL
        }

        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 401 || http.statusCode == 403 {
                await MainActor.run {
                    AuthManager.shared.logout()
                }
                throw DeviantArtAPIError.badStatus(http.statusCode)
            }
            guard (200...299).contains(http.statusCode) else {
                throw DeviantArtAPIError.badStatus(http.statusCode)
            }
        }

        return try JSONDecoder().decode(T.self, from: data)
    }
}
