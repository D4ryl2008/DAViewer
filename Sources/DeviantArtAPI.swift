import Foundation

struct DeviationMetadataResponse: Codable {
    let description: String?
    let title: String?
}

class DeviantArtAPI {
    static let baseURL = "https://www.deviantart.com/api/v1/oauth2"
    private static var cachedUsername: String?

    static func getUsername(auth: AuthManager) async throws -> String {
        if let cached = cachedUsername, !cached.isEmpty {
            return cached
        }
        let me: DAUser = try await request(endpoint: "/user/whoami", queryItems: [], auth: auth)
        cachedUsername = me.username
        return me.username
    }

    static func fetchHomeFeed(auth: AuthManager, offset: Int = 0) async throws -> DeviationListResponse {
        async let homeReq: DeviationListResponse = request(
            endpoint: "/browse/home",
            queryItems: [
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "limit", value: "24"),
                URLQueryItem(name: "mature_content", value: "true"),
                URLQueryItem(name: "ext_description", value: "true"),
                URLQueryItem(name: "ext_preload", value: "true")
            ],
            auth: auth
        )
        async let watchReq: DeviationListResponse = request(
            endpoint: "/browse/deviantsyouwatch",
            queryItems: [
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "limit", value: "12"),
                URLQueryItem(name: "mature_content", value: "true"),
                URLQueryItem(name: "ext_description", value: "true"),
                URLQueryItem(name: "ext_preload", value: "true")
            ],
            auth: auth
        )

        let (home, watched) = try await (homeReq, watchReq)
        var combined = home.safeResults + watched.safeResults
        combined.shuffle()

        var seen = Set<String>()
        let unique = combined.filter { seen.insert($0.deviationid).inserted }

        return DeviationListResponse(
            results: unique,
            has_more: (home.has_more ?? false) || (watched.has_more ?? false),
            next_offset: home.next_offset ?? (offset + 24)
        )
    }

    static func fetchSimilarDeviations(seedDeviationId: String, auth: AuthManager, offset: Int = 0) async throws -> DeviationListResponse {
        return try await request(
            endpoint: "/browse/morelikethis",
            queryItems: [
                URLQueryItem(name: "seed", value: seedDeviationId),
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "limit", value: "20"),
                URLQueryItem(name: "mature_content", value: "true"),
                URLQueryItem(name: "ext_description", value: "true"),
                URLQueryItem(name: "ext_preload", value: "true")
            ],
            auth: auth
        )
    }

    static func fetchDeviationDescription(deviationId: String, auth: AuthManager) async -> String? {
        do {
            let meta: DeviationMetadataResponse = try await request(
                endpoint: "/deviation/metadata/\(deviationId)",
                queryItems: [
                    URLQueryItem(name: "mature_content", value: "true")
                ],
                auth: auth
            )
            guard let raw = meta.description, !raw.isEmpty else { return nil }
            var text = raw
                .replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
                .replacingOccurrences(of: "</p>\\s*<p[^>]*>", with: "\n\n", options: .regularExpression)
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)

            if let data = text.data(using: .utf8),
               let attributed = try? NSAttributedString(
                   data: data,
                   options: [
                       .documentType: NSAttributedString.DocumentType.html,
                       .characterEncoding: String.Encoding.utf8.rawValue
                   ],
                   documentAttributes: nil
               ) {
                text = attributed.string
            }
            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.isEmpty ? nil : cleaned
        } catch {
            return nil
        }
    }

    static func fetchFavourites(auth: AuthManager, offset: Int = 0) async throws -> DeviationListResponse {
        let username = try await getUsername(auth: auth)
        return try await request(
            endpoint: "/collections/all",
            queryItems: [
                URLQueryItem(name: "username", value: username),
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "limit", value: "24"),
                URLQueryItem(name: "mature_content", value: "true"),
                URLQueryItem(name: "ext_description", value: "true"),
                URLQueryItem(name: "ext_preload", value: "true")
            ],
            auth: auth
        )
    }

    static func favouriteDeviation(deviationId: String, auth: AuthManager) async throws -> FaveResponse {
        guard let token = await auth.accessToken else {
            throw URLError(.userAuthenticationRequired)
        }

        let url = URL(string: "\(baseURL)/collections/fave")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let encodedId = deviationId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? deviationId
        request.httpBody = "deviationid=\(encodedId)".data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let bodyText = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw NSError(domain: "DeviantArtAPI", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: bodyText])
        }

        return try JSONDecoder().decode(FaveResponse.self, from: data)
    }

    static func fetchWatchedDeviants(auth: AuthManager, offset: Int = 0) async throws -> FriendsResponse {
        let username = try await getUsername(auth: auth)
        return try await request(
            endpoint: "/user/friends/\(username)",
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
                URLQueryItem(name: "mature_content", value: "true"),
                URLQueryItem(name: "ext_description", value: "true"),
                URLQueryItem(name: "ext_preload", value: "true")
            ],
            auth: auth
        )
    }

    private static func request<T: Decodable>(
        endpoint: String,
        queryItems: [URLQueryItem],
        auth: AuthManager,
        method: String = "GET",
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
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)

        if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 401, !isRetry {
            let refreshed = await auth.refreshAccessToken()
            if refreshed {
                return try await self.request(endpoint: endpoint, queryItems: queryItems, auth: auth, method: method, isRetry: true)
            } else {
                await auth.logout()
                throw URLError(.userAuthenticationRequired)
            }
        }

        return try JSONDecoder().decode(T.self, from: data)
    }
}
