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

struct FullScreenPostLaunch: Identifiable {
    let id = UUID()
    let deviation: Deviation
}

enum FavouriteSortFilter: String, CaseIterable, Identifiable {
    case newest = "Newest"
    case oldest = "Oldest"
    case photos = "Photos"
    case videos = "Videos"
    case gifs = "GIFs"

    var id: String { rawValue }
}

enum ProfileSortOrder: String, CaseIterable, Identifiable {
    case newest = "Newest"
    case oldest = "Oldest"
    case mostRelevant = "Most Relevant"

    var id: String { rawValue }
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

                Button(action: { auth.openInExternalBrowser() }) {
                    Text("Open Sign-In in Browser")
                        .font(.subheadline.bold())
                        .foregroundColor(.green)
                }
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

struct FullScreenPostView: View {
    let deviation: Deviation
    let isFaved: Bool
    let isFollowing: Bool
    let onToggleFavourite: () -> Void
    let onToggleFollow: () -> Void
    let onOpenAuthor: (String) -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ZStack(alignment: .topTrailing) {
                            RemoteArtworkView(
                                deviation: deviation,
                                url: deviation.fullImageURL ?? deviation.bestThumbURL,
                                contentMode: .fit,
                                allowAnimation: !deviation.isPaidOrLocked,
                                heightHint: deviation.isVideo || deviation.isGIF ? 420 : nil
                            )
                            .frame(maxWidth: .infinity)

                            if deviation.isPaidOrLocked {
                                PaidPadlockBadge(text: deviation.lockBadgeText, compact: false)
                                    .padding(12)
                            }
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                AsyncImage(url: URL(string: deviation.author?.usericon ?? "")) { img in
                                    img.resizable().scaledToFill()
                                } placeholder: {
                                    Color.gray.opacity(0.3)
                                }
                                .frame(width: 34, height: 34)
                                .clipShape(Circle())

                                if let username = deviation.author?.username, !username.isEmpty {
                                    Button(action: {
                                        dismiss()
                                        onOpenAuthor(username)
                                    }) {
                                        Text(username)
                                            .font(.headline)
                                            .foregroundColor(.white)
                                    }

                                    Button(action: onToggleFollow) {
                                        Text(isFollowing ? "Following" : "Follow")
                                            .font(.caption.bold())
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(isFollowing ? Color.gray.opacity(0.35) : Color.green)
                                            .foregroundColor(isFollowing ? .white : .black)
                                            .clipShape(Capsule())
                                    }
                                }

                                Spacer()

                                Button(action: onToggleFavourite) {
                                    Image(systemName: isFaved ? "star.fill" : "star")
                                        .foregroundColor(isFaved ? .yellow : .white)
                                        .font(.title2)
                                }
                            }

                            Text(deviation.title ?? "Untitled")
                                .font(.title3.bold())
                                .foregroundColor(.white)

                            if !deviation.plainDescription.isEmpty {
                                Text(deviation.plainDescription)
                                    .font(.body)
                                    .foregroundColor(.white.opacity(0.9))
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 24)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                        .foregroundColor(.green)
                }
            }
        }
        .onAppear {
            ViewHistoryTracker.recordView(deviationId: deviation.deviationid)
        }
    }
}

struct DeviationCardView: View {
    let item: Deviation
    let isFaved: Bool
    let isFollowing: Bool
    let fullDescription: Bool
    let onToggleFavourite: () -> Void
    let onToggleFollow: () -> Void
    let onOpenAuthor: (String) -> Void
    var onOpenFullScreen: (() -> Void)? = nil
    @EnvironmentObject var auth: AuthManager
    @State private var fetchedDescription: String?
    @State private var isExpanded = false

    private var displayDescription: String {
        if !item.plainDescription.isEmpty {
            return item.plainDescription
        }
        return fetchedDescription ?? ""
    }

