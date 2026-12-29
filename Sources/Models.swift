import Foundation

struct TokenResponse: Codable {
    let access_token: String
    let refresh_token: String?
    let expires_in: Int?
}

struct DeviationListResponse: Codable {
    let results: [Deviation]?
    let has_more: Bool?
    let next_offset: Int?
    let estimated_total: Int?

    var safeResults: [Deviation] {
        results ?? []
    }
}

struct DeviationPageMedia: Codable, Hashable {
    let src: String?
    let url: String?
    let width: Int?
    let height: Int?

    var resolvedURL: URL? {
        let raw = (src?.isEmpty == false ? src : url) ?? ""
        return URL(string: raw)
    }
}

struct Deviation: Identifiable, Hashable {
    let deviationid: String
    let title: String?
    let url: String?
    let description: String?
    let excerpt: String?
    let category: String?
    let is_mature: Bool?
    let is_favourited: Bool?
    let detectedPaid: Bool
    let lockLabel: String
    let author: DAUser?
    let content: DeviationMedia?
    let preview: DeviationMedia?
    let thumbs: [DeviationMedia]?
    let videos: [DeviationVideo]?
    let extraPageURLs: [URL]

    var id: String { deviationid }

    var isPaidOrLocked: Bool {
        if detectedPaid {
            return true
        }

        let allText = [
            title,
            url,
            excerpt,
            description,
            category,
            content?.src,
            preview?.src
        ]
        .compactMap { $0?.lowercased() }
        .joined(separator: " ")

        let paidKeywords = [
            "paid",
            "tier",
            "tiers",
            "exclusive",
            "subscription",
            "subscribers",
            "patrons",
            "patreon",
            "premium",
            "members only",
            "member only",
            "unlock"
        ]

        if paidKeywords.contains(where: { allText.contains($0) }) {
            return true
        }

        if let u = url?.lowercased(), u.contains("/tier/") || u.contains("/premium/") || u.contains("/subscription/") {
            return true
        }

        return false
    }

    var lockBadgeText: String {
        lockLabel
    }

    var plainDescription: String {
        let raw = (description?.isEmpty == false ? description : excerpt) ?? ""
        guard !raw.isEmpty else { return "" }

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

    var videoURL: URL? {
        if let vids = videos, !vids.isEmpty {
            let best = vids.max(by: { ($0.width ?? 0) * ($0.height ?? 0) < ($1.width ?? 0) * ($1.height ?? 0) }) ?? vids.first
            if let src = best?.src, let u = URL(string: src) {
                return u
            }
        }
        let candidates = [content?.src, preview?.src].compactMap { $0 }
        for c in candidates {
            let lower = c.lowercased()
            if lower.contains(".mp4") || lower.contains(".m3u8") || lower.contains(".webm") {
                if let u = URL(string: c) { return u }
            }
        }
        return nil
    }

    var isVideo: Bool {
        videoURL != nil
    }

    var isGIF: Bool {
        let candidates = [content?.src, preview?.src, thumbs?.last?.src, url].compactMap { $0?.lowercased() }
        return candidates.contains { $0.contains(".gif") }
    }

    var bestThumbURL: URL? {
        if let urlStr = preview?.src ?? content?.src ?? thumbs?.last?.src {
            return URL(string: urlStr)
        }
        return nil
    }

    var fullImageURL: URL? {
        if let urlStr = content?.src ?? preview?.src ?? thumbs?.last?.src {
            return URL(string: urlStr)
        }
        return nil
    }

    var pageURLs: [URL] {
        var urls: [URL] = []
        if let primary = fullImageURL ?? bestThumbURL {
            urls.append(primary)
        }
        for pageURL in extraPageURLs where !urls.contains(pageURL) {
            urls.append(pageURL)
        }
        return urls
    }

    var isMultiPage: Bool {
        pageURLs.count > 1
    }

    func withAdditionalPageURLs(_ urls: [URL]) -> Deviation {
        var merged = extraPageURLs
        for u in urls where !merged.contains(u) && u != fullImageURL {
            merged.append(u)
        }
        return Deviation(
            deviationid: deviationid,
            title: title,
            url: url,
            description: description,
            excerpt: excerpt,
            category: category,
            is_mature: is_mature,
            is_favourited: is_favourited,
            detectedPaid: detectedPaid,
            lockLabel: lockLabel,
            author: author,
            content: content,
            preview: preview,
            thumbs: thumbs,
            videos: videos,
            extraPageURLs: merged
        )
    }
}

extension Deviation: Codable {
    enum CodingKeys: String, CodingKey {
        case deviationid
        case id
        case title
        case url
        case description
        case excerpt
        case category
        case is_mature
        case is_favourited
        case is_purchasable
        case is_locked
        case price
        case tier_access
        case author
        case content
        case preview
        case thumbs
        case videos
        case pages
        case additional_images
        case panels
        case gallery
        case files
        case media
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        if let devId = try? c.decodeIfPresent(String.self, forKey: .deviationid), !devId.isEmpty {
            self.deviationid = devId
        } else if let altId = try? c.decodeIfPresent(String.self, forKey: .id), !altId.isEmpty {
            self.deviationid = altId
        } else if let intId = try? c.decodeIfPresent(Int.self, forKey: .id) {
            self.deviationid = String(intId)
        } else {
            self.deviationid = UUID().uuidString
        }

