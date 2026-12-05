import SwiftUI
import ImageIO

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

// Plays animated GIFs frame-by-frame or renders static images cleanly
struct RemoteArtworkView: View {
    let url: URL?
    var contentMode: ContentMode = .fit
    var animateGIF: Bool = true

    @State private var animatedImage: UIImage?
    @State private var staticImage: UIImage?
    @State private var isLoading = true

    var body: some View {
        Group {
            if let gif = animatedImage, animateGIF {
                Image(uiImage: gif)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if let img = staticImage {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if isLoading {
                Rectangle()
                    .fill(Color(.systemGray5))
                    .overlay(ProgressView())
            } else {
                Rectangle()
                    .fill(Color(.systemGray5))
                    .overlay(
                        Button(action: {
                            Task { await loadMedia() }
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
            await loadMedia()
        }
    }

    private func loadMedia() async {
        guard let targetURL = url else {
            isLoading = false
            return
        }
        isLoading = true

        let cacheKey = (targetURL.absoluteString + (animateGIF ? "_anim" : "_static")) as NSString
        if let cached = ImageCache.shared.object(forKey: cacheKey) {
            if cached.images != nil {
                self.animatedImage = cached
            } else {
                self.staticImage = cached
            }
            self.isLoading = false
            return
        }

        do {
            var req = URLRequest(url: targetURL)
            req.cachePolicy = .returnCacheDataElseLoad
            let (data, _) = try await URLSession.shared.data(for: req)

            if animateGIF, let gif = Self.makeAnimatedGIF(from: data) {
                ImageCache.shared.setObject(gif, forKey: cacheKey)
                self.animatedImage = gif
            } else if let decoded = UIImage(data: data) {
                ImageCache.shared.setObject(decoded, forKey: cacheKey)
                self.staticImage = decoded
            }
        } catch {}
        self.isLoading = false
    }

    private static func makeAnimatedGIF(from data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else {
            return UIImage(data: data)
        }

        var images: [UIImage] = []
        var totalDuration: Double = 0

        for i in 0..<count {
            guard let cgImage = CGImageSourceCreateImageAtIndex(source, i, nil) else { continue }
            let frameDuration = Self.frameDelay(at: i, source: source)
            totalDuration += frameDuration
            images.append(UIImage(cgImage: cgImage))
        }

        guard !images.isEmpty else { return nil }
        let duration = totalDuration > 0 ? totalDuration : Double(count) * 0.08
        return UIImage.animatedImage(with: images, duration: duration)
    }

    private static func frameDelay(at index: Int, source: CGImageSource) -> Double {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let gifDict = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] else {
            return 0.08
        }
        if let unclamped = gifDict[kCGImagePropertyGIFUnclampedDelayTime] as? Double, unclamped > 0.01 {
            return unclamped
        }
        if let delay = gifDict[kCGImagePropertyGIFDelayTime] as? Double, delay > 0.01 {
            return delay
        }
        return 0.08
    }
}

final class ImageCache {
    static let shared = NSCache<NSString, UIImage>()
}

// MARK: - Home Tab
struct HomeView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var deviations: [Deviation] = []
    @State private var favedIDs: Set<String> = []
    @State private var nextOffset: Int = 0
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var selectedDeviation: Deviation?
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

                                if item.isGIF {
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
                                url: item.fullImageURL ?? item.bestThumbURL,
                                contentMode: .fit,
                                animateGIF: true
                            )
                            .frame(maxWidth: .infinity)
                            .onTapGesture { selectedDeviation = item }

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
            .sheet(item: $selectedDeviation) { dev in
                DeviationDetailView(
                    deviation: dev,
                    isFaved: favedIDs.contains(dev.deviationid) || (dev.is_favourited == true)
                ) {
                    Task { await toggleFavourite(dev) }
                }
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

// MARK: - Favourites Tab
struct FavouritesView: View {
    @EnvironmentObject var auth: AuthManager
    @State private var favourites: [Deviation] = []
    @State private var nextOffset: Int = 0
    @State private var hasMore = true
    @State private var isLoading = false
    @State private var selectedDeviation: Deviation?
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
                        GeometryReader { geo in
                            RemoteArtworkView(
                                url: item.bestThumbURL ?? item.fullImageURL,
                                contentMode: .fill,
                                animateGIF: item.isGIF
                            )
                            .frame(width: geo.size.width, height: geo.size.width)
                            .clipped()
                        }
                        .aspectRatio(1, contentMode: .fit)
                        .onTapGesture { selectedDeviation = item }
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
            .sheet(item: $selectedDeviation) { dev in
                DeviationDetailView(deviation: dev, isFaved: true, onFavourite: nil)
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
    @State private var selectedDeviation: Deviation?

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2)
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(deviations) { item in
                    GeometryReader { geo in
                        RemoteArtworkView(
                            url: item.bestThumbURL ?? item.fullImageURL,
                            contentMode: .fill,
                            animateGIF: item.isGIF
                        )
                        .frame(width: geo.size.width, height: geo.size.width)
                        .clipped()
                    }
                    .aspectRatio(1, contentMode: .fit)
                    .onTapGesture { selectedDeviation = item }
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
        .sheet(item: $selectedDeviation) { dev in
            DeviationDetailView(deviation: dev, isFaved: dev.is_favourited == true, onFavourite: nil)
        }
    }
}

// MARK: - Fullscreen Viewer + Description
struct DeviationDetailView: View {
    let deviation: Deviation
    let isFaved: Bool
    let onFavourite: (() -> Void)?
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    RemoteArtworkView(
                        url: deviation.fullImageURL ?? deviation.bestThumbURL,
                        contentMode: .fit,
                        animateGIF: true
                    )
                    .frame(maxWidth: .infinity)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(deviation.title ?? "Deviation")
                                .font(.title3.bold())
                                .foregroundColor(.white)

                            Spacer()

                            if let creator = deviation.author?.username {
                                Text("by \(creator)")
                                    .font(.subheadline)
                                    .foregroundColor(.gray)
                            }
                        }

                        if !deviation.plainDescription.isEmpty {
                            Text(deviation.plainDescription)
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
                    .padding(.bottom, 24)
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle(deviation.author?.username ?? "Deviation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if let action = onFavourite {
                        Button(action: action) {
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
