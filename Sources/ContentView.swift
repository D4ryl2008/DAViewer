import SwiftUI
import WebKit
import AVKit

struct SelectedUser: Identifiable {
    let id = UUID()
    let username: String
}

struct SimilarFeedLaunch: Identifiable {
    let id = UUID()
    let seedDeviation: Deviation
}

struct ContentView: View {
    @EnvironmentObject var auth: AuthManager

    var body: some View {
        if auth.isAuthenticated {
            TabView {
                HomeView()
                    .tabItem {
                        Label("Home", systemImage: "house.fill")
                    }

                FavouritesView()
                    .tabItem {
                        Label("Favourites", systemImage: "star.fill")
                    }

                WatchedDeviantsView()
                    .tabItem {
                        Label("Watching", systemImage: "person.2.fill")
                    }
            }
            .tint(.green)
        } else {
            LoginView()
        }
    }
}

struct LoginView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var showWebLogin = false
    @State private var showTokenSheet = false
    @State private var tokenDraft = ""
    @State private var statusMessage: String?

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "paintbrush.pointed.fill")
                .font(.system(size: 64))
                .foregroundColor(.green)

            Text("DA Viewer")
                .font(.largeTitle.bold())

            Text("Sign in with DeviantArt to browse your feed, favourites, watch list, and mature content.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            if auth.isLoading {
                ProgressView()
            } else {
                Button(action: {
                    statusMessage = nil
                    showWebLogin = true
                }) {
                    Text("Sign In with DeviantArt")
                        .font(.headline)
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.green)
                        .cornerRadius(12)
                }
                .padding(.horizontal, 32)

                Button("Paste Access Token") {
                    tokenDraft = auth.accessToken ?? ""
                    showTokenSheet = true
                }
                .font(.subheadline.bold())
                .foregroundColor(.green)
            }

            if let msg = statusMessage ?? auth.errorMessage {
                Text(msg)
                    .font(.caption)
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
        }
        .sheet(isPresented: $showWebLogin) {
            DeviantArtWebLoginSheet(
                onTokenCaptured: { token in
                    auth.setToken(token)
                    showWebLogin = false
                },
                onError: { err in
                    statusMessage = err
                }
            )
        }
        .sheet(isPresented: $showTokenSheet) {
            NavigationStack {
                Form {
                    Section("DeviantArt OAuth Access Token") {
                        TextField("Paste access_token", text: $tokenDraft)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    }
                    Section {
                        Button("Save Token") {
                            auth.setToken(tokenDraft)
                            showTokenSheet = false
                        }
                        .foregroundColor(.green)
                    }
                }
                .navigationTitle("Access Token")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel") { showTokenSheet = false }
                    }
                }
            }
        }
    }
}

struct DeviantArtWebLoginSheet: View {
    let onTokenCaptured: (String) -> Void
    let onError: (String) -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            OAuthTokenWebView(
                url: URL(string: "https://www.deviantart.com/oauth2/authorize?response_type=token&client_id=1&redirect_uri=https://www.deviantart.com")!,
                onTokenCaptured: { token in
                    onTokenCaptured(token)
                    dismiss()
                },
                onError: { err in
                    onError(err)
                }
            )
            .navigationTitle("DeviantArt Sign In")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}

private struct OAuthTokenWebView: UIViewRepresentable {
    let url: URL
    let onTokenCaptured: (String) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTokenCaptured: onTokenCaptured, onError: onError)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onTokenCaptured: (String) -> Void
        let onError: (String) -> Void

        init(onTokenCaptured: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
            self.onTokenCaptured = onTokenCaptured
            self.onError = onError
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let targetURL = navigationAction.request.url,
               let token = Self.extractToken(from: targetURL) {
                onTokenCaptured(token)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let currentURL = webView.url,
               let token = Self.extractToken(from: currentURL) {
                onTokenCaptured(token)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            onError(error.localizedDescription)
        }

        private static func extractToken(from url: URL) -> String? {
            let combined = [url.fragment, url.query]
                .compactMap { $0 }
                .joined(separator: "&")
            for pair in combined.components(separatedBy: "&") {
                let parts = pair.components(separatedBy: "=")
                if parts.count == 2 && parts[0] == "access_token" && !parts[1].isEmpty {
                    return parts[1].removingPercentEncoding ?? parts[1]
                }
            }
            return nil
        }
    }
}