        self.title = try? c.decodeIfPresent(String.self, forKey: .title)
        self.url = try? c.decodeIfPresent(String.self, forKey: .url)
        self.description = try? c.decodeIfPresent(String.self, forKey: .description)
        self.excerpt = try? c.decodeIfPresent(String.self, forKey: .excerpt)
        self.category = try? c.decodeIfPresent(String.self, forKey: .category)
        self.is_mature = try? c.decodeIfPresent(Bool.self, forKey: .is_mature)
        self.is_favourited = try? c.decodeIfPresent(Bool.self, forKey: .is_favourited)
        self.author = try? c.decodeIfPresent(DAUser.self, forKey: .author)
        self.content = try? c.decodeIfPresent(DeviationMedia.self, forKey: .content)
        self.preview = try? c.decodeIfPresent(DeviationMedia.self, forKey: .preview)
        self.thumbs = try? c.decodeIfPresent([DeviationMedia].self, forKey: .thumbs)
        self.videos = try? c.decodeIfPresent([DeviationVideo].self, forKey: .videos)

        var collectedPages: [URL] = []
        let pageKeys: [CodingKeys] = [.pages, .additional_images, .panels, .gallery, .files, .media]
        for key in pageKeys {
            if let mediaArray = try? c.decodeIfPresent([DeviationPageMedia].self, forKey: key) {
                for item in mediaArray {
                    if let u = item.resolvedURL, !collectedPages.contains(u) {
                        collectedPages.append(u)
                    }
                }
            } else if let stringArray = try? c.decodeIfPresent([String].self, forKey: key) {
                for s in stringArray {
                    if let u = URL(string: s), !collectedPages.contains(u) {
                        collectedPages.append(u)
                    }
                }
            }
        }
        self.extraPageURLs = collectedPages

        let purchasable = (try? c.decodeIfPresent(Bool.self, forKey: .is_purchasable)) ?? false
        let locked = (try? c.decodeIfPresent(Bool.self, forKey: .is_locked)) ?? false
        let hasTier = c.contains(.tier_access) && ((try? c.decodeNil(forKey: .tier_access)) == false)

        var paidFlag = purchasable || locked || hasTier
        var badge = "PAID"

