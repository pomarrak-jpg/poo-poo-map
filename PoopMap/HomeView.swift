import SwiftUI
import PhotosUI
import Supabase

/// Home feed: everyone's posts, newest first, with a button to post a photo.
struct HomeView: View {
    let userId: UUID

    @State private var posts: [Post] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    @State private var pickerItem: PhotosPickerItem?
    @State private var pickedImage: UIImage?

    var body: some View {
        NavigationStack {
            Group {
                if posts.isEmpty && !isLoading {
                    ContentUnavailableView(
                        "No poops yet",
                        systemImage: "photo.on.rectangle.angled",
                        description: Text("Tap + to post the first one.")
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 16) {
                            ForEach(posts) { post in
                                PostCard(post: post)
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("💩 Poop Map")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Log out") {
                        Task { try? await supabase.auth.signOut() }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                    }
                }
            }
            .refreshable { await loadPosts() }
            .overlay {
                if isLoading && posts.isEmpty { ProgressView() }
            }
            .alert("Something went wrong", isPresented: .constant(errorMessage != nil)) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .task { await loadPosts() }
            .onChange(of: pickerItem) { _, item in
                Task { await loadPickedImage(item) }
            }
            .sheet(item: $pickedImage) { image in
                NewPostView(userId: userId, image: image) {
                    pickedImage = nil
                    Task { await loadPosts() }
                }
            }
        }
    }

    private func loadPosts() async {
        isLoading = true
        defer { isLoading = false }
        do {
            posts = try await PostService.fetchPosts()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadPickedImage(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        defer { pickerItem = nil }
        if let data = try? await item.loadTransferable(type: Data.self),
           let image = UIImage(data: data) {
            pickedImage = image
        } else {
            errorMessage = "Couldn't load that photo."
        }
    }
}

/// Lets `.sheet(item:)` take a UIImage.
extension UIImage: @retroactive Identifiable {
    public var id: ObjectIdentifier { ObjectIdentifier(self) }
}

struct PostCard: View {
    let post: Post

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AsyncImage(url: post.imageURL) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                case .failure:
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                default:
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 280)
            .background(.quaternary)
            .clipShape(RoundedRectangle(cornerRadius: 16))

            if let caption = post.caption, !caption.isEmpty {
                Text(caption)
                    .font(.body)
            }
            Text("\(post.createdAt, style: .relative) ago")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Preview the picked photo, add a caption, and post it.
struct NewPostView: View {
    let userId: UUID
    let image: UIImage
    let onDone: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var caption = ""
    @State private var isPosting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 320)
                        .frame(maxWidth: .infinity)
                }
                Section {
                    TextField("Caption (optional)", text: $caption, axis: .vertical)
                        .lineLimit(1...4)
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("New post")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isPosting {
                        ProgressView()
                    } else {
                        Button("Post") { Task { await post() } }
                    }
                }
            }
            .interactiveDismissDisabled(isPosting)
        }
    }

    private func post() async {
        guard let data = image.resizedForUpload().jpegData(compressionQuality: 0.7) else {
            errorMessage = "Couldn't process the photo."
            return
        }
        isPosting = true
        defer { isPosting = false }
        do {
            let trimmed = caption.trimmingCharacters(in: .whitespacesAndNewlines)
            try await PostService.createPost(
                userId: userId,
                jpegData: data,
                caption: trimmed.isEmpty ? nil : trimmed
            )
            onDone()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension UIImage {
    /// Shrinks big camera photos so uploads stay small and fast.
    func resizedForUpload(maxDimension: CGFloat = 1600) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return self }
        let scale = maxDimension / longest
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