struct GIFWebView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.scrollView.isScrollEnabled = false
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0">
        <style>
          html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: transparent; overflow: hidden; display: flex; align-items: center; justify-content: center; }
          img { max-width: 100%; max-height: 100%; width: auto; height: auto; object-fit: contain; display: block; }
        </style>
        </head>
        <body>
          <img src="\(url.absoluteString)" />
        </body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: url.deletingLastPathComponent())
    }
}

struct VideoDeviationPlayer: View {
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        VideoPlayer(player: player)
            .onAppear {
                let p = AVPlayer(url: url)
                p.isMuted = false
                player = p
                p.play()
            }
            .onDisappear {
                player?.pause()
                player = nil
            }
    }
}

struct RemoteArtworkView: View {
    let deviation: Deviation?
    let url: URL?
    var contentMode: ContentMode = .fit
    var allowAnimation: Bool = true
    var heightHint: CGFloat? = nil

    @State private var staticImage: UIImage?
    @State private var isLoading = true

    init(deviation: Deviation? = nil, url: URL? = nil, contentMode: ContentMode = .fit, allowAnimation: Bool = true, heightHint: CGFloat? = nil) {
        self.deviation = deviation
        self.url = url ?? deviation?.fullImageURL ?? deviation?.bestThumbURL
        self.contentMode = contentMode
        self.allowAnimation = allowAnimation
        self.heightHint = heightHint
    }

    var body: some View {
        Group {
            if allowAnimation, let vidURL = deviation?.videoURL {
                VideoDeviationPlayer(url: vidURL)
                    .frame(height: heightHint ?? 280)
            } else if allowAnimation, (deviation?.isGIF == true), let gifURL = url {
                GIFWebView(url: gifURL)
                    .frame(height: heightHint ?? 280)
            } else if let img = staticImage {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if isLoading {
                Rectangle()
                    .fill(Color(.systemGray5))
                    .frame(height: heightHint ?? 220)
                    .overlay(ProgressView())
            } else {
                Rectangle()
                    .fill(Color(.systemGray5))
                    .frame(height: heightHint ?? 220)
                    .overlay(
                        Button(action: {
                            Task { await loadImage() }
                        }) {
                            VStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                Text("Retry")
                                    .font(.caption)
                            }
                            .foregroundColor(.secondary)
                        }
                    )
            }
        }
        .task(id: url) {
            await loadImage()
        }
    }

    private func loadImage() async {
        guard let targetURL = url else {
            isLoading = false
            return
        }
        isLoading = true

        let cacheKey = targetURL.absoluteString as NSString
        if let cached = ImageCache.shared.object(forKey: cacheKey) {
            self.staticImage = cached
            self.isLoading = false
            return
        }

        do {
            var req = URLRequest(url: targetURL)
            req.cachePolicy = .returnCacheDataElseLoad
            let (data, _) = try await URLSession.shared.data(for: req)
            if let decoded = UIImage(data: data) {
                ImageCache.shared.setObject(decoded, forKey: cacheKey)
                self.staticImage = decoded
            }
        } catch {}
        self.isLoading = false
    }
}

final class ImageCache {
    static let shared = NSCache<NSString, UIImage>()
}

struct PaidPadlockBadge: View {
    let text: String
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "lock.fill")
                .font(compact ? .caption2.bold() : .caption.bold())
            if !compact {
                Text(text)
                    .font(.caption2.bold())
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 5 : 5)
        .background(Color.orange.opacity(0.92))
        .clipShape(Capsule())
        .shadow(radius: 2)
    }
}

struct DeviationCardView: View {
    let item: Deviation
    let isFaved: Bool
    let fullDescription: Bool
    let onToggleFavourite: () -> Void
    let onOpenAuthor: (String) -> Void
    @State private var isExpanded = false

    private var displayDescription: String {
        if !item.plainDescription.isEmpty {
            return item.plainDescription
        }
        if let title = item.title, !title.isEmpty {
            return title
        }
        return ""
    }

