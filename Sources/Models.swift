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

    var safeResults: [Deviation] {
        results ?? []
    }
}

struct DeviationPrice: Codable, Hashable {
    let amount: Double?
    let currency: String?
}

struct DeviationTierAccess: Codable, Hashable {
    let tier_id: String?
    let name: String?
}

struct Deviation: Codable, Identifiable, Hashable {
    let deviationid: String
    let title: String?
    let url: String?
    let description: String?
    let excerpt: String?
    let category: String?
    let is_mature: Bool?
    let is_favourited: Bool?
    let is_purchasable: Bool?
    let is_locked: Bool?
    let price: DeviationPrice?
    let tier_access: DeviationTierAccess?
    let author: DAUser?
    let content: DeviationMedia?
    let preview: DeviationMedia?
    let thumbs: [DeviationMedia]?
    let videos: [DeviationVideo]?

    var id: String { deviationid }

    var isPaidOrLocked: Bool {
        if is_locked == true || is_purchasable == true {
            return true
        }
        if tier_access != nil {
            return true
        }
        if let amount = price?.amount, amount > 0 {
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
        if let amount = price?.amount, amount > 0 {
            let cur = price?.currency ?? "$"
            return "PAID (\(cur)\(String(format: "%.2f", amount)))"
        }
        if let tierName = tier_access?.name, !tierName.isEmpty {
            return tierName.uppercased()
        }
        return "PAID"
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