    private var needsExpandToggle: Bool {
        displayDescription.count > 130 || displayDescription.components(separatedBy: .newlines).count > 3
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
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
                            .lineLimit(1)
                    }

                    Button(action: onToggleFollow) {
                        Text(isFollowing ? "Following" : "Follow")
                            .font(.caption2.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(isFollowing ? Color(.systemGray4) : Color.green.opacity(0.85))
                            .foregroundColor(isFollowing ? .primary : .black)
                            .clipShape(Capsule())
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
                .contentShape(Rectangle())
                .onTapGesture {
                    ViewHistoryTracker.recordView(deviationId: item.deviationid)
                    onOpenFullScreen?()
                }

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
                    .onTapGesture {
                        ViewHistoryTracker.recordView(deviationId: item.deviationid)
                        onOpenFullScreen?()
                    }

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
        .task(id: item.deviationid) {
            if item.plainDescription.isEmpty && fetchedDescription == nil {
                fetchedDescription = await DeviantArtAPI.fetchDeviationDescription(deviationId: item.deviationid, auth: auth)
            }
        }
    }
}

// MARK: - Home Tab
struct HomeView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var deviations: [Deviation] = []
    @State private var favedIDs: Set<String> = []
    @State private var unfavedIDs: Set<String> = []
    @State private var followingUsernames: Set<String> = []
    @State private var nextOffset: Int = 0
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var selectedUser: SelectedUser?
    @State private var fullScreenPost: FullScreenPostLaunch?
    @State private var statusBanner: String?

