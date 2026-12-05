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

struct Deviation: Codable, Identifiable, Hashable {
    let deviationid: String
    let title: String?
    let url: String?
    let is_mature: Bool?
    let is_favourited: Bool?
    let author: DAUser?
    let content: DeviationMedia?
    let preview: DeviationMedia?
    let thumbs: [DeviationMedia]?

    var id: String { deviationid }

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
