import SwiftUI
import WebKit
import AVKit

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
                    .frame(height: heightHint ?? 260)
            } else if allowAnimation, (deviation?.isGIF == true), let gifURL = url {
                GIFWebView(url: gifURL)
                    .frame(height: heightHint ?? 260)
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

struct DetailSelection: Identifiable {
    let id = UUID()
    let items: [Deviation]
    let startIndex: Int
}

// MARK: - Home Tab
struct HomeView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var deviations: [Deviation] = []
    @State private var favedIDs: Set<String> = []
    @State private var nextOffset: Int = 0
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var detailSelection: DetailSelection?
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

                    ForEach(Array(deviations.enumerated()), id: \.element.id) { index, item in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                AsyncImage(url: URL(string: item.author?.usericon ?? "")) { img in
                                    img.resizable().scaledToFill()
                                } placeholder: {
                                    Color.gray.opacity(0.3)
                                }
                                .frame(width: 28, height: 28)
                                .clipShape(Circle())

                                Text(item.author?.username ?? "Unknown")
                                    .font(.subheadline.bold())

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

                                Button(action: {
                                    Task { await toggleFavourite(item) }
                                }) {
                                    let isFaved = favedIDs.contains(item.deviationid) || (item.is_favourited == true)
                                    Image(systemName: isFaved ? "star.fill" : "star")
                                        .foregroundColor(isFaved ? .yellow : .gray)
                                        .font(.title3)
                                }
                            }
                            .padding(.horizontal, 12)

                            RemoteArtworkView(
                                deviation: item,
                                url: item.fullImageURL ?? item.bestThumbURL,
                                contentMode: .fit,
                                allowAnimation: true
                            )
                            .frame(maxWidth: .infinity)
                            .onTapGesture {
                                detailSelection = DetailSelection(items: deviations, startIndex: index)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title ?? "Untitled")
                                    .font(.headline)

                                if !item.plainDescription.isEmpty {
                                    Text(item.plainDescription)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(4)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 10)
                        }
                        .background(Color(.systemGray6))
                        .cornerRadius(12)
                        .padding(.horizontal, 8)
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
            .sheet(item: $detailSelection) { sel in
                DeviationPagerView(
                    items: sel.items,
                    startIndex: sel.startIndex,
                    favedIDs: $favedIDs,
                    onToggleFavourite: { dev in
                        Task { await toggleFavourite(dev) }
                    }
                )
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

// MARK: - Favourites Tab (3 Wide + Shuffle + Swipeable Pager)
struct FavouritesView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var favourites: [Deviation] = []
    @State private var favedIDs: Set<String> = []
    @State private var nextOffset: Int = 0
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var detailSelection: DetailSelection?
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
                    ForEach(Array(favourites.enumerated()), id: \.element.id) { index, item in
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
                        .onTapGesture {
                            detailSelection = DetailSelection(items: favourites, startIndex: index)
                        }
                        .onAppear {
                            if item == favourites.last && hasMore && !isLoading {
                                Task { await loadMore() }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Favourites")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: {
                        withAnimation(.spring()) {
                            favourites.shuffle()
                        }
                    }) {
                        Label("Shuffle", systemImage: "shuffle")
                    }
                }
            }
            .refreshable { await refresh() }
            .task {
                if favourites.isEmpty { await refresh() }
            }
            .sheet(item: $detailSelection) { sel in
                DeviationPagerView(
                    items: sel.items,
                    startIndex: sel.startIndex,
                    favedIDs: $favedIDs,
                    onToggleFavourite: nil
                )
            }
        }
    }

    private func refresh() async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do {
            let res = try await DeviantArtAPI.fetchFavourites(auth: auth, offset: 0)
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

    private func loadMore() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let res = try await DeviantArtAPI.fetchFavourites(auth: auth, offset: nextOffset)
            let existingIDs = Set(favourites.map { $0.deviationid })
            let newItems = res.safeResults.filter { !existingIDs.contains($0.deviationid) }
            favourites.append(contentsOf: newItems)
            nextOffset = res.next_offset ?? (nextOffset + 24)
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

struct UserGalleryView: View {
    let username: String
    @EnvironmentObject var auth: AuthManager
    @State private var deviations: [Deviation] = []
    @State private var favedIDs: Set<String> = []
    @State private var detailSelection: DetailSelection?

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2)
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(deviations.enumerated()), id: \.element.id) { index, item in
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
                    .onTapGesture {
                        detailSelection = DetailSelection(items: deviations, startIndex: index)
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
        .sheet(item: $detailSelection) { sel in
            DeviationPagerView(
                items: sel.items,
                startIndex: sel.startIndex,
                favedIDs: $favedIDs,
                onToggleFavourite: nil
            )
        }
    }
}

// MARK: - Swipeable Viewer (Scroll through Favourites / Feed without closing)
struct DeviationPagerView: View {
    let items: [Deviation]
    @State var currentIndex: Int
    @Binding var favedIDs: Set<String>
    let onToggleFavourite: ((Deviation) -> Void)?
    @Environment(\.dismiss) var dismiss

    init(items: [Deviation], startIndex: Int, favedIDs: Binding<Set<String>>, onToggleFavourite: ((Deviation) -> Void)?) {
        self.items = items
        self._currentIndex = State(initialValue: max(0, min(startIndex, max(0, items.count - 1))))
        self._favedIDs = favedIDs
        self.onToggleFavourite = onToggleFavourite
    }

    private var activeItem: Deviation? {
        guard items.indices.contains(currentIndex) else { return nil }
        return items[currentIndex]
    }

    var body: some View {
        NavigationStack {
            TabView(selection: $currentIndex) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, dev in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            RemoteArtworkView(
                                deviation: dev,
                                url: dev.fullImageURL ?? dev.bestThumbURL,
                                contentMode: .fit,
                                allowAnimation: true
                            )
                            .frame(maxWidth: .infinity)

                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(dev.title ?? "Deviation")
                                        .font(.title3.bold())
                                        .foregroundColor(.white)

                                    Spacer()

                                    if let creator = dev.author?.username {
                                        Text("by \(creator)")
                                            .font(.subheadline)
                                            .foregroundColor(.gray)
                                    }
                                }

                                if !dev.plainDescription.isEmpty {
                                    Text(dev.plainDescription)
                                        .font(.body)
                                        .foregroundColor(.white.opacity(0.9))
                                        .textSelection(.enabled)
                                } else {
                                    Text("No description provided.")
                                        .font(.caption)
                                        .foregroundColor(.gray)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 32)
                        }
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("\(currentIndex + 1) / \(items.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if let action = onToggleFavourite, let dev = activeItem {
                        let isFaved = favedIDs.contains(dev.deviationid) || (dev.is_favourited == true)
                        Button(action: { action(dev) }) {
                            Image(systemName: isFaved ? "star.fill" : "star")
                                .foregroundColor(isFaved ? .yellow : .white)
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