        if c.contains(.price), (try? c.decodeNil(forKey: .price)) == false {
            if let priceObj = try? c.decode(FlexiblePrice.self, forKey: .price) {
                if let amt = priceObj.amount, amt > 0 {
                    paidFlag = true
                    let cur = priceObj.currency ?? "$"
                    badge = "PAID (\(cur)\(String(format: "%.2f", amt)))"
                } else {
                    paidFlag = true
                }
            }
        }

        self.detectedPaid = paidFlag
        self.lockLabel = badge
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(deviationid, forKey: .deviationid)
        try c.encodeIfPresent(title, forKey: .title)
        try c.encodeIfPresent(url, forKey: .url)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encodeIfPresent(excerpt, forKey: .excerpt)
        try c.encodeIfPresent(category, forKey: .category)
        try c.encodeIfPresent(is_mature, forKey: .is_mature)
        try c.encodeIfPresent(is_favourited, forKey: .is_favourited)
        try c.encodeIfPresent(author, forKey: .author)
        try c.encodeIfPresent(content, forKey: .content)
        try c.encodeIfPresent(preview, forKey: .preview)
        try c.encodeIfPresent(thumbs, forKey: .thumbs)
        try c.encodeIfPresent(videos, forKey: .videos)
        if !extraPageURLs.isEmpty {
            try c.encode(extraPageURLs.map(\.absoluteString), forKey: .pages)
        }
    }
}

private struct FlexiblePrice: Decodable {
    let amount: Double?
    let currency: String?

    enum CodingKeys: String, CodingKey {
        case amount
        case currency
    }

    init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self) {
            if let d = try? container.decodeIfPresent(Double.self, forKey: .amount) {
                self.amount = d
            } else if let s = try? container.decodeIfPresent(String.self, forKey: .amount), let d = Double(s) {
                self.amount = d
            } else {
                self.amount = nil
            }
            self.currency = try? container.decodeIfPresent(String.self, forKey: .currency)
        } else if let single = try? decoder.singleValueContainer() {
            if let d = try? single.decode(Double.self) {
                self.amount = d
                self.currency = nil
            } else if let s = try? single.decode(String.self), let d = Double(s) {
                self.amount = d
                self.currency = nil
            } else {
                self.amount = nil
                self.currency = nil
            }
        } else {
            self.amount = nil
            self.currency = nil
        }
    }
}

struct DeviationMedia: Codable, Hashable {
    let src: String
    let width: Int?
    let height: Int?
}

struct DeviationVideo: Codable, Hashable {
    let src: String
    let quality: String?
    let width: Int?
    let height: Int?
}

struct DAUser: Codable, Identifiable, Hashable {
    let userid: String?
    let username: String
    let usericon: String?

    var id: String { userid ?? username }
}

struct FriendsResponse: Codable {
    let results: [FriendEntry]?
    let has_more: Bool?
    let next_offset: Int?

    var safeResults: [FriendEntry] {
        results ?? []
    }
}

struct FriendEntry: Codable, Identifiable, Hashable {
    let user: DAUser
    var id: String { user.id }
}

struct FaveResponse: Codable {
    let result: String?
    let favourites: Int?
}

struct WatchResponse: Codable {
    let result: String?
    let watching: Bool?
}

enum ViewHistoryTracker {
    private static let key = "da_last_viewed_map_v1"

    static func recordView(deviationId: String) {
        var map = loadMap()
        map[deviationId] = Date().timeIntervalSince1970
        saveMap(map)
    }

    static func isOlderThanSixMonths(deviationId: String) -> Bool {
        let map = loadMap()
        guard let ts = map[deviationId] else {
            return true
        }
        let sixMonthsSeconds: TimeInterval = 60 * 60 * 24 * 182
        return (Date().timeIntervalSince1970 - ts) >= sixMonthsSeconds
    }

    private static func loadMap() -> [String: TimeInterval] {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: TimeInterval]) ?? [:]
    }

    private static func saveMap(_ map: [String: TimeInterval]) {
        UserDefaults.standard.set(map, forKey: key)
    }
}