    private var needsExpandToggle: Bool {
        displayDescription.count > 130 || displayDescription.components(separatedBy: .newlines).count > 3
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                AsyncImage(url: URL(string: item.author?.usericon ?? "")) { img in
                    img.resizable().scaledToFill()
                } placeholder: {
                    Color.gray.opacity(0.3)
                }
                .frame(width: 28, height: 28)
                .clipShape(Circle())

                if let username = item.author?.username, !username.isEmpty {
                    Button(action: { onOpenAuthor(username) }) {
                        Text(username)
                            .font(.subheadline.bold())
                            .foregroundColor(.primary)
                            .underline(color: .secondary.opacity(0.5))
                    }
                } else {
                    Text("Unknown")
                        .font(.subheadline.bold())
                }

                if item.isVideo {
                    Text("VIDEO")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.blue.opacity(0.25))
                        .foregroundColor(.blue)
                        .cornerRadius(4)
                } else if item.isGIF {
                    Text("GIF")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.25))
                        .foregroundColor(.green)
                        .cornerRadius(4)
                }

                Spacer()

                if item.is_mature == true {
                    Text("MATURE")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.red.opacity(0.8))
                        .cornerRadius(4)
                }

                Button(action: onToggleFavourite) {
                    Image(systemName: isFaved ? "star.fill" : "star")
                        .foregroundColor(isFaved ? .yellow : .gray)
                        .font(.title3)
                }
            }
            .padding(.horizontal, 12)

            ZStack(alignment: .topTrailing) {
                RemoteArtworkView(
                    deviation: item,
                    url: item.fullImageURL ?? item.bestThumbURL,
                    contentMode: .fit,
                    allowAnimation: !item.isPaidOrLocked
                )
                .frame(maxWidth: .infinity)

                if item.isPaidOrLocked {
                    PaidPadlockBadge(text: item.lockBadgeText, compact: false)
                        .padding(10)
                }
            }

            if item.isPaidOrLocked {
                Text("Paid / tier-locked deviation — full preview may be restricted.")
                    .font(.caption2)
                    .foregroundColor(.orange)
                    .padding(.horizontal, 12)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(item.title ?? "Untitled")
                    .font(.headline)

                if !displayDescription.isEmpty {
                    Text(displayDescription)
                        .font(isExpanded ? .body : .caption)
                        .foregroundColor(isExpanded ? .primary : .secondary)
                        .lineLimit(isExpanded ? nil : 3)
                        .textSelection(.enabled)

                    if needsExpandToggle {
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isExpanded.toggle()
                            }
                        }) {
                            Text(isExpanded ? "Show less" : "More")
                                .font(.caption.bold())
                                .foregroundColor(.green)
                        }
                        .padding(.top, 2)
                    }
                } else if fullDescription {
                    Text("No description provided.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .background(Color(.systemGray6))
        .cornerRadius(12)
        .padding(.horizontal, 8)
    }
}

struct HomeView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var deviations: [Deviation] = []
    @State private var favedIDs: Set<String> = []
    @State private var nextOffset: Int = 0
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var selectedUser: SelectedUser?
    @State private var statusBanner: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    if let banner = statusBanner {
                        Text(banner)
                            .font(.caption)
                            .foregroundColor(.red)
                            .padding(.horizontal)
                    }

                    ForEach(deviations) { item in
                        DeviationCardView(
                            item: item,
                            isFaved: favedIDs.contains(item.deviationid) || (item.is_favourited == true),
                            fullDescription: false,
                            onToggleFavourite: {
                                favedIDs.insert(item.deviationid)
                            },
                            onOpenAuthor: { username in
                                selectedUser = SelectedUser(username: username)
                            }
                        )
                        .onAppear {
                            if item == deviations.last && hasMore && !isLoading {
                                Task { await loadMore() }
                            }
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            .navigationTitle("Home")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: { Task { await refresh() } }) {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Logout") { auth.logout() }
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }
            .refreshable { await refresh() }
            .task {
                if deviations.isEmpty { await refresh() }
            }
            .sheet(item: $selectedUser) { target in
                UserGallerySheetView(username: target.username)
            }
        }
    }

    private func refresh() async {
        isLoading = true
        statusBanner = nil
        defer { isLoading = false }
        do {
            let res: DeviationListResponse = try await DeviantArtAPI.shared.get("feed/home", params: [
                "offset": "0",
                "limit": "24",
                "mature_content": "true"
            ])
            deviations = res.safeResults
            nextOffset = res.next_offset ?? 24
            hasMore = res.has_more ?? false
        } catch {
            statusBanner = "Feed error: \(error.localizedDescription)"
        }
    }

    private func loadMore() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let res: DeviationListResponse = try await DeviantArtAPI.shared.get("feed/home", params: [
                "offset": String(nextOffset),
                "limit": "24",
                "mature_content": "true"
            ])
            let existingIDs = Set(deviations.map { $0.deviationid })
            let newItems = res.safeResults.filter { !existingIDs.contains($0.deviationid) }
            deviations.append(contentsOf: newItems)
            nextOffset = res.next_offset ?? (nextOffset + 24)
            hasMore = res.has_more ?? false
        } catch {}
    }
}

