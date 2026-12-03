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
                                PoopCard(post: post)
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

/// Round profile pic, or the first letter of their username.
struct Avatar: View {
    let profile: Profile?
    var size: CGFloat = 36

    var body: some View {
        Group {
            if let url = profile?.avatarURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    placeholder
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .contentShape(Circle())
    }

    /// Pixel-art headshot from the logo until someone picks their own photo.
    private var placeholder: some View {
        Group {
            if let id = profile?.id {
                Image(Self.defaultAvatar(for: id))
                    .resizable()
                    .interpolation(.none)   // keep the pixels crisp
                    .scaledToFill()
            } else {
                Circle().fill(Color.brown.opacity(0.3))
            }
        }
    }

    // Malcolm is the guy from the logo, Perri is the girl.
    private static let malcolmID = UUID(uuidString: "65224709-6266-44f3-9f54-9dd861d8b8ab")!
    private static let perriID = UUID(uuidString: "11728bbe-25eb-4037-bcec-337c2d7ccd9a")!

    /// Anyone else gets one of the two, picked from their user ID so it never changes.
    static func defaultAvatar(for id: UUID) -> String {
        switch id {
        case malcolmID: return "AvatarGuy"
        case perriID: return "AvatarGirl"
        default: return id.uuid.15 % 2 == 0 ? "AvatarGuy" : "AvatarGirl"
        }
    }
}

/// One poop: who, photo, types, rating, place, reactions, and comments.
struct PoopCard: View {
    let post: Post
    /// Comments open from the card unless we're already on the comments screen.
    var showsCommentsButton = true

    @EnvironmentObject private var model: AppModel
    @State private var confirmDelete = false
    @State private var showEdit = false
    @State private var showComments = false

    private var isMine: Bool { post.userId == model.userId }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if post.imageURL != nil {
                DualPhotoView(backURL: post.imageURL, frontURL: post.frontImageURL)
            }

            if let caption = post.caption, !caption.isEmpty {
                Text(caption)
            }

