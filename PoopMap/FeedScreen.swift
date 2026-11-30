import SwiftUI

/// Locket-style feed: you and your friends' poops, newest first.
struct FeedScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var showLog = false

    var body: some View {
        NavigationStack {
            Group {
                if model.posts.isEmpty && !model.isLoading {
                    ContentUnavailableView(
                        "No poops yet",
                        systemImage: "photo.on.rectangle.angled",
                        description: Text("Log one, or add friends to see theirs.")
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 20) {
                            ForEach(model.posts) { post in
                                PoopCard(post: post, username: model.username(for: post.userId))
                                    .contextMenu {
                                        if post.userId == model.userId {
                                            Button("Delete", systemImage: "trash", role: .destructive) {
                                                Task {
                                                    try? await PostService.delete(post)
                                                    await model.refresh()
                                                }
                                            }
                                        }
                                    }
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Feed")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showLog = true
                    } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                }
            }
            .refreshable { await model.refresh() }
            .sheet(isPresented: $showLog) {
                LogPoopView(userId: model.userId) {
                    Task { await model.refresh() }
                }
            }
        }
    }
}

/// One poop: photo (or a big emoji), who, what kind, where, when.
struct PoopCard: View {
    let post: Post
    let username: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(post.emoji).font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(username).font(.headline)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if let url = post.imageURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary)
                    default:
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 320)
                .background(.quaternary)
                .clipShape(RoundedRectangle(cornerRadius: 24))
            }

            if let caption = post.caption, !caption.isEmpty {
                Text(caption)
            }

            if let place = post.placeName {
                Label(place, systemImage: "mappin.and.ellipse")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
    }

    private var subtitle: String {
        let kind = post.typesLabel
        let when = post.createdAt.formatted(.relative(presentation: .named))
        return "\(kind) · \(when)"
    }
}
