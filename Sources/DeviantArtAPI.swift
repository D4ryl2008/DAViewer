import Foundation
import WebKit
import UIKit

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

    private static func assetKey(for url: URL) -> String {
        ((url.host ?? "") + url.path).lowercased()
    }

    private static func isBlockedSlideURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            return true
        }
        let lower = url.absoluteString.lowercased()
        let blockedTokens = [
            "/avatars/",
            "/icons/",
            "/badges/",
            "/emojis/",
            "/stickers/",
            "blur",
            "lqip",
            "placeholder",
            "sprite",
            "avatar",
            "favicon",
            "logo",
            "watermark",
            "/v1/fill/w_20",
            "/v1/fill/w_30",
            "/v1/fill/w_40",
            "/v1/fill/w_50",
            "/v1/fill/w_60",
            "/v1/fill/w_80",
            "/v1/fill/w_100"
        ]
        return blockedTokens.contains { lower.contains($0) }
    }

    private static func mergeUniqueSlides(_ existing: [URL], with candidates: [URL]) -> [URL] {
        var out: [URL] = []
        var seenKeys = Set<String>()

        for u in existing where !isBlockedSlideURL(u) {
            if seenKeys.insert(assetKey(for: u)).inserted {
                out.append(u)
            }
        }
        for u in candidates where !isBlockedSlideURL(u) {
            let key = assetKey(for: u)
            if seenKeys.insert(key).inserted {
                out.append(u)
            }
        }
        return out
    }

    static func fetchDeviationPageURLs(deviationId: String, pageURL: String? = nil, auth: AuthManager) async -> [URL] {
        var out: [URL] = []
        var resolvedWebURL: URL? = pageURL.flatMap { URL(string: $0) }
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
                    resolvedWebURL = parsed
                }
                let rawPages = (item.pages ?? []) + (item.additional_images ?? [])
                let resolved = rawPages.compactMap(\.resolvedURL)
                out = mergeUniqueSlides(out, with: resolved)
                if !out.isEmpty {
                    sourcesUsed.append("meta(\(out.count))")
                }
            }
        } catch {}

        // 2. Raw HTML / embedded JSON check
        let targetURL = resolvedWebURL ?? URL(string: "https://www.deviantart.com/deviation/\(deviationId)")
        if out.count <= 1, let url = targetURL {
            if let scraped = await scrapeDeviationImageURLs(from: url) {
                let before = out.count
                out = mergeUniqueSlides(out, with: scraped)
                if out.count > before {
                    sourcesUsed.append("html(\(out.count - before))")
                }
            }
        }

        // 3. JS-rendered WebView fallback for multi-slide posts
        if out.count <= 1, let url = targetURL {
            let rendered = await SlideWebExtractor.shared.extractSlides(from: url)
            let filtered = mergeUniqueSlides([], with: rendered)
            if filtered.count > out.count {
                out = filtered
                sourcesUsed.append("webview(\(filtered.count))")
            }
        }

        // 4. oEmbed fallback if still empty
        if out.isEmpty, let url = targetURL {
            if let oembedURL = await fetchOEmbedImageURL(for: url), !isBlockedSlideURL(oembedURL) {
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
        req.timeoutInterval = 10
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )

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

        var results: [URL] = []
        var seenExact = Set<String>()
        appendMediaURLs(from: unescaped, into: &results, seenExact: &seenExact)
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
            guard let url = URL(string: raw), !isBlockedSlideURL(url) else { continue }
            let key = assetKey(for: url)
            guard seenExact.insert(key).inserted else { continue }
            results.append(url)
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

@MainActor
private final class SlideWebExtractor: NSObject, WKNavigationDelegate {
    static let shared = SlideWebExtractor()

    private var webView: WKWebView?
    private var continuation: CheckedContinuation<[URL], Never>?
    private var timeoutTask: Task<Void, Never>?

    func extractSlides(from pageURL: URL) async -> [URL] {
        timeoutTask?.cancel()
        if let prev = continuation {
            continuation = nil
            prev.resume(returning: [])
        }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        wv.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        wv.navigationDelegate = self
        self.webView = wv

        return await withCheckedContinuation { cont in
            self.continuation = cont
            wv.load(URLRequest(url: pageURL, timeoutInterval: 12))

            self.timeoutTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 7_000_000_000)
                await self.finishWithCurrentDOM()
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await finishWithCurrentDOM()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            await finishWithCurrentDOM()
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            await finishWithCurrentDOM()
        }
    }

    private func finishWithCurrentDOM() async {
        guard let cont = continuation else { return }
        continuation = nil
        timeoutTask?.cancel()
        timeoutTask = nil

        let js = """
        (() => {
          const blocked = [
            '/avatars/', '/icons/', '/badges/', '/emojis/', '/stickers/',
            'blur', 'lqip', 'placeholder', 'sprite', 'avatar', 'favicon', 'logo', 'watermark'
          ];
          const imgs = Array.from(document.querySelectorAll('img'));
          const byKey = new Map();

          for (const img of imgs) {
            const u = img.currentSrc || img.src || '';
            if (!u || (!u.includes('wixmp') && !u.includes('deviantart'))) continue;
            const lower = u.toLowerCase();
            if (blocked.some(t => lower.includes(t))) continue;

            const nw = img.naturalWidth || 0;
            const nh = img.naturalHeight || 0;
            const rect = img.getBoundingClientRect();
            const w = Math.max(nw, rect.width || 0);
            const h = Math.max(nh, rect.height || 0);
            if (w < 220 || h < 220) continue;

            const style = window.getComputedStyle(img);
            if (style.display === 'none' || style.visibility === 'hidden' || parseFloat(style.opacity || '1') < 0.25) {
              continue;
            }

            let key = u;
            try {
              const parsed = new URL(u);
              key = parsed.host.toLowerCase() + parsed.pathname.toLowerCase();
            } catch (_) {}

            const score = nw * nh;
            const prev = byKey.get(key);
            if (!prev || score > prev.score) {
              byKey.set(key, { url: u, score });
            }
          }

          return Array.from(byKey.values()).map(x => x.url);
        })();
        """

        let rawList: [String] = await withCheckedContinuation { inner in
            webView?.evaluateJavaScript(js) { result, _ in
                inner.resume(returning: (result as? [String]) ?? [])
            }
        }

        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView = nil

        let urls = rawList.compactMap { URL(string: $0) }
        cont.resume(returning: urls)
    }
}