    private func isItemFaved(_ item: Deviation) -> Bool {
        if unfavedIDs.contains(item.deviationid) { return false }
        return favedIDs.contains(item.deviationid) || (item.is_favourited == true)
    }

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
                        let authorName = item.author?.username ?? ""
                        DeviationCardView(
                            item: item,
                            isFaved: isItemFaved(item),
                            isFollowing: followingUsernames.contains(authorName.lowercased()),
                            fullDescription: false,
                            onToggleFavourite: {
                                Task { await toggleFavourite(item) }
                            },
                            onToggleFollow: {
                                guard !authorName.isEmpty else { return }
                                Task { await toggleFollow(username: authorName) }
                            },
                            onOpenAuthor: { username in
                                selectedUser = SelectedUser(username: username)
                            },
                            onOpenFullScreen: {
                                fullScreenPost = FullScreenPostLaunch(deviation: item)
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
                await loadInitialFollowing()
            }
            .sheet(item: $selectedUser) { target in
                UserGallerySheetView(
                    username: target.username,
                    followingUsernames: $followingUsernames
                )
            }
            .fullScreenCover(item: $fullScreenPost) { launch in
                let authorName = launch.deviation.author?.username ?? ""
                FullScreenPostView(
                    deviation: launch.deviation,
                    isFaved: isItemFaved(launch.deviation),
                    isFollowing: followingUsernames.contains(authorName.lowercased()),
                    onToggleFavourite: {
                        Task { await toggleFavourite(launch.deviation) }
                    },
                    onToggleFollow: {
                        guard !authorName.isEmpty else { return }
                        Task { await toggleFollow(username: authorName) }
                    },
                    onOpenAuthor: { username in
                        selectedUser = SelectedUser(username: username)
                    }
                )
            }
        }
    }

    private func loadInitialFollowing() async {
        do {
            let res = try await DeviantArtAPI.fetchWatchedDeviants(auth: auth, offset: 0)
            followingUsernames = Set(res.safeResults.map { $0.user.username.lowercased() })
        } catch {}
    }

    private func toggleFavourite(_ item: Deviation) async {
        let currentlyFaved = isItemFaved(item)
        do {
            if currentlyFaved {
                _ = try await DeviantArtAPI.unfavouriteDeviation(deviationId: item.deviationid, auth: auth)
                favedIDs.remove(item.deviationid)
                unfavedIDs.insert(item.deviationid)
            } else {
                _ = try await DeviantArtAPI.favouriteDeviation(deviationId: item.deviationid, auth: auth)
                unfavedIDs.remove(item.deviationid)
                favedIDs.insert(item.deviationid)
            }
            statusBanner = nil
        } catch {
            statusBanner = "Favourite update failed: \(error.localizedDescription)"
        }
    }

    private func toggleFollow(username: String) async {
        let key = username.lowercased()
        let currentlyFollowing = followingUsernames.contains(key)
        do {
            if currentlyFollowing {
                _ = try await DeviantArtAPI.unfollowUser(username: username, auth: auth)
                followingUsernames.remove(key)
            } else {
                _ = try await DeviantArtAPI.followUser(username: username, auth: auth)
                followingUsernames.insert(key)
            }
            statusBanner = nil
        } catch {
            statusBanner = "Follow update failed: \(error.localizedDescription)"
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

// MARK: - Favourites Tab
struct FavouritesView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var displayedFavourites: [Deviation] = []
    @State private var chronologicalFavourites: [Deviation] = []
    @State private var deepRandomPool: [Deviation] = []
    @State private var recentlyShownRandomIDs: Set<String> = []
    @State private var favedIDs: Set<String> = []
    @State private var unfavedIDs: Set<String> = []
    @State private var followingUsernames: Set<String> = []
    @State private var nextOffset: Int = 0
    @State private var maxKnownOffset: Int = 12500
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var activeFilter: FavouriteSortFilter = .newest
    @State private var isRandomMode = false
    @State private var similarLaunch: SimilarFeedLaunch?
    @State private var selectedUser: SelectedUser?
    @State private var statusText: String?

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(displayedFavourites) { item in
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
                            ViewHistoryTracker.recordView(deviationId: item.deviationid)
                            similarLaunch = SimilarFeedLaunch(seedDeviation: item)
                        }
                        .onAppear {
                            if !isRandomMode && activeFilter == .newest && item == chronologicalFavourites.last && hasMore && !isLoading {
                                Task { await loadMore() }
                            }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 6) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(FavouriteSortFilter.allCases) { filter in
                                let isSelected = (!isRandomMode && activeFilter == filter)
                                Button(action: {
                                    Task { await selectFilter(filter) }
                                }) {
                                    HStack(spacing: 5) {
                                        Image(systemName: iconName(for: filter))
                                            .font(.caption2.bold())
                                        Text(filter.rawValue)
                                            .font(.caption.bold())
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(isSelected ? Color.green : Color(.systemGray5))
                                    .foregroundColor(isSelected ? .black : .primary)
                                    .clipShape(Capsule())
                                }
                            }

                            Button(action: {
                                Task { await randomizeAcrossAll12kPlus() }
                            }) {
                                HStack(spacing: 5) {
                                    Image(systemName: "die.face.5.fill")
                                        .font(.caption2.bold())
                                    Text("Randomize")
                                        .font(.caption.bold())
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(isRandomMode ? Color.green : Color(.systemGray4))
                                .foregroundColor(isRandomMode ? .black : .green)
                                .clipShape(Capsule())
                            }
                        }
                        .padding(.horizontal, 10)
                    }

                    if let status = statusText {
                        HStack {
                            Text(status)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            if isLoading {
                                ProgressView().scaleEffect(0.8)
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                }
                .padding(.vertical, 8)
                .background(.ultraThinMaterial)
            }
            .navigationTitle("Favourites")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await refresh() }
            .task {
                if chronologicalFavourites.isEmpty { await refresh() }
            }
            .sheet(item: $similarLaunch) { launch in
                SimilarFeedView(
                    seedDeviation: launch.seedDeviation,
                    favedIDs: $favedIDs,
                    unfavedIDs: $unfavedIDs,
                    followingUsernames: $followingUsernames,
                    onUnfavourited: { removedID in
                        removeUnfavouritedFromLists(removedID)
                    }
                )
            }
            .sheet(item: $selectedUser) { target in
                UserGallerySheetView(
                    username: target.username,
                    followingUsernames: $followingUsernames
                )
            }
        }
    }

    private func iconName(for filter: FavouriteSortFilter) -> String {
        switch filter {
        case .newest: return "arrow.down.circle"
        case .oldest: return "arrow.up.circle"
        case .photos: return "photo"
        case .videos: return "video.fill"
        case .gifs: return "sparkles.rectangle.stack"
        }
    }

    private func removeUnfavouritedFromLists(_ id: String) {
        chronologicalFavourites.removeAll { $0.deviationid == id }
        deepRandomPool.removeAll { $0.deviationid == id }
        displayedFavourites.removeAll { $0.deviationid == id }
    }

    private func selectFilter(_ filter: FavouriteSortFilter) async {
        isRandomMode = false
        activeFilter = filter
        statusText = nil

        switch filter {
        case .newest:
            displayedFavourites = chronologicalFavourites

        case .oldest:
            isLoading = true
            statusText = "Loading oldest favourites..."
            defer { isLoading = false; statusText = nil }

            let sampleOffsets = [200, 600, 1200, 2000, 3500, 5000, 7500, 10000, 12000]
            var collected = chronologicalFavourites
            var seen = Set(collected.map { $0.deviationid })

            for off in sampleOffsets {
                if let res = try? await DeviantArtAPI.fetchFavourites(auth: auth, offset: off, limit: 24) {
                    if let est = res.estimated_total, est > maxKnownOffset {
                        maxKnownOffset = est
                    }
                    for item in res.safeResults where !seen.contains(item.deviationid) {
                        seen.insert(item.deviationid)
                        collected.append(item)
                    }
                }
            }
            displayedFavourites = Array(collected.reversed())

        case .photos:
            if chronologicalFavourites.count < 150 {
                await fetchBackgroundSample(offsets: [24, 120, 400, 1200, 3000, 6000, 9500])
            }
            let allKnown = mergeUnique(chronologicalFavourites, with: deepRandomPool)
            displayedFavourites = allKnown.filter { !$0.isVideo && !$0.isGIF }
            statusText = "\(displayedFavourites.count) photos loaded"

        case .videos:
            if chronologicalFavourites.count < 150 {
                await fetchBackgroundSample(offsets: [24, 120, 400, 1200, 3000, 6000, 9500])
            }
            let allKnown = mergeUnique(chronologicalFavourites, with: deepRandomPool)
            displayedFavourites = allKnown.filter { $0.isVideo }
            statusText = "\(displayedFavourites.count) videos loaded"

        case .gifs:
            if chronologicalFavourites.count < 150 {
                await fetchBackgroundSample(offsets: [24, 120, 400, 1200, 3000, 6000, 9500])
            }
            let allKnown = mergeUnique(chronologicalFavourites, with: deepRandomPool)
            displayedFavourites = allKnown.filter { $0.isGIF }
            statusText = "\(displayedFavourites.count) GIFs loaded"
        }
    }

    private func mergeUnique(_ a: [Deviation], with b: [Deviation]) -> [Deviation] {
        var seen = Set<String>()
        var out: [Deviation] = []
        for item in (a + b) where seen.insert(item.deviationid).inserted {
            out.append(item)
        }
        return out
    }

    private func fetchBackgroundSample(offsets: [Int]) async {
        isLoading = true
        defer { isLoading = false }
        var seen = Set(deepRandomPool.map { $0.deviationid })
        for off in offsets {
            if let res = try? await DeviantArtAPI.fetchFavourites(auth: auth, offset: off, limit: 24) {
                for item in res.safeResults where !seen.contains(item.deviationid) {
                    seen.insert(item.deviationid)
                    deepRandomPool.append(item)
                }
            }
        }
    }

    private func randomizeAcrossAll12kPlus() async {
        guard !isLoading else { return }
        isLoading = true
        isRandomMode = true
        statusText = "Randomizing across your 12k+ favourites..."
        defer { isLoading = false }

        let upperBound = max(maxKnownOffset, 12500)
        var randomOffsets: [Int] = [0]
        for _ in 0..<12 {
            randomOffsets.append(Int.random(in: 0...upperBound))
        }

        var freshBatch: [Deviation] = []
        var seen = Set<String>()

        for off in randomOffsets {
            do {
                let res = try await DeviantArtAPI.fetchFavourites(auth: auth, offset: off, limit: 24)
                if let est = res.estimated_total, est > maxKnownOffset {
                    maxKnownOffset = est
                }
                for item in res.safeResults where !seen.contains(item.deviationid) {
                    seen.insert(item.deviationid)
                    freshBatch.append(item)
                }
            } catch {}
        }

        for item in freshBatch where !deepRandomPool.contains(where: { $0.deviationid == item.deviationid }) {
            deepRandomPool.append(item)
        }

        let combinedPool = mergeUnique(freshBatch, with: deepRandomPool.shuffled())
        let unseenInSession = combinedPool.filter { !recentlyShownRandomIDs.contains($0.deviationid) }
        let ordered = (unseenInSession + combinedPool.filter { recentlyShownRandomIDs.contains($0.deviationid) })

        for item in ordered.prefix(72) {
            recentlyShownRandomIDs.insert(item.deviationid)
        }
        if recentlyShownRandomIDs.count > 1500 {
            recentlyShownRandomIDs.removeAll()
        }

        withAnimation(.spring()) {
            displayedFavourites = ordered
        }
        statusText = "Randomized across \(deepRandomPool.count) sampled items"
    }

    private func refresh() async {
        isLoading = true
        statusText = nil
        isRandomMode = false
        activeFilter = .newest
        defer { isLoading = false }
        do {
            let res = try await DeviantArtAPI.fetchFavourites(auth: auth, offset: 0, limit: 24)
            if let est = res.estimated_total, est > maxKnownOffset {
                maxKnownOffset = est
            }
            chronologicalFavourites = res.safeResults
            deepRandomPool = mergeUnique(deepRandomPool, with: res.safeResults)
            displayedFavourites = res.safeResults
            nextOffset = res.next_offset ?? 24
            hasMore = res.has_more ?? false
            if displayedFavourites.isEmpty {
                statusText = "No favourites returned for your account."
            }
        } catch {
            statusText = "Favourites error: \(error.localizedDescription)"
        }
    }

    private func loadMore() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let res = try await DeviantArtAPI.fetchFavourites(auth: auth, offset: nextOffset, limit: 24)
            if let est = res.estimated_total, est > maxKnownOffset {
                maxKnownOffset = est
            }
            let existingIDs = Set(chronologicalFavourites.map { $0.deviationid })
            let newItems = res.safeResults.filter { !existingIDs.contains($0.deviationid) }
            chronologicalFavourites.append(contentsOf: newItems)
            deepRandomPool = mergeUnique(deepRandomPool, with: newItems)
            if !isRandomMode && activeFilter == .newest {
                displayedFavourites = chronologicalFavourites
            }
            nextOffset = res.next_offset ?? (nextOffset + 24)
            hasMore = res.has_more ?? false
        } catch {}
    }
}

