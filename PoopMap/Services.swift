import Foundation
import Supabase
import WidgetKit

// MARK: - Poops

/// What we send when locking a poop. `id` and `created_at` come from the database.
struct NewPost: Encodable {
    let userId: UUID
    let imagePath: String?
    let caption: String?
    let latitude: Double?
    let longitude: Double?
    let placeName: String?
    let poopTypes: [PoopType]
    /// Also filled with the first type so older app versions still show something.
    let poopType: PoopType?

    enum CodingKeys: String, CodingKey {
        case caption, latitude, longitude
        case userId = "user_id"
        case imagePath = "image_path"
        case placeName = "place_name"
        case poopTypes = "poop_types"
        case poopType = "poop_type"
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

    /// Uploads the photo (if any), then saves the poop.
    static func lockPoop(
        userId: UUID,
        types: [PoopType],
        jpegData: Data?,
        caption: String?,
        latitude: Double?,
        longitude: Double?,
        placeName: String?
    ) async throws {
        var path: String?
        if let jpegData {
            // Storage policies check that the first folder matches auth.uid(), which is lowercase.
            let newPath = "\(userId.uuidString.lowercased())/\(UUID().uuidString.lowercased()).jpg"
            try await supabase.storage
                .from(photosBucket)
                .upload(newPath, data: jpegData, options: FileOptions(contentType: "image/jpeg"))
            path = newPath
        }

        try await supabase
            .from("posts")
            .insert(NewPost(
                userId: userId,
                imagePath: path,
                caption: caption,
                latitude: latitude,
                longitude: longitude,
                placeName: placeName,
                poopTypes: types,
                poopType: types.first
            ))
            .execute()

        WidgetCenter.shared.reloadAllTimelines()
    }

    static func delete(_ post: Post) async throws {
        try await supabase.from("posts").delete().eq("id", value: post.id).execute()
        if let path = post.imagePath {
            _ = try? await supabase.storage.from(photosBucket).remove(paths: [path])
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
