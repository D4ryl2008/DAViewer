import SwiftUI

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

// Reliable image view that avoids stuck low-res AsyncImage states
struct RemoteArtworkView: View {
    let url: URL?
    var contentMode: ContentMode = .fit
    @State private var uiImage: UIImage?
    @State private var isLoading = true
    @State private var retryCount = 0

    var body: some View {
        Group {
            if let img = uiImage {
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
                            retryCount += 1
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
            self.uiImage = cached
            self.isLoading = false
            return
        }

        do {
            var req = URLRequest(url: targetURL)
            req.cachePolicy = .returnCacheDataElseLoad
            let (data, _) = try await URLSession.shared.data(for: req)
            if let decoded = UIImage(data: data) {
                ImageCache.shared.setObject(decoded, forKey: cacheKey)
                self.uiImage = decoded
            }
        } catch {}
        self.isLoading = false
    }
}

final class ImageCache {
    static let shared = NSCache<NSString, UIImage>()
}

// MARK: - Home Tab (Recommended + Watched Feed + Favourite Button)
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

                            RemoteArtworkView(url: item.fullImageURL ?? item.bestThumbURL, contentMode: .fit)
                                .frame(maxWidth: .infinity)
                                .onTapGesture { selectedDeviation = item }

                            Text(item.title ?? "Untitled")
                                .font(.headline)
                                .padding(.horizontal, 12)
                                .padding(.bottom, 8)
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
                DeviationDetailView(deviation: dev, isFaved: favedIDs.contains(dev.deviationid) || (dev.is_favourited == true)) {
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

// MARK: - Favourites Tab (3 Deviations Wide + Shuffle Button)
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
                            RemoteArtworkView(url: item.bestThumbURL ?? item.fullImageURL, contentMode: .fill)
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
                        RemoteArtworkView(url: item.bestThumbURL ?? item.fullImageURL, contentMode: .fill)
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

// MARK: - Fullscreen Image Viewer
struct DeviationDetailView: View {
    let deviation: Deviation
    let isFaved: Bool
    let onFavourite: (() -> Void)?
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                RemoteArtworkView(url: deviation.fullImageURL ?? deviation.bestThumbURL, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationTitle(deviation.title ?? "Deviation")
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