// MARK: - Vertical Similar Feed
struct SimilarFeedView: View {
    let seedDeviation: Deviation
    @Binding var favedIDs: Set<String>
    @Binding var unfavedIDs: Set<String>
    @Binding var followingUsernames: Set<String>
    var onUnfavourited: ((String) -> Void)? = nil

    @EnvironmentObject var auth: AuthManager
    @Environment(\.dismiss) var dismiss

    @State private var items: [Deviation] = []
    @State private var nextOffset: Int = 0
    @State private var hasMore = true
    @State private var isLoadingMore = false
    @State private var selectedUser: SelectedUser?
    @State private var fullScreenPost: FullScreenPostLaunch?

    private func isItemFaved(_ item: Deviation) -> Bool {
        if unfavedIDs.contains(item.deviationid) { return false }
        return favedIDs.contains(item.deviationid) || (item.is_favourited == true)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    ForEach(items) { item in
                        let authorName = item.author?.username ?? ""
                        DeviationCardView(
                            item: item,
                            isFaved: isItemFaved(item),
                            isFollowing: followingUsernames.contains(authorName.lowercased()),
                            fullDescription: true,
                            onToggleFavourite: {
                                Task { await toggleFavourite(item) }
                            },
                            onToggleFollow: {
                                guard !authorName.isEmpty else { return }
                                Task { await toggleFollow(username: authorName) }
                            },
                            onOpenAuthor: { username in
                                selectedUser = SelectedUser(username: username)
                            },
                            onOpenFullScreen: {
                                fullScreenPost = FullScreenPostLaunch(deviation: item)
                            }
                        )
                        .onAppear {
                            ViewHistoryTracker.recordView(deviationId: item.deviationid)
                            if item == items.last && hasMore && !isLoadingMore {
                                Task { await loadMoreSimilar() }
                            }
                        }
                    }

                    if isLoadingMore {
                        ProgressView()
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
                    ViewHistoryTracker.recordView(deviationId: seedDeviation.deviationid)
                    items = [seedDeviation]
                    await loadMoreSimilar()
                }
            }
            .sheet(item: $selectedUser) { target in
                UserGallerySheetView(
                    username: target.username,
                    followingUsernames: $followingUsernames
                )
            }
            .fullScreenCover(item: $fullScreenPost) { launch in
                let authorName = launch.deviation.author?.username ?? ""
                FullScreenPostView(
                    deviation: launch.deviation,
                    isFaved: isItemFaved(launch.deviation),
                    isFollowing: followingUsernames.contains(authorName.lowercased()),
                    onToggleFavourite: {
                        Task { await toggleFavourite(launch.deviation) }
                    },
                    onToggleFollow: {
                        guard !authorName.isEmpty else { return }
                        Task { await toggleFollow(username: authorName) }
                    },
                    onOpenAuthor: { username in
                        selectedUser = SelectedUser(username: username)
                    }
                )
            }
        }
    }

    private func toggleFavourite(_ item: Deviation) async {
        let currentlyFaved = isItemFaved(item)
        do {
            if currentlyFaved {
                _ = try await DeviantArtAPI.unfavouriteDeviation(deviationId: item.deviationid, auth: auth)
                favedIDs.remove(item.deviationid)
                unfavedIDs.insert(item.deviationid)
                onUnfavourited?(item.deviationid)
            } else {
                _ = try await DeviantArtAPI.favouriteDeviation(deviationId: item.deviationid, auth: auth)
                unfavedIDs.remove(item.deviationid)
                favedIDs.insert(item.deviationid)
            }
        } catch {}
    }

    private func toggleFollow(username: String) async {
        let key = username.lowercased()
        let currentlyFollowing = followingUsernames.contains(key)
        do {
            if currentlyFollowing {
                _ = try await DeviantArtAPI.unfollowUser(username: username, auth: auth)
                followingUsernames.remove(key)
            } else {
                _ = try await DeviantArtAPI.followUser(username: username, auth: auth)
                followingUsernames.insert(key)
            }
        } catch {}
    }

    private func loadMoreSimilar() async {
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let res = try await DeviantArtAPI.fetchSimilarDeviations(
                seed: seedDeviation,
                auth: auth,
                offset: nextOffset
            )
            let existing = Set(items.map { $0.deviationid })
            let fresh = res.safeResults.filter { !existing.contains($0.deviationid) }
            items.append(contentsOf: fresh)
            nextOffset = res.next_offset ?? (nextOffset + 20)
            hasMore = res.has_more ?? false
        } catch {}
    }
}

