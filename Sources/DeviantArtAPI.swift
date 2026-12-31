import Foundation

class DeviantArtAPI {
    static let baseURL = "https://www.deviantart.com/api/v1/oauth2"
    private static var cachedUsername: String?
    static var lastPageFetchDebug: String = ""

    private struct MetadataResponse: Decodable {
        struct Item: Decodable {
            let description: String?
            let url: String?
            let pages: [DeviationPageMedia]?
            let additional_images: [DeviationPageMedia]?
        }
        let metadata: [Item]?
    }

    private struct OEmbedResponse: Decodable {
        let url: String?
    }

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
            next_offset: home.next_offset ?? (offset + 24),
            estimated_total: nil
        )
    }

    static func fetchSimilarDeviations(seed: Deviation, auth: AuthManager, offset: Int = 0) async throws -> DeviationListResponse {
        do {
            let similar: DeviationListResponse = try await request(
                endpoint: "/browse/morelikethis",
                queryItems: [
                    URLQueryItem(name: "seed", value: seed.deviationid),
                    URLQueryItem(name: "offset", value: "\(offset)"),
                    URLQueryItem(name: "limit", value: "20"),
                    URLQueryItem(name: "mature_content", value: "true"),
                    URLQueryItem(name: "ext_description", value: "true"),
                    URLQueryItem(name: "ext_preload", value: "true")
                ],
                auth: auth
            )
            if !similar.safeResults.isEmpty {
                return similar
            }
        } catch {}

        if let authorName = seed.author?.username, !authorName.isEmpty {
            let authorGallery = try await fetchUserGallery(username: authorName, auth: auth, offset: offset)
            if !authorGallery.safeResults.isEmpty {
                return authorGallery
            }
        }

        return try await fetchHomeFeed(auth: auth, offset: offset)
    }

    static func fetchDeviationPageURLs(deviationId: String, auth: AuthManager) async -> [URL] {
        var out: [URL] = []
        var pageWebURL: URL?
        var sourcesUsed: [String] = []

        // 1. OAuth metadata
        do {
            let res: MetadataResponse = try await request(
                endpoint: "/deviation/metadata",
                queryItems: [
                    URLQueryItem(name: "deviationids[]", value: deviationId),
                    URLQueryItem(name: "mature_content", value: "true")
                ],
                auth: auth
            )
            if let item = res.metadata?.first {
                if let rawURL = item.url, let parsed = URL(string: rawURL) {
                    pageWebURL = parsed
                }
                let rawPages = (item.pages ?? []) + (item.additional_images ?? [])
                for p in rawPages {
                    if let u = p.resolvedURL, !out.contains(u) {
                        out.append(u)
                    }
                }
                if !out.isEmpty {
                    sourcesUsed.append("meta(\(out.count))")
                }
            }
        } catch {}

        // 2. HTML / embedded JSON scraping (no Bearer header on web pages)
        let candidateURLs: [URL] = [
            pageWebURL,
            URL(string: "https://www.deviantart.com/deviation/\(deviationId)")
        ].compactMap { $0 }

        if out.count <= 1 {
            for targetURL in candidateURLs {
                if let scraped = await scrapeDeviationImageURLs(from: targetURL) {
                    let before = out.count
                    for u in scraped where !out.contains(u) {
                        out.append(u)
                    }
                    if out.count > before {
                        sourcesUsed.append("html(\(out.count - before))")
                    }
                    if out.count > 1 {
                        break
                    }
                }
            }
        }

        // 3. oEmbed fallback if still empty
        if out.isEmpty, let targetURL = candidateURLs.first {
            if let oembedURL = await fetchOEmbedImageURL(for: targetURL) {
                out.append(oembedURL)
                sourcesUsed.append("oembed(1)")
            }
        }

        lastPageFetchDebug = "id=\(deviationId) total=\(out.count) [\(sourcesUsed.joined(separator: ","))]"
        return out
    }

    private static func fetchOEmbedImageURL(for pageURL: URL) async -> URL? {
        var comps = URLComponents(string: "https://backend.deviantart.com/oembed")
        comps?.queryItems = [URLQueryItem(name: "url", value: pageURL.absoluteString)]
        guard let url = comps?.url else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(OEmbedResponse.self, from: data),
              let raw = decoded.url,
              let parsed = URL(string: raw) else {
            return nil
        }
        return parsed
    }

    private static func scrapeDeviationImageURLs(from pageURL: URL) async -> [URL]? {
        var req = URLRequest(url: pageURL)
        req.timeoutInterval = 12
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            return nil
        }

        let unescaped = html
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "\\u002F", with: "/")
            .replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "&amp;", with: "&")

        // Prefer explicit slide/page arrays if present in embedded JSON
        var results: [URL] = []
        var seenExact = Set<String>()

        let arrayKeys = ["pages", "slides", "additional_images", "panels", "images"]
        for key in arrayKeys {
            let keyPattern = #""\#(key)"\s*:\s*\[(.*?)\]"#
            if let keyRegex = try? NSRegularExpression(pattern: keyPattern, options: [.dotMatchesLineSeparators]) {
                let nsRange = NSRange(unescaped.startIndex..<unescaped.endIndex, in: unescaped)
                for match in keyRegex.matches(in: unescaped, options: [], range: nsRange) {
                    guard let r = Range(match.range(at: 1), in: unescaped) else { continue }
                    let block = String(unescaped[r])
                    appendMediaURLs(from: block, into: &results, seenExact: &seenExact)
                }
            }
        }

        // Fallback scan across the full HTML/JSON payload
        if results.isEmpty {
            appendMediaURLs(from: unescaped, into: &results, seenExact: &seenExact)
        }

        return results.isEmpty ? nil : results
    }

    private static func appendMediaURLs(
        from text: String,
        into results: inout [URL],
        seenExact: inout Set<String>
    ) {
        let pattern = #"https?://[a-zA-Z0-9\-]*(?:wixmp|deviantart)\.[a-zA-Z0-9\.\-]+/[^\s"'<>\\)\]]+\.(?:jpg|jpeg|png|webp|gif)(?:\?[^\s"'<>\\)\]]*)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return
        }

        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        for match in regex.matches(in: text, options: [], range: range) {
            guard let r = Range(match.range, in: text) else { continue }
            let raw = String(text[r])
            let lower = raw.lowercased()
            if lower.contains("/avatars/") || lower.contains("/icons/") || lower.contains("/badges/") || lower.contains("/emojis/") {
                continue
            }
            guard let url = URL(string: raw) else { continue }

            let exactKey = url.absoluteString
            if seenExact.insert(exactKey).inserted {
                results.append(url)
            }
        }
    }

    static func fetchDeviationDescription(deviationId: String, auth: AuthManager) async -> String? {
        do {
            let res: MetadataResponse = try await request(
                endpoint: "/deviation/metadata",
                queryItems: [
                    URLQueryItem(name: "deviationids[]", value: deviationId),
                    URLQueryItem(name: "mature_content", value: "true")
                ],
                auth: auth
            )
            guard let raw = res.metadata?.first?.description, !raw.isEmpty else {
                return nil
            }
            return cleanHTMLDescription(raw)
        } catch {
            return nil
        }
    }

    static func cleanHTMLDescription(_ raw: String) -> String {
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
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func fetchFavourites(auth: AuthManager, offset: Int = 0, limit: Int = 24) async throws -> DeviationListResponse {
        let username = try await getUsername(auth: auth)
        return try await request(
            endpoint: "/collections/all",
            queryItems: [
                URLQueryItem(name: "username", value: username),
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "limit", value: "\(limit)"),
                URLQueryItem(name: "mature_content", value: "true"),
                URLQueryItem(name: "ext_description", value: "true"),
                URLQueryItem(name: "ext_preload", value: "true")
            ],
            auth: auth
        )
    }

    static func favouriteDeviation(deviationId: String, auth: AuthManager) async throws -> FaveResponse {
        try await postForm(endpoint: "/collections/fave", params: ["deviationid": deviationId], auth: auth)
    }

    static func unfavouriteDeviation(deviationId: String, auth: AuthManager) async throws -> FaveResponse {
        try await postForm(endpoint: "/collections/unfave", params: ["deviationid": deviationId], auth: auth)
    }

    static func followUser(username: String, auth: AuthManager) async throws -> WatchResponse {
        let encodedUser = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username
        return try await postForm(endpoint: "/user/friends/watch/\(encodedUser)", params: [:], auth: auth)
    }

    static func unfollowUser(username: String, auth: AuthManager) async throws -> WatchResponse {
        let encodedUser = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username
        return try await postForm(endpoint: "/user/friends/unwatch/\(encodedUser)", params: [:], auth: auth)
    }

    private static func postForm<T: Decodable>(
        endpoint: String,
        params: [String: String],
        auth: AuthManager
    ) async throws -> T {
        guard let token = await auth.accessToken else {
            throw URLError(.userAuthenticationRequired)
        }

        let url = URL(string: "\(baseURL)\(endpoint)")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        if !params.isEmpty {
            let bodyString = params.map { key, val in
                let encVal = val.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? val
                return "\(key)=\(encVal)"
            }.joined(separator: "&")
            request.httpBody = bodyString.data(using: .utf8)
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let bodyText = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw NSError(domain: "DeviantArtAPI", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: bodyText])
        }

        return try JSONDecoder().decode(T.self, from: data)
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

    static func fetchUserGallery(username: String, auth: AuthManager, offset: Int = 0, limit: Int = 24) async throws -> DeviationListResponse {
        return try await request(
            endpoint: "/gallery/all",
            queryItems: [
                URLQueryItem(name: "username", value: username),
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "limit", value: "\(limit)"),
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
        method: String = "GET"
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

        if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 401 {
            await auth.logout()
            throw URLError(.userAuthenticationRequired)
        }

        return try JSONDecoder().decode(T.self, from: data)
    }
}
