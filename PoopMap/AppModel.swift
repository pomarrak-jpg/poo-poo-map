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
            PoopNotifier.scheduleNoPoopReminders(lastPoopAt: myPosts.first?.createdAt)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