// MARK: - Deviants You Watch Tab
struct WatchedDeviantsView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var friends: [FriendEntry] = []
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(friends) { entry in
                    HStack(spacing: 12) {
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

                        Spacer()

                        Button(role: .destructive, action: {
                            Task { await unfollow(entry.user.username) }
                        }) {
                            Text("Unfollow")
                                .font(.caption.bold())
                        }
                        .buttonStyle(.bordered)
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

    private func unfollow(_ username: String) async {
        do {
            _ = try await DeviantArtAPI.unfollowUser(username: username, auth: auth)
            friends.removeAll { $0.user.username.lowercased() == username.lowercased() }
        } catch {}
    }
}

struct UserGallerySheetView: View {
    let username: String
    @Binding var followingUsernames: Set<String>
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var auth: AuthManager

    private var isFollowing: Bool {
        followingUsernames.contains(username.lowercased())
    }

    var body: some View {
        NavigationStack {
            UserGalleryView(username: username)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: {
                            Task {
                                let key = username.lowercased()
                                do {
                                    if isFollowing {
                                        _ = try await DeviantArtAPI.unfollowUser(username: username, auth: auth)
                                        followingUsernames.remove(key)
                                    } else {
                                        _ = try await DeviantArtAPI.followUser(username: username, auth: auth)
                                        followingUsernames.insert(key)
                                    }
                                } catch {}
                            }
                        }) {
                            Text(isFollowing ? "Following" : "Follow")
                                .font(.subheadline.bold())
                                .foregroundColor(isFollowing ? .secondary : .green)
                        }
                    }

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
    @State private var rawDeviations: [Deviation] = []
    @State private var displayedDeviations: [Deviation] = []
    @State private var sortOrder: ProfileSortOrder = .newest
    @State private var favedIDs: Set<String> = []
    @State private var unfavedIDs: Set<String> = []
    @State private var followingUsernames: Set<String> = []
    @State private var similarLaunch: SimilarFeedLaunch?

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2)
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(displayedDeviations) { item in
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
                        ViewHistoryTracker.recordView(deviationId: item.deviationid)
                        similarLaunch = SimilarFeedLaunch(seedDeviation: item)
                    }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ProfileSortOrder.allCases) { order in
                        let selected = sortOrder == order
                        Button(action: {
                            sortOrder = order
                            recomputeSortedGallery()
                        }) {
                            Text(order.rawValue)
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(selected ? Color.green : Color(.systemGray5))
                                .foregroundColor(selected ? .black : .primary)
                                .clipShape(Capsule())
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .background(.ultraThinMaterial)
        }
        .navigationTitle(username)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                let res = try await DeviantArtAPI.fetchUserGallery(username: username, auth: auth)
                rawDeviations = res.safeResults
                recomputeSortedGallery()
            } catch {}
        }
        .sheet(item: $similarLaunch) { launch in
            SimilarFeedView(
                seedDeviation: launch.seedDeviation,
                favedIDs: $favedIDs,
                unfavedIDs: $unfavedIDs,
                followingUsernames: $followingUsernames
            )
        }
    }

    private func relevanceScore(for item: Deviation, index: Int) -> Int {
        var score = max(0, 500 - index)
        if favedIDs.contains(item.deviationid) || item.is_favourited == true {
            score += 250
        }
        if item.isVideo || item.isGIF {
            score += 40
        }
        if !(item.plainDescription.isEmpty) {
            score += 20
        }
        return score
    }

    private func recomputeSortedGallery() {
        switch sortOrder {
        case .newest:
            displayedDeviations = rawDeviations
        case .oldest:
            displayedDeviations = Array(rawDeviations.reversed())
        case .mostRelevant:
            let indexed = Array(rawDeviations.enumerated())
            displayedDeviations = indexed
                .sorted { relevanceScore(for: $0.element, index: $0.offset) > relevanceScore(for: $1.element, index: $1.offset) }
                .map { $0.element }
        }
    }
}