            if let place = post.placeName {
                Label(place, systemImage: "mappin.and.ellipse")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ReactionBar(post: post)

            if showsCommentsButton {
                Button {
                    showComments = true
                } label: {
                    let count = model.commentCounts[post.id, default: 0]
                    Label(count == 0 ? "Comment" : "\(count) comment\(count == 1 ? "" : "s")",
                          systemImage: "bubble.left")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
        .sheet(isPresented: $showEdit) {
            EditPostView(post: post)
        }
        .sheet(isPresented: $showComments) {
            CommentsView(post: post)
                .presentationDetents([.medium, .large])
        }
        .confirmationDialog("Delete this poop?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task { await model.delete(post) }
            }
        } message: {
            Text("It'll be gone for you and your friends.")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            NavigationLink {
                ProfileView(userId: post.userId)
            } label: {
                HStack(spacing: 10) {
                    Avatar(profile: model.profile(for: post.userId))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.username(for: post.userId)).font(.headline)
                        Text("\(post.emoji) \(post.typesLabel) · \(post.createdAt.formatted(.relative(presentation: .named)))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer()

            if let rating = post.rating {
                RatingBadge(rating: rating)
            }

            if isMine {
                Menu {
                    Button("Edit", systemImage: "pencil") { showEdit = true }
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        confirmDelete = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
            }
        }
    }
}

/// Tap an emoji to react; your reactions are highlighted.
struct ReactionBar: View {
    let post: Post
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let all = model.reactions[post.id, default: []]
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Reaction.choices, id: \.self) { emoji in
                    let count = all.filter { $0.emoji == emoji }.count
                    let isOn = model.hasReacted(emoji, on: post)
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        Task { await model.toggleReaction(emoji, on: post) }
                    } label: {
                        HStack(spacing: 3) {
                            Text(emoji)
                            if count > 0 {
                                Text("\(count)").font(.caption.monospacedDigit())
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(isOn ? Color.brown.opacity(0.3) : Color.secondary.opacity(0.12), in: Capsule())
                        .overlay(Capsule().stroke(isOn ? Color.brown : .clear, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Comments on one poop, with a box to add yours.
struct CommentsView: View {
    let post: Post
    @EnvironmentObject private var model: AppModel
    @State private var comments: [Comment] = []
    @State private var draft = ""
    /// The comment you're replying to, if any.
    @State private var replyingTo: Comment?
    @FocusState private var inputFocused: Bool
    @State private var isSending = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PoopCard(post: post, showsCommentsButton: false)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section("💬 Comments") {
                    if comments.isEmpty {
                        Text("No comments yet. Say something nice (or gross).")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(threads, id: \.root.id) { thread in
                        commentRow(thread.root, isReply: false)
                        ForEach(thread.replies) { reply in
                            commentRow(reply, isReply: true)
                        }
                    }
                }

                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red).font(.footnote)
                }
            }
            .navigationTitle("Comments")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                if let replyingTo {
                    HStack {
                        Text("Replying to ") + Text("@\(model.handle(for: replyingTo.userId))").bold().foregroundColor(.brown)
                        Spacer()
                        Button {
                            self.replyingTo = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                    }
                    .font(.subheadline)
                }
                HStack {
                    TextField(replyingTo == nil ? "Add a comment…" : "Write a reply…", text: $draft, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($inputFocused)
                        .padding(10)
                        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 18))
                    Button {
                        Task { await send() }
                    } label: {
                        if isSending {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.up.circle.fill").font(.title)
                        }
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
                }
                }
                .padding()
                .background(.bar)
            }
            .task { await load() }
        }
    }

    /// Top-level comments, each with its replies underneath (replies to replies stay in the same thread).
    private var threads: [(root: Comment, replies: [Comment])] {
        let byId = Dictionary(uniqueKeysWithValues: comments.map { ($0.id, $0) })
        func root(of c: Comment) -> Comment {
            var current = c
            var hops = 0
            while let parentId = current.replyToCommentId, let parent = byId[parentId], hops < 20 {
                current = parent
                hops += 1
            }
            return current
        }
        var replies: [UUID: [Comment]] = [:]
        var roots: [Comment] = []
        for c in comments {
            let r = root(of: c)
            if r.id == c.id { roots.append(c) } else { replies[r.id, default: []].append(c) }
        }
        return roots.map { ($0, replies[$0.id, default: []]) }
    }

    private func commentRow(_ comment: Comment, isReply: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Avatar(profile: model.profile(for: comment.userId), size: isReply ? 24 : 28)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(model.username(for: comment.userId)).font(.subheadline.bold())
                    Text(comment.createdAt.formatted(.relative(presentation: .named)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                // Replies start with the @tag of who they're answering, e.g. "@malcolmpoos: good poo"
                if let to = comment.replyToUserId {
                    (Text("@\(model.handle(for: to)): ").bold().foregroundColor(.brown) + Text(comment.body))
                } else {
                    Text(comment.body)
                }
                Button("Reply") {
                    replyingTo = comment
                    inputFocused = true
                }
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, isReply ? 34 : 0)
        .swipeActions {
            if comment.userId == model.userId || post.userId == model.userId {
                Button("Delete", role: .destructive) {
                    Task { await delete(comment) }
                }
            }
        }
    }

    private func load() async {
        do {
            comments = try await SocialService.fetchComments(postId: post.id)
            model.commentCounts[post.id] = comments.count
            // Make sure we know the usernames of everyone who commented.
            let missing = Set(comments.map(\.userId) + comments.compactMap(\.replyToUserId))
                .filter { model.profile(for: $0) == nil }
            if !missing.isEmpty,
               let found = try? await ProfileService.fetchProfiles(ids: Array(missing)) {
                model.profiles.merge(found) { $1 }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func send() async {
        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        isSending = true
        defer { isSending = false }
        do {
            try await SocialService.addComment(String(body.prefix(500)), to: post.id, replyTo: replyingTo)
            draft = ""
            replyingTo = nil
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ comment: Comment) async {
        do {
            try await SocialService.deleteComment(comment)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Change the caption, types, or rating of one of your poops.
struct EditPostView: View {
    let post: Post
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var caption = ""
    @State private var types: Set<PoopType> = []
    @State private var rating: Rating?
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("💩 What kind") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(PoopType.allCases) { type in
                            let isOn = types.contains(type)
                            Button {
                                if isOn { types.remove(type) } else { types.insert(type) }
                            } label: {
                                VStack(spacing: 4) {
                                    Text(type.emoji).font(.title2)
                                    Text(type.label).font(.caption2)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(isOn ? Color.brown.opacity(0.25) : .clear,
                                            in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10)
                                    .stroke(isOn ? Color.brown : Color.secondary.opacity(0.3), lineWidth: isOn ? 2 : 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section("🏆 Rating") {
                    RatingSlider(rating: $rating).padding(.vertical, 6)
                }
                Section("Caption") {
                    TextField("Caption (optional)", text: $caption, axis: .vertical).lineLimit(1...3)
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Edit poop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }.disabled(types.isEmpty || rating == nil)
                    }
                }
            }
            .onAppear {
                caption = post.caption ?? ""
                types = Set(post.types)
                rating = post.rating
            }
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let trimmed = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await PostService.update(
                post,
                caption: trimmed.isEmpty ? nil : trimmed,
                types: PoopType.allCases.filter(types.contains),
                rating: rating
            )
            await model.refresh()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