struct FavouritesView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var favourites: [Deviation] = []
    @State private var chronologicalFavourites: [Deviation] = []
    @State private var archivePool: [Deviation] = []
    @State private var favedIDs: Set<String> = []
    @State private var nextOffset: Int = 0
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var isRandomMode = false
    @State private var similarLaunch: SimilarFeedLaunch?
    @State private var errorText: String?

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                if let err = errorText, favourites.isEmpty {
                    Text(err)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding()
                }

                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(favourites) { item in
                        ZStack(alignment: .topTrailing) {
                            GeometryReader { geo in
                                RemoteArtworkView(
                                    deviation: item,
                                    url: item.bestThumbURL ?? item.fullImageURL,
                                    contentMode: .fill,
                                    allowAnimation: false
                                )
                                .frame(width: geo.size.width, height: geo.size.width)
                                .clipped()
                            }
                            .aspectRatio(1, contentMode: .fit)

                            if item.isPaidOrLocked {
                                PaidPadlockBadge(text: item.lockBadgeText, compact: true)
                                    .padding(5)
                            }
                        }
                        .onTapGesture {
                            similarLaunch = SimilarFeedLaunch(seedDeviation: item)
                        }
                        .onAppear {
                            if !isRandomMode && item == chronologicalFavourites.last && hasMore && !isLoading {
                                Task { await loadMore() }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Favourites")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if isRandomMode {
                        Button(action: restoreChronologicalOrder) {
                            Label("Chronological", systemImage: "clock.arrow.circlepath")
                        }
                    }

                    Button(action: {
                        Task { await randomizeAcrossHistory() }
                    }) {
                        Label("Random", systemImage: "die.face.5")
                    }
                }
            }
            .refreshable { await refresh() }
            .task {
                if chronologicalFavourites.isEmpty { await refresh() }
            }
            .sheet(item: $similarLaunch) { launch in
                SimilarFeedView(
                    seedDeviation: launch.seedDeviation,
                    favedIDs: $favedIDs,
                    pool: archivePool.isEmpty ? chronologicalFavourites : archivePool
                )
            }
        }
    }

    private func restoreChronologicalOrder() {
        isRandomMode = false
        withAnimation(.easeInOut(duration: 0.25)) {
            favourites = chronologicalFavourites
        }
    }

    private func mergeIntoArchive(_ items: [Deviation]) {
        var seen = Set(archivePool.map { $0.deviationid })
        for item in items where !seen.contains(item.deviationid) {
            seen.insert(item.deviationid)
            archivePool.append(item)
        }
    }

    private func randomizeAcrossHistory() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        mergeIntoArchive(chronologicalFavourites)

        var pagesFetched = 0
        while hasMore && pagesFetched < 20 {
            let loaded = await appendNextPage()
            pagesFetched += 1
            if loaded == 0 { break }
        }

        let deepOffsets = [300, 600, 1000, 1500, 2200, 3000].shuffled().prefix(3)
        for offset in deepOffsets {
            if let res: DeviationListResponse = try? await DeviantArtAPI.shared.get("collections/all", params: [
                "offset": String(offset),
                "limit": "24",
                "mature_content": "true"
            ]), !res.safeResults.isEmpty {
                mergeIntoArchive(res.safeResults)
            }
        }

        isRandomMode = true
        withAnimation(.spring()) {
            favourites = archivePool.shuffled()
        }
    }

    private func refresh() async {
        isLoading = true
        errorText = nil
        isRandomMode = false
        defer { isLoading = false }
        do {
            let res: DeviationListResponse = try await DeviantArtAPI.shared.get("collections/all", params: [
                "offset": "0",
                "limit": "24",
                "mature_content": "true"
            ])
            chronologicalFavourites = res.safeResults
            archivePool = res.safeResults
            favourites = res.safeResults
            nextOffset = res.next_offset ?? 24
            hasMore = res.has_more ?? false
            if favourites.isEmpty {
                errorText = "No favourites returned for your account."
            }
        } catch {
            errorText = "Favourites error: \(error.localizedDescription)"
        }
    }

    @discardableResult
    private func appendNextPage() async -> Int {
        do {
            let res: DeviationListResponse = try await DeviantArtAPI.shared.get("collections/all", params: [
                "offset": String(nextOffset),
                "limit": "24",
                "mature_content": "true"
            ])
            let existingIDs = Set(chronologicalFavourites.map { $0.deviationid })
            let newItems = res.safeResults.filter { !existingIDs.contains($0.deviationid) }
            chronologicalFavourites.append(contentsOf: newItems)
            mergeIntoArchive(newItems)
            if !isRandomMode {
                favourites = chronologicalFavourites
            }
            nextOffset = res.next_offset ?? (nextOffset + 24)
            hasMore = res.has_more ?? false
            return newItems.count
        } catch {
            hasMore = false
            return 0
        }
    }

    private func loadMore() async {
        isLoading = true
        defer { isLoading = false }
        _ = await appendNextPage()
    }
}

