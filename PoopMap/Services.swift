import Foundation
import Supabase
import WidgetKit

// MARK: - Poops

/// What we send when locking a poop. `id` and `created_at` come from the database.
struct NewPost: Encodable {
    let userId: UUID
    let imagePath: String?
    let frontImagePath: String?
    let caption: String?
    let latitude: Double?
    let longitude: Double?
    let placeName: String?
    let poopTypes: [PoopType]
    /// Also filled with the first type so older app versions still show something.
    let poopType: PoopType?
    let rating: Rating?

    enum CodingKeys: String, CodingKey {
        case caption, latitude, longitude
        case userId = "user_id"
        case imagePath = "image_path"
        case frontImagePath = "front_image_path"
        case placeName = "place_name"
        case poopTypes = "poop_types"
        case poopType = "poop_type"
        case rating
    }
}

enum PostService {
    /// Your poops and your friends' poops, newest first (the database only returns those).
    static func fetchFeed(limit: Int = 200) async throws -> [Post] {
        try await supabase
            .from("posts")
            .select()
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    /// Only your own poops since a date, for stats.
    static func fetchMine(userId: UUID, since: Date) async throws -> [Post] {
        try await supabase
            .from("posts")
            .select()
            .eq("user_id", value: userId)
            .gte("created_at", value: since.ISO8601Format())
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    /// One person's poops (yours or a friend's), newest first.
    static func fetchUser(_ userId: UUID, limit: Int = 1000) async throws -> [Post] {
        try await supabase
            .from("posts")
            .select()
            .eq("user_id", value: userId)
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    /// Uploads the photo (if any), then saves the poop.
    static func lockPoop(
        userId: UUID,
        types: [PoopType],
        rating: Rating,
        backJPEG: Data,
        frontJPEG: Data,
        caption: String?,
        latitude: Double?,
        longitude: Double?,
        placeName: String?
    ) async throws {
        // Storage policies check that the first folder matches auth.uid(), which is lowercase.
        let folder = userId.uuidString.lowercased()
        let id = UUID().uuidString.lowercased()
        let backPath = "\(folder)/\(id).jpg"
        let frontPath = "\(folder)/\(id)-front.jpg"
        let bucket = supabase.storage.from(photosBucket)
        let options = FileOptions(contentType: "image/jpeg")

        try await bucket.upload(backPath, data: backJPEG, options: options)
        do {
            try await bucket.upload(frontPath, data: frontJPEG, options: options)
            try await supabase
                .from("posts")
                .insert(NewPost(
                    userId: userId,
                    imagePath: backPath,
                    frontImagePath: frontPath,
                    caption: caption,
                    latitude: latitude,
                    longitude: longitude,
                    placeName: placeName,
                    poopTypes: types,
                    poopType: types.first,
                    rating: rating
                ))
                .execute()
        } catch {
            // Don't leave photos behind if the poop itself didn't save.
            _ = try? await bucket.remove(paths: [backPath, frontPath])
            throw error
        }

        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Changes the caption, types, and rating of one of your poops.
    static func update(_ post: Post, caption: String?, types: [PoopType], rating: Rating?) async throws {
        struct Changes: Encodable {
            let caption: String?
            let poopTypes: [PoopType]
            let poopType: PoopType?
            let rating: Rating?
            enum CodingKeys: String, CodingKey {
                case caption, rating
                case poopTypes = "poop_types"
                case poopType = "poop_type"
            }
            // Send nulls too, so clearing a caption or rating actually clears it.
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(caption, forKey: .caption)
                try c.encode(poopTypes, forKey: .poopTypes)
                try c.encode(poopType, forKey: .poopType)
                try c.encode(rating, forKey: .rating)
            }
        }
        try await supabase
            .from("posts")
            .update(Changes(caption: caption, poopTypes: types, poopType: types.first, rating: rating))
            .eq("id", value: post.id)
            .execute()
    }

    static func delete(_ post: Post) async throws {
        try await supabase.from("posts").delete().eq("id", value: post.id).execute()
        let paths = [post.imagePath, post.frontImagePath].compactMap { $0 }
        if !paths.isEmpty {
            _ = try? await supabase.storage.from(photosBucket).remove(paths: paths)
        }
    }
}

// MARK: - Profiles

enum ProfileService {
    static func fetchProfile(id: UUID) async throws -> Profile? {
        let rows: [Profile] = try await supabase
            .from("profiles")
            .select()
            .eq("id", value: id)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    static func fetchProfiles(ids: [UUID]) async throws -> [UUID: Profile] {
        guard !ids.isEmpty else { return [:] }
        let rows: [Profile] = try await supabase
            .from("profiles")
            .select()
            .in("id", values: ids.map(\.uuidString))
            .execute()
            .value
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
    }

    static func findProfile(username: String) async throws -> Profile? {
        let rows: [Profile] = try await supabase
            .from("profiles")
            .select()
            .eq("username", value: username.lowercased())
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    static func friendCount(of userId: UUID) async throws -> Int {
        try await supabase.rpc("friend_count", params: ["user_id": userId]).execute().value
    }

    static func updateBio(_ bio: String?, for id: UUID) async throws {
        struct Update: Encodable { let bio: String? }
        try await supabase.from("profiles").update(Update(bio: bio)).eq("id", value: id).execute()
    }

    /// Uploads a new profile pic into your folder and points your profile at it.
    /// Goes back to the cartoon headshot: clears your photo and deletes the old file.
    static func clearAvatar(for id: UUID, oldPath: String?) async throws {
        struct Update: Encodable {
            enum CodingKeys: String, CodingKey { case avatarPath = "avatar_path" }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encodeNil(forKey: .avatarPath)   // send an explicit null
            }
        }
        try await supabase.from("profiles").update(Update()).eq("id", value: id).execute()
        if let oldPath {
            _ = try? await supabase.storage.from(photosBucket).remove(paths: [oldPath])
        }
    }

    static func uploadAvatar(_ jpeg: Data, for id: UUID) async throws -> String {
        let path = "\(id.uuidString.lowercased())/avatar-\(UUID().uuidString.lowercased()).jpg"
        try await supabase.storage
            .from(photosBucket)
            .upload(path, data: jpeg, options: FileOptions(contentType: "image/jpeg"))
        struct Update: Encodable {
            let avatarPath: String
            enum CodingKeys: String, CodingKey { case avatarPath = "avatar_path" }
        }
        try await supabase.from("profiles").update(Update(avatarPath: path)).eq("id", value: id).execute()
        return path
    }

    static func createProfile(id: UUID, username: String) async throws -> Profile {
        let profile = Profile(id: id, username: username.lowercased())
        try await supabase.from("profiles").insert(profile).execute()
        return profile
    }
}

// MARK: - Friends

struct Friendship: Codable, Identifiable, Hashable {
    let id: UUID
    let requesterId: UUID
    let addresseeId: UUID
    let status: String

    enum CodingKeys: String, CodingKey {
        case id, status
        case requesterId = "requester_id"
        case addresseeId = "addressee_id"
    }

    func otherUser(me: UUID) -> UUID { requesterId == me ? addresseeId : requesterId }
}

private struct NewFriendship: Encodable {
    let requesterId: UUID
    let addresseeId: UUID

    enum CodingKeys: String, CodingKey {
        case requesterId = "requester_id"
        case addresseeId = "addressee_id"
    }
}

enum FriendError: LocalizedError {
    case notFound, yourself, alreadyAdded

    var errorDescription: String? {
        switch self {
        case .notFound: "No one has that username."
        case .yourself: "You can't add yourself. 😅"
        case .alreadyAdded: "You already sent them a request, or you're already friends."
        }
    }
}

enum FriendService {
    /// Every friendship you're part of (pending and accepted).
    static func fetchFriendships() async throws -> [Friendship] {
        try await supabase
            .from("friendships")
            .select()
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    static func sendRequest(from me: UUID, toUsername username: String) async throws {
        guard let other = try await ProfileService.findProfile(username: username) else {
            throw FriendError.notFound
        }
        guard other.id != me else { throw FriendError.yourself }
        do {
            try await supabase
                .from("friendships")
                .insert(NewFriendship(requesterId: me, addresseeId: other.id))
                .execute()
        } catch let error as PostgrestError where error.code == "23505" {
            throw FriendError.alreadyAdded
        }
    }

    static func accept(_ friendship: Friendship) async throws {
        try await supabase
            .from("friendships")
            .update(["status": "accepted"])
            .eq("id", value: friendship.id)
            .execute()
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func remove(_ friendship: Friendship) async throws {
        try await supabase
            .from("friendships")
            .delete()
            .eq("id", value: friendship.id)
            .execute()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

// MARK: - Saved places

private struct NewSavedPlace: Encodable {
    let name: String
    let latitude: Double
    let longitude: Double
}

enum PlaceService {
    static func fetchMine() async throws -> [SavedPlace] {
        try await supabase
            .from("saved_places")
            .select()
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    static func save(name: String, latitude: Double, longitude: Double) async throws -> SavedPlace {
        try await supabase
            .from("saved_places")
            .insert(NewSavedPlace(name: name, latitude: latitude, longitude: longitude))
            .select()
            .single()
            .execute()
            .value
    }

    static func delete(_ place: SavedPlace) async throws {
        try await supabase.from("saved_places").delete().eq("id", value: place.id).execute()
    }
}

// MARK: - Comments & reactions

private struct NewComment: Encodable {
    let postId: UUID
    let body: String
    let replyToCommentId: UUID?
    enum CodingKeys: String, CodingKey {
        case body
        case postId = "post_id"
        case replyToCommentId = "reply_to_comment_id"
    }
}

private struct NewReaction: Encodable {
    let postId: UUID
    let emoji: String
    enum CodingKeys: String, CodingKey {
        case emoji
        case postId = "post_id"
    }
}

enum SocialService {
    static func fetchReactions(postIds: [UUID]) async throws -> [Reaction] {
        guard !postIds.isEmpty else { return [] }
        return try await supabase
            .from("reactions")
            .select("post_id, user_id, emoji")
            .in("post_id", values: postIds.map(\.uuidString))
            .execute()
            .value
    }

    /// Just the post ids, to count comments per post.
    static func fetchCommentCounts(postIds: [UUID]) async throws -> [UUID: Int] {
        guard !postIds.isEmpty else { return [:] }
        struct Row: Decodable {
            let postId: UUID
            enum CodingKeys: String, CodingKey { case postId = "post_id" }
        }
        let rows: [Row] = try await supabase
            .from("comments")
            .select("post_id")
            .in("post_id", values: postIds.map(\.uuidString))
            .execute()
            .value
        return rows.reduce(into: [:]) { $0[$1.postId, default: 0] += 1 }
    }

    static func fetchComments(postId: UUID) async throws -> [Comment] {
        try await supabase
            .from("comments")
            .select()
            .eq("post_id", value: postId)
            .order("created_at", ascending: true)
            .execute()
            .value
    }

    /// Adds a comment, or a reply when `replyTo` is set.
    static func addComment(_ body: String, to postId: UUID, replyTo: Comment? = nil) async throws {
        try await supabase
            .from("comments")
            .insert(NewComment(postId: postId, body: body, replyToCommentId: replyTo?.id))
            .execute()
    }

    static func deleteComment(_ comment: Comment) async throws {
        try await supabase.from("comments").delete().eq("id", value: comment.id).execute()
    }

    /// Adds the reaction, or removes it if you already reacted with that emoji.
    static func toggleReaction(_ emoji: String, on postId: UUID, by userId: UUID, isOn: Bool) async throws {
        if isOn {
            try await supabase
                .from("reactions")
                .delete()
                .eq("post_id", value: postId)
                .eq("user_id", value: userId)
                .eq("emoji", value: emoji)
                .execute()
        } else {
            try await supabase.from("reactions").insert(NewReaction(postId: postId, emoji: emoji)).execute()
        }
    }
}
