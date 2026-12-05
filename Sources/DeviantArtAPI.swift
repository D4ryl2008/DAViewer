// MARK: - Additional Models for Descriptions & Profiles
struct DeviationMetadataResponse: Codable {
    let metadata: [DeviationMetadata]
}

struct DeviationMetadata: Codable {
    let deviationid: String
    let description: String?
}

// Helper to strip HTML tags from DeviantArt story descriptions
extension String {
    var htmlStripped: String {
        guard let data = self.data(using: .utf8) else { return self }
        if let attributed = try? NSAttributedString(
            data: data,
            options: [
                .documentType: NSAttributedString.DocumentType.html,
                .characterEncoding: String.Encoding.utf8.rawValue
            ],
            documentAttributes: nil
        ) {
            return attributed.string
        }
        return self.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }
}

// MARK: - New API Methods (Add inside DeviantArtAPI)
extension DeviantArtAPI {
    
    /// Fetches the full text/story description for a deviation
    func fetchDeviationDescription(deviationId: String) async throws -> String {
        var components = URLComponents(string: "https://www.deviantart.com/api/v1/oauth2/deviation/metadata")!
        components.queryItems = [
            URLQueryItem(name: "deviationids[]", value: deviationId),
            URLQueryItem(name: "ext_submission", value: "true")
        ]
        
        let data = try await performAuthenticatedRequest(url: components.url!)
        let decoded = try JSONDecoder().decode(DeviationMetadataResponse.self, from: data)
        let rawHTML = decoded.metadata.first?.description ?? ""
        return rawHTML.htmlStripped.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    /// Fetches similar posts to power the downward scroll feed
    func fetchMoreLikeThis(seedDeviationId: String, offset: Int = 0) async throws -> FeedResponse {
        var components = URLComponents(string: "https://www.deviantart.com/api/v1/oauth2/browse/morelikethis")!
        components.queryItems = [
            URLQueryItem(name: "seed", value: seedDeviationId),
            URLQueryItem(name: "offset", value: String(offset)),
            URLQueryItem(name: "limit", value: "24"),
            URLQueryItem(name: "mature_content", value: "true")
        ]
        
        let data = try await performAuthenticatedRequest(url: components.url!)
        return try JSONDecoder().decode(FeedResponse.self, from: data)
    }
    
    /// Fetches all posts by a specific creator when you tap their name
    func fetchUserGallery(username: String, offset: Int = 0) async throws -> FeedResponse {
        var components = URLComponents(string: "https://www.deviantart.com/api/v1/oauth2/gallery/all")!
        components.queryItems = [
            URLQueryItem(name: "username", value: username),
            URLQueryItem(name: "offset", value: String(offset)),
            URLQueryItem(name: "limit", value: "24"),
            URLQueryItem(name: "mature_content", value: "true")
        ]
        
        let data = try await performAuthenticatedRequest(url: components.url!)
        return try JSONDecoder().decode(FeedResponse.self, from: data)
    }
}
