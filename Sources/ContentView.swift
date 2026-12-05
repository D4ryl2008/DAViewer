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

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "paintbrush.pointed.fill")
                .font(.system(size: 64))
                .foregroundColor(.green)

            Text("DA Viewer")
                .font(.largeTitle.bold())

            Text("Sign in with your DeviantArt account (including Continue with Apple) to browse your feed, watch list, and mature content natively.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            if auth.isLoading {
                ProgressView()
            } else {
                Button(action: { auth.login() }) {
                    Text("Sign In with DeviantArt / Apple")
                        .font(.headline)
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.green)
                        .cornerRadius(12)
                }
                .padding(.horizontal, 32)
            }

            if let error = auth.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
                    .padding(.horizontal)
            }
        }
    }
}

// Plays animated GIFs via WKWebView so animation never stalls as a single frame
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

// Plays MP4/HLS/WebM video deviations with controls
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

// Renders images, animated GIFs, or video deviations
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

// Padlock pill overlaid on paid/tier deviations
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

// Reusable feed post card with padlock badge, clickable creator name, and collapsible More/Less descriptions
struct DeviationCardView: View {
    let item: Deviation
    let isFaved: Bool
    let fullDescription: Bool
    let onToggleFavourite: () -> Void
    let onOpenAuthor: (String) -> Void
    @EnvironmentObject var auth: AuthManager
    @State private var fetchedDescription: String?
    @State private var isLoadingDescription = false
    @State private var isExpanded = false

    private var displayDescription: String {
        if !item.plainDescription.isEmpty {
            return item.plainDescription
        }
        if let fetched = fetchedDescription, !fetched.isEmpty {
            return fetched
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
                } else if isLoadingDescription {
                    Text("Loading description...")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                } else {
                    Button(action: {
                        Task { await loadDescriptionIfNeeded(force: true) }
                    }) {
                        Text("Retry description")
                            .font(.caption.bold())
                            .foregroundColor(.green)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .background(Color(.systemGray6))
        .cornerRadius(12)
        .padding(.horizontal, 8)
        .task(id: item.deviationid) {
            await loadDescriptionIfNeeded(force: false)
        }
    }

    private func loadDescriptionIfNeeded(force: Bool) async {
        guard item.plainDescription.isEmpty else { return }
        if !force && fetchedDescription != nil { return }
        guard !isLoadingDescription else { return }

        isLoadingDescription = true
        defer { isLoadingDescription = false }

        let result = await DeviantArtAPI.fetchDeviationDescription(deviationId: item.deviationid, auth: auth)
        if !result.isEmpty {
            fetchedDescription = result
        } else if force {
            fetchedDescription = ""
        }
    }
}

// MARK: - Home Tab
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
                                Task { await toggleFavourite(item) }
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

    private func toggleFavourite(_ item: Deviation) async {
        do {
            _ = try await DeviantArtAPI.favouriteDeviation(deviationId: item.deviationid, auth: auth)
            favedIDs.insert(item.deviationid)
        } catch {
            statusBanner = "Could not favourite post: \(error.localizedDescription)"
        }
    }

    private func refresh() async {
        isLoading = true
        statusBanner = nil
        defer { isLoading = false }
        do {
            let res = try await DeviantArtAPI.fetchHomeFeed(auth: auth, offset: 0)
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
            let res = try await DeviantArtAPI.fetchHomeFeed(auth: auth, offset: nextOffset)
            let existingIDs = Set(deviations.map { $0.deviationid })
            let newItems = res.safeResults.filter { !existingIDs.contains($0.deviationid) }
            deviations.append(contentsOf: newItems)
            nextOffset = res.next_offset ?? (nextOffset + 24)
            hasMore = res.has_more ?? false
        } catch {}
    }
}

// MARK: - Favourites Tab (3 Wide + Deep Random Across History + Chronological Restore + Similar Feed on Open)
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
                    favedIDs: $favedIDs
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
            do {
                let res = try await DeviantArtAPI.fetchFavourites(auth: auth, offset: offset)
                if !res.safeResults.isEmpty {
                    mergeIntoArchive(res.safeResults)
                }
            } catch {}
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
            let res = try await DeviantArtAPI.fetchFavourites(auth: auth, offset: 0)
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
            let res = try await DeviantArtAPI.fetchFavourites(auth: auth, offset: nextOffset)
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

// MARK: - Vertical Similar Feed (Scroll/swipe down to browse similar & related posts)
struct SimilarFeedView: View {
    let seedDeviation: Deviation
    @Binding var favedIDs: Set<String>
    @EnvironmentObject var auth: AuthManager
    @Environment(\.dismiss) var dismiss

