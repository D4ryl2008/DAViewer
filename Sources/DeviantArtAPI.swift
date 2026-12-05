import Foundation

class DeviantArtAPI {
    static let baseURL = "https://www.deviantart.com/api/v1/oauth2"

    static func fetchHomeFeed(auth: AuthManager, offset: Int = 0) async throws -> DeviationListResponse {
        async let homeReq: DeviationListResponse = request(
            endpoint: "/browse/home",
            queryItems: [
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "limit", value: "24"),
                URLQueryItem(name: "mature_content", value: "true")
            ],
            auth: auth
        )
        async let watchReq: DeviationListResponse = request(
            endpoint: "/browse/deviantsyouwatch",
            queryItems: [
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "limit", value: "12"),
                URLQueryItem(name: "mature_content", value: "true")
            ],
            auth: auth
        )

        let (home, watched) = try await (homeReq, watchReq)
        var combined = home.results + watched.results
        combined.shuffle()

        var seen = Set<String>()
        let unique = combined.filter { seen.insert($0.deviationid).inserted }

        return DeviationListResponse(
            results: unique,
            has_more: (home.has_more ?? false) || (watched.has_more ?? false),
            next_offset: home.next_offset ?? (offset + 24)
        )
    }

    static func fetchFavourites(auth: AuthManager, offset: Int = 0) async throws -> DeviationListResponse {
        return try await request(
            endpoint: "/collections/all",
            queryItems: [
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "limit", value: "30"),
                URLQueryItem(name: "mature_content", value: "true")
            ],
            auth: auth
        )
    }

    static func fetchWatchedDeviants(auth: AuthManager, offset: Int = 0) async throws -> FriendsResponse {
        let me: DAUser = try await request(endpoint: "/user/whoami", queryItems: [], auth: auth)
        return try await request(
            endpoint: "/user/friends/\(me.username)",
            queryItems: [
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "limit", value: "50")
            ],
            auth: auth
        )
    }

    static func fetchUserGallery(username: String, auth: AuthManager, offset: Int = 0) async throws -> DeviationListResponse {
        return try await request(
            endpoint: "/gallery/all",
            queryItems: [
                URLQueryItem(name: "username", value: username),
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "limit", value: "24"),
                URLQueryItem(name: "mature_content", value: "true")
            ],
            auth: auth
        )
    }

    private static func request<T: Decodable>(
        endpoint: String,
        queryItems: [URLQueryItem],
        auth: AuthManager,
        isRetry: Bool = false
    ) async throws -> T {
        guard let token = await auth.accessToken else {
            throw URLError(.userAuthenticationRequired)
        }

        var components = URLComponents(string: baseURL + endpoint)!
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }

        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)

        if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 401, !isRetry {
            let refreshed = await auth.refreshAccessToken()
            if refreshed {
                return try await self.request(endpoint: endpoint, queryItems: queryItems, auth: auth, isRetry: true)
            } else {
                await auth.logout()
                throw URLError(.userAuthenticationRequired)
            }
        }

        return try JSONDecoder().decode(T.self, from: data)
    }
}
