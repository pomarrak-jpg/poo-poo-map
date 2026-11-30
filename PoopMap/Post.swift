import Foundation
import Supabase

/// A row in the `posts` table.
struct Post: Codable, Identifiable, Hashable {
    let id: UUID
    let userId: UUID
    let imagePath: String
    let caption: String?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case imagePath = "image_path"
        case caption
        case createdAt = "created_at"
    }

    var imageURL: URL? {
        try? supabase.storage.from(photosBucket).getPublicURL(path: imagePath)
    }
}

/// What we send when creating a post. `id` and `created_at` are filled in by the database.
struct NewPost: Encodable {
    let userId: UUID
    let imagePath: String
    let caption: String?

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case imagePath = "image_path"
        case caption
    }
}

enum PostService {
    static func fetchPosts() async throws -> [Post] {
        try await supabase
            .from("posts")
            .select()
            .order("created_at", ascending: false)
            .limit(100)
            .execute()
            .value
    }

    /// Uploads the JPEG to storage, then inserts the post row.
    static func createPost(userId: UUID, jpegData: Data, caption: String?) async throws {
        // Storage policies check that the first folder matches auth.uid(), which is lowercase.
        let path = "\(userId.uuidString.lowercased())/\(UUID().uuidString.lowercased()).jpg"

        try await supabase.storage
            .from(photosBucket)
            .upload(path, data: jpegData, options: FileOptions(contentType: "image/jpeg"))

        try await supabase
            .from("posts")
            .insert(NewPost(userId: userId, imagePath: path, caption: caption))
            .execute()
    }
}
