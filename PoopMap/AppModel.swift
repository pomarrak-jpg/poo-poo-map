import Foundation
import SwiftUI
import WidgetKit

/// Everything the signed-in screens share: your profile, poops, and friends.
@MainActor
final class AppModel: ObservableObject {
    let userId: UUID

    @Published var myProfile: Profile?
    @Published var didLoadProfile = false

    @Published var posts: [Post] = []
    @Published var profiles: [UUID: Profile] = [:]
    @Published var friendships: [Friendship] = []
    @Published var reactions: [UUID: [Reaction]] = [:]
    @Published var commentCounts: [UUID: Int] = [:]
    @Published var savedPlaces: [SavedPlace] = []

    @Published var isLoading = false
    @Published var errorMessage: String?

    init(userId: UUID) {
        self.userId = userId
    }

    var myPosts: [Post] { posts.filter { $0.userId == userId } }
    var friendPosts: [Post] { posts.filter { $0.userId != userId } }

    var friends: [Friendship] { friendships.filter { $0.status == "accepted" } }
    var incomingRequests: [Friendship] {
        friendships.filter { $0.status == "pending" && $0.addresseeId == userId }
    }
    var outgoingRequests: [Friendship] {
        friendships.filter { $0.status == "pending" && $0.requesterId == userId }
    }

    func profile(for id: UUID) -> Profile? {
        id == userId ? myProfile : profiles[id]
    }

    /// The real @username, even for yourself (username(for:) says "You").
    func handle(for id: UUID) -> String {
        profile(for: id)?.username ?? "someone"
    }

    func username(for id: UUID) -> String {
        if id == userId { return "You" }
        return profiles[id]?.username ?? "someone"
    }

    // MARK: Loading

    func loadProfile() async {
        do {
            myProfile = try await ProfileService.fetchProfile(id: userId)
        } catch {
            errorMessage = error.localizedDescription
        }
        didLoadProfile = true
    }

    func createProfile(username: String) async throws {
        myProfile = try await ProfileService.createProfile(id: userId, username: username)
    }

    /// Reloads poops, friendships, and the usernames that go with them.
    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let postsTask = PostService.fetchFeed()
            async let friendsTask = FriendService.fetchFriendships()
            let (newPosts, newFriendships) = try await (postsTask, friendsTask)

            var ids = Set(newPosts.map(\.userId))
            for f in newFriendships {
                ids.insert(f.requesterId)
                ids.insert(f.addresseeId)
            }
            profiles = try await ProfileService.fetchProfiles(ids: Array(ids))
            posts = newPosts
            friendships = newFriendships
            WidgetCenter.shared.reloadAllTimelines()

            // You can see these now, so no alerts for them later.
            PoopNotifier.markSeen(newPosts, myId: userId)
            PoopNotifier.markActivitySeen()
            Task { await PushRegistration.markAllSeen(userId: userId) }
            PoopNotifier.scheduleNoPoopReminders(
                lastPoopAt: myPosts.first?.createdAt,
                friendNames: friends.map { handle(for: $0.otherUser(me: userId)) }
            )
        } catch {
            errorMessage = error.localizedDescription
        }
        await loadSocial()
    }

    /// Reactions, comment counts, and saved places. Kept separate so the feed still
    /// loads if these tables aren't set up yet.
    func loadSocial() async {
        let ids = posts.map(\.id)
        if let list = try? await SocialService.fetchReactions(postIds: ids) {
            reactions = Dictionary(grouping: list, by: \.postId)
        }
        if let counts = try? await SocialService.fetchCommentCounts(postIds: ids) {
            commentCounts = counts
        }
        if let places = try? await PlaceService.fetchMine() {
            savedPlaces = places
        }
    }

    // MARK: Actions

    func delete(_ post: Post) async {
        do {
            try await PostService.delete(post)
            posts.removeAll { $0.id == post.id }
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func hasReacted(_ emoji: String, on post: Post) -> Bool {
        reactions[post.id, default: []].contains { $0.userId == userId && $0.emoji == emoji }
    }

    /// Flips your reaction right away, then saves it (and undoes it if saving fails).
    func toggleReaction(_ emoji: String, on post: Post) async {
        let isOn = hasReacted(emoji, on: post)
        let mine = Reaction(postId: post.id, userId: userId, emoji: emoji)
        if isOn {
            reactions[post.id]?.removeAll { $0 == mine }
        } else {
            reactions[post.id, default: []].append(mine)
        }
        do {
            try await SocialService.toggleReaction(emoji, on: post.id, by: userId, isOn: isOn)
        } catch {
            if isOn {
                reactions[post.id, default: []].append(mine)
            } else {
                reactions[post.id]?.removeAll { $0 == mine }
            }
            errorMessage = error.localizedDescription
        }
    }

    func updateMyProfile(_ profile: Profile) {
        myProfile = profile
        profiles[profile.id] = profile
    }
}