    @State private var items: [Deviation] = []
    @State private var nextOffset: Int = 0
    @State private var fallbackOffset: Int = 0
    @State private var hasMore = true
    @State private var isLoadingMore = false
    @State private var similarError: String?
    @State private var selectedUser: SelectedUser?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    if let similarError {
                        VStack(spacing: 6) {
                            Text(similarError)
                                .font(.caption)
                                .foregroundColor(.orange)
                            Button("Load More Posts") {
                                Task { await loadMoreSimilar(forceRetry: true) }
                            }
                            .font(.caption.bold())
                            .foregroundColor(.green)
                        }
                        .padding(.horizontal)
                    }

                    ForEach(items) { item in
                        DeviationCardView(
                            item: item,
                            isFaved: favedIDs.contains(item.deviationid) || (item.is_favourited == true),
                            fullDescription: true,
                            onToggleFavourite: {
                                Task { await toggleFavourite(item) }
                            },
                            onOpenAuthor: { username in
                                selectedUser = SelectedUser(username: username)
                            }
                        )
                        .onAppear {
                            if item == items.last && !isLoadingMore {
                                Task { await loadMoreSimilar(forceRetry: false) }
                            }
                        }
                    }

                    if isLoadingMore {
                        ProgressView()
                            .padding()
                    } else {
                        Button("Load More Posts") {
                            Task { await loadMoreSimilar(forceRetry: true) }
                        }
                        .font(.subheadline.bold())
                        .foregroundColor(.green)
                        .padding()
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
                    items = [seedDeviation]
                    await loadMoreSimilar(forceRetry: true)
                }
            }
            .sheet(item: $selectedUser) { target in
                UserGallerySheetView(username: target.username)
            }
        }
    }

    private func toggleFavourite(_ item: Deviation) async {
        do {
            _ = try await DeviantArtAPI.favouriteDeviation(deviationId: item.deviationid, auth: auth)
            favedIDs.insert(item.deviationid)
        } catch {}
    }

    private func loadMoreSimilar(forceRetry: Bool) async {
        guard !isLoadingMore else { return }
        if forceRetry {
            hasMore = true
            similarError = nil
        }
        isLoadingMore = true
        defer { isLoadingMore = false }

        let existing = Set(items.map { $0.deviationid })
        var addedCount = 0

        if hasMore {
            do {
                let res = try await DeviantArtAPI.fetchSimilarDeviations(
                    seed: seedDeviation,
                    auth: auth,
                    offset: nextOffset
                )
                let fresh = res.safeResults.filter { !existing.contains($0.deviationid) }
                items.append(contentsOf: fresh)
                nextOffset = res.next_offset ?? (nextOffset + 20)
                hasMore = res.has_more ?? (!fresh.isEmpty)
                addedCount += fresh.count
            } catch {
                hasMore = false
            }
        }

        // Fallback so swiping/scrolling still brings up more posts if similar endpoint stops
        if addedCount == 0 {
            do {
                if let authorName = seedDeviation.author?.username, !authorName.isEmpty {
                    let galleryRes = try await DeviantArtAPI.fetchUserGallery(username: authorName, auth: auth)
                    let currentIDs = Set(items.map { $0.deviationid })
                    let authorMore = galleryRes.safeResults.filter { !currentIDs.contains($0.deviationid) }
                    if !authorMore.isEmpty {
                        items.append(contentsOf: authorMore)
                        addedCount += authorMore.count
                    }
                }
            } catch {}
        }

        if addedCount == 0 {
            do {
                let faveRes = try await DeviantArtAPI.fetchFavourites(auth: auth, offset: fallbackOffset)
                let currentIDs = Set(items.map { $0.deviationid })
                let faveMore = faveRes.safeResults.filter { !currentIDs.contains($0.deviationid) }
                if !faveMore.isEmpty {
                    items.append(contentsOf: faveMore)
                    fallbackOffset = faveRes.next_offset ?? (fallbackOffset + 24)
                    addedCount += faveMore.count
                }
            } catch {}
        }

        if addedCount == 0 && items.count <= 1 {
            similarError = "No extra posts loaded right now."
        }
    }
}

// MARK: - Deviants You Watch Tab
struct WatchedDeviantsView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var friends: [FriendEntry] = []
    @State private var isLoading = false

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
            .refreshable { await loadFriends() }
            .task {
                if friends.isEmpty { await loadFriends() }
            }
        }
    }

    private func loadFriends() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let res = try await DeviantArtAPI.fetchWatchedDeviants(auth: auth)
            friends = res.safeResults
        } catch {}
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
            do {
                let res = try await DeviantArtAPI.fetchUserGallery(username: username, auth: auth)
                deviations = res.safeResults
            } catch {}
        }
        .sheet(item: $similarLaunch) { launch in
            SimilarFeedView(
                seedDeviation: launch.seedDeviation,
                favedIDs: $favedIDs
            )
        }
    }
}
