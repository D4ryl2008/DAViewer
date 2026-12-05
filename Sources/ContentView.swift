struct DeviationDetailView: View {
    let deviation: Deviation
    @ObservedObject var api: DeviantArtAPI
    
    @State private var descriptionText: String = ""
    @State private var isLoadingDescription = true
    
    @State private var similarDeviations: [Deviation] = []
    @State private var nextOffset: Int? = 0
    @State private var isLoadingMore = false
    @State private var isFavourited: Bool
    
    init(deviation: Deviation, api: DeviantArtAPI) {
        self.deviation = deviation
        self.api = api
        _isFavourited = State(initialValue: deviation.isFavourited ?? false)
    }
    
    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 1. Full Artwork
                RemoteArtworkView(urlString: deviation.content?.src ?? deviation.thumbs?.last?.src)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                
                // 2. Title, Tappable Creator Name & Favourite Button
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(deviation.title ?? "Untitled")
                            .font(.title2.bold())
                        
                        if let username = deviation.author?.username {
                            NavigationLink(destination: CreatorProfileView(username: username, api: api)) {
                                HStack(spacing: 4) {
                                    Text("by \(username)")
                                        .font(.subheadline.weight(.semibold))
                                    Image(systemName: "chevron.right")
                                        .font(.caption.bold())
                                }
                                .foregroundColor(.accentColor)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    
                    Spacer()
                    
                    Button {
                        toggleFavourite()
                    } label: {
                        Image(systemName: isFavourited ? "star.fill" : "star")
                            .font(.title2)
                            .foregroundColor(isFavourited ? .yellow : .primary)
                            .padding(8)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(Circle())
                    }
                }
                .padding(.horizontal)
                
                // 3. Full Description / Story Section
                VStack(alignment: .leading, spacing: 8) {
                    if isLoadingDescription {
                        ProgressView("Loading description...")
                            .font(.caption)
                    } else if !descriptionText.isEmpty {
                        Text(descriptionText)
                            .font(.body)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                    }
                }
                .padding(.horizontal)
                
                Divider()
                    .padding(.vertical, 8)
                
                // 4. Similar Results Feed (Scroll thumb up to browse)
                VStack(alignment: .leading, spacing: 12) {
                    Text("More Like This")
                        .font(.headline)
                        .padding(.horizontal)
                    
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(similarDeviations) { item in
                            NavigationLink(destination: DeviationDetailView(deviation: item, api: api)) {
                                VStack(alignment: .leading, spacing: 4) {
                                    RemoteArtworkView(urlString: item.thumbs?.last?.src ?? item.content?.src)
                                        .frame(height: 170)
                                        .frame(maxWidth: .infinity)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                    
                                    Text(item.title ?? "Untitled")
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                        .foregroundColor(.primary)
                                }
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                if item.id == similarDeviations.last?.id {
                                    Task { await loadMoreSimilar() }
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                    
                    if isLoadingMore {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .padding()
                    }
                }
            }
            .padding(.vertical)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loadDescription()
            if similarDeviations.isEmpty {
                await loadMoreSimilar()
            }
        }
    }
    
    private func loadDescription() async {
        do {
            let desc = try await api.fetchDeviationDescription(deviationId: deviation.deviationid)
            await MainActor.run {
                self.descriptionText = desc
                self.isLoadingDescription = false
            }
        } catch {
            await MainActor.run {
                self.isLoadingDescription = false
            }
        }
    }
    
    private func loadMoreSimilar() async {
        guard !isLoadingMore, let offset = nextOffset else { return }
        isLoadingMore = true
        
        do {
            let response = try await api.fetchMoreLikeThis(seedDeviationId: deviation.deviationid, offset: offset)
            await MainActor.run {
                self.similarDeviations.append(contentsOf: response.results)
                self.nextOffset = response.hasMore ? response.nextOffset : nil
                self.isLoadingMore = false
            }
        } catch {
            await MainActor.run {
                self.isLoadingMore = false
            }
        }
    }
    
    private func toggleFavourite() {
        isFavourited.toggle()
        Task {
            try? await api.favouriteDeviation(deviationId: deviation.deviationid, favourite: isFavourited)
        }
    }
}

// MARK: - Creator Account Gallery View
struct CreatorProfileView: View {
    let username: String
    @ObservedObject var api: DeviantArtAPI
    
    @State private var posts: [Deviation] = []
    @State private var nextOffset: Int? = 0
    @State private var isLoading = false
    
    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]
    
    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(posts) { post in
                    NavigationLink(destination: DeviationDetailView(deviation: post, api: api)) {
                        VStack(alignment: .leading, spacing: 4) {
                            RemoteArtworkView(urlString: post.thumbs?.last?.src ?? post.content?.src)
                                .frame(height: 170)
                                .frame(maxWidth: .infinity)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            
                            Text(post.title ?? "Untitled")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .foregroundColor(.primary)
                        }
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if post.id == posts.last?.id {
                            Task { await loadGallery() }
                        }
                    }
                }
            }
            .padding()
            
            if isLoading {
                ProgressView()
                    .padding()
            }
        }
        .navigationTitle(username)
        .navigationBarTitleDisplayMode(.large)
        .task {
            if posts.isEmpty {
                await loadGallery()
            }
        }
    }
    
    private func loadGallery() async {
        guard !isLoading, let offset = nextOffset else { return }
        isLoading = true
        
        do {
            let response = try await api.fetchUserGallery(username: username, offset: offset)
            await MainActor.run {
                self.posts.append(contentsOf: response.results)
                self.nextOffset = response.hasMore ? response.nextOffset : nil
                self.isLoading = false
            }
        } catch {
            await MainActor.run {
                self.isLoading = false
            }
        }
    }
}
