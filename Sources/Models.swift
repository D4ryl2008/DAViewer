import Foundation

struct DeviationListResponse: Codable {
    let results: [Deviation]?
    let has_more: Bool?
    let next_offset: Int?

    var safeResults: [Deviation] {
        results ?? []
    }
}

struct FriendsResponse: Codable {
    let results: [FriendEntry]?
    let has_more: Bool?
    let next_offset: Int?

    var safeResults: [FriendEntry] {
        results ?? []
    }
}

struct FriendEntry: Codable, Identifiable {
    let userid: String?
    let user: DAUser

    var id: String {
        userid ?? user.username
    }
}

struct DAUser: Codable, Identifiable {
    let userid: String?
    let username: String
    let usericon: String?

    var id: String {
        userid ?? username
    }
}

struct ArtworkSource: Codable {
    let src: String?
    let width: Int?
    let height: Int?
    let transparency: Bool?
}

struct DeviationContent: Codable {
    let src: String?
    let width: Int?
    let height: Int?
    let transparency: Bool?
    let filesize: Int?
}

struct DeviationVideo: Codable {
    let src: String?
    let quality: String?
    let filesize: Int?
    let duration: Int?
}

struct Deviation: Codable, Identifiable, Equatable {
    let deviationid: String
    let title: String?
    let url: String?
    let author: DAUser?
    let is_mature: Bool?
    let is_favourited: Bool?
    let category: String?
    let published_time: String?
    let allows_comments: Bool?
    let thumbs: [ArtworkSource]?
    let preview: ArtworkSource?
    let content: DeviationContent?
    let videos: [DeviationVideo]?
    let description: String?
    let is_downloadable: Bool?
    let download_filesize: Int?
    let tier: DeviationTier?
    let is_locked: Bool?
    let price: String?

    static func == (lhs: Deviation, rhs: Deviation) -> Bool {
        lhs.deviationid == rhs.deviationid
    }

    var id: String {
        deviationid
    }

    var bestThumbURL: URL? {
        if let thumbs = thumbs {
            for candidate in thumbs.reversed() {
                if let s = candidate.src, let u = URL(string: s) {
                    return u
                }
            }
        }
        if let p = preview?.src, let u = URL(string: p) {
            return u
        }
        if let c = content?.src, let u = URL(string: c) {
            return u
        }
        return nil
    }

    var fullImageURL: URL? {
        if let c = content?.src, let u = URL(string: c) {
            return u
        }
        if let p = preview?.src, let u = URL(string: p) {
            return u
        }
        return bestThumbURL
    }

    var videoURL: URL? {
        guard let videos = videos else { return nil }
        for v in videos {
            if let s = v.src, let u = URL(string: s) {
                return u
            }
        }
        return nil
    }

    var isVideo: Bool {
        videoURL != nil
    }

    var isGIF: Bool {
        let candidates = [content?.src, preview?.src, url].compactMap { $0?.lowercased() }
        return candidates.contains { $0.hasSuffix(".gif") || $0.contains(".gif?") }
    }

    var isPaidOrLocked: Bool {
        if is_locked == true { return true }
        if tier != nil { return true }
        if let price = price, !price.isEmpty { return true }
        return false
    }

    var lockBadgeText: String {
        if let tierName = tier?.name, !tierName.isEmpty {
            return tierName
        }
        if let price = price, !price.isEmpty {
            return price
        }
        return "Paid / Locked"
    }

    var plainDescription: String {
        guard let raw = description, !raw.isEmpty else { return "" }
        let stripped = raw.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return stripped.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct DeviationTier: Codable {
    let tierid: Int?
    let name: String?
}