struct SimilarFeedView: View {
    let seedDeviation: Deviation
    @Binding var favedIDs: Set<String>
    let pool: [Deviation]
    @Environment(\.dismiss) var dismiss

    @State private var items: [Deviation] = []
    @State private var selectedUser: SelectedUser?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    ForEach(items) { item in
                        DeviationCardView(
                            item: item,
                            isFaved: favedIDs.contains(item.deviationid) || (item.is_favourited == true),
                            fullDescription: true,
                            onToggleFavourite: {
                                favedIDs.insert(item.deviationid)
                            },
                            onOpenAuthor: { username in
                                selectedUser = SelectedUser(username: username)
                            }
                        )
                    }
                }
                .padding(.vertical, 10)
            }
            .navigationTitle("Similar to \(seedDeviation.title ?? "Post")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                if items.isEmpty {
                    let others = pool.filter { $0.deviationid != seedDeviation.deviationid }.shuffled()
                    items = [seedDeviation] + others
                }
            }
            .sheet(item: $selectedUser) { target in
                UserGallerySheetView(username: target.username)
            }
        }
    }
}

struct WatchedDeviantsView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var friends: [FriendEntry] = []

    var body: some View {
        NavigationStack {
            List(friends) { entry in
                NavigationLink(destination: UserGalleryView(username: entry.user.username)) {
                    HStack(spacing: 12) {
                        AsyncImage(url: URL(string: entry.user.usericon ?? "")) { img in
                            img.resizable().scaledToFill()
                        } placeholder: {
                            Color.gray.opacity(0.3)
                        }
                        .frame(width: 40, height: 40)
                        .clipShape(Circle())

                        Text(entry.user.username)
                            .font(.headline)
                    }
                }
            }
            .navigationTitle("Deviants You Watch")
            .task {
                if friends.isEmpty {
                    friends = await loadFriends()
                }
            }
        }
    }

    private func loadFriends() async -> [FriendEntry] {
        guard let res: FriendsResponse = try? await DeviantArtAPI.shared.get("user/friends", params: [
            "limit": "50"
        ]) else {
            return []
        }
        return res.safeResults
    }
}

struct UserGallerySheetView: View {
    let username: String
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            UserGalleryView(username: username)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

struct UserGalleryView: View {
    let username: String
    @EnvironmentObject var auth: AuthManager
    @State private var deviations: [Deviation] = []
    @State private var favedIDs: Set<String> = []
    @State private var similarLaunch: SimilarFeedLaunch?

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2)
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(deviations) { item in
                    ZStack(alignment: .topTrailing) {
                        GeometryReader { geo in
                            RemoteArtworkView(
                                deviation: item,
                                url: item.bestThumbURL ?? item.fullImageURL,
                                contentMode: .fill,
                                allowAnimation: false
                            )
                            .frame(width: geo.size.width, height: geo.size.width)
                            .clipped()
                        }
                        .aspectRatio(1, contentMode: .fit)

                        if item.isPaidOrLocked {
                            PaidPadlockBadge(text: item.lockBadgeText, compact: true)
                                .padding(5)
                        }
                    }
                    .onTapGesture {
                        similarLaunch = SimilarFeedLaunch(seedDeviation: item)
                    }
                }
            }
        }
        .navigationTitle(username)
        .task {
            if deviations.isEmpty {
                deviations = await loadGallery()
            }
        }
        .sheet(item: $similarLaunch) { launch in
            SimilarFeedView(
                seedDeviation: launch.seedDeviation,
                favedIDs: $favedIDs,
                pool: deviations
            )
        }
    }

    private func loadGallery() async -> [Deviation] {
        guard let res: DeviationListResponse = try? await DeviantArtAPI.shared.get("gallery/all", params: [
            "username": username,
            "limit": "24",
            "mature_content": "true"
        ]) else {
            return []
        }
        return res.safeResults
    }
}
