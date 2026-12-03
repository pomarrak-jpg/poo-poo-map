import Foundation
import CoreLocation
import Supabase

/// The kinds of poop you can log.
enum PoopType: String, Codable, CaseIterable, Identifiable {
    case long, short, pebbles, solid, soft, mushy, liquid

    var id: String { rawValue }

    var emoji: String {
        switch self {
        case .long: "🐍"
        case .short: "🤏"
        case .pebbles: "🪨"
        case .solid: "💩"
        case .soft: "🍦"
        case .mushy: "🥣"
        case .liquid: "💦"
        }
    }

    var label: String {
        switch self {
        case .mushy: "Mushy"
        default: rawValue.capitalized
        }
    }

    /// Reads old "hard" poops as pebbles, and skips anything unknown instead of failing.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = raw == "hard" ? .pebbles : (PoopType(rawValue: raw) ?? .solid)
    }
}

/// A logged poop (row in the `posts` table).
struct Post: Codable, Identifiable, Hashable {
    let id: UUID
    let userId: UUID
    /// Back-camera photo (the poop). Shown big by default.
    let imagePath: String?
    /// Front-camera selfie from the BeReal-style capture. Older poops don't have one.
    let frontImagePath: String?
    let caption: String?
    let createdAt: Date
    let latitude: Double?
    let longitude: Double?
    let placeName: String?
    /// Old single-type column, still read for poops logged before multi-type.
    let poopType: PoopType?
    /// Every type this poop was (e.g. hard + long).
    let poopTypes: [PoopType]?
    /// Tier rating, F (worst) to S+ (legendary).
    let rating: Rating?

    enum CodingKeys: String, CodingKey {
        case id, caption, latitude, longitude
        case userId = "user_id"
        case imagePath = "image_path"
        case frontImagePath = "front_image_path"
        case createdAt = "created_at"
        case placeName = "place_name"
        case poopType = "poop_type"
        case poopTypes = "poop_types"
        case rating
    }

    /// The types to show, newest format first, falling back to the old single type.
    var types: [PoopType] {
        if let poopTypes, !poopTypes.isEmpty {
            return PoopType.allCases.filter(poopTypes.contains)
        }
        return poopType.map { [$0] } ?? []
    }

    /// e.g. "Hard + Long", or "Poop" when no type was picked.
    var typesLabel: String {
        types.isEmpty ? "Poop" : types.map(\.label).joined(separator: " + ")
    }

    /// True for 24 hours after it was logged. Fresh photos show as bubbles on the map.
    var isFresh: Bool { createdAt > Date.now.addingTimeInterval(-24 * 60 * 60) }

    var imageURL: URL? {
        guard let imagePath else { return nil }
        return try? supabase.storage.from(photosBucket).getPublicURL(path: imagePath)
    }

    var frontImageURL: URL? {
        guard let frontImagePath else { return nil }
        return try? supabase.storage.from(photosBucket).getPublicURL(path: frontImagePath)
    }

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// Up to two type emojis, e.g. "🪨🐍".
    var emoji: String {
        types.isEmpty ? "💩" : types.prefix(2).map(\.emoji).joined()
    }
}

/// Tier ratings, worst to best.
enum Rating: String, Codable, CaseIterable, Identifiable {
    case f = "F", d = "D", c = "C", b = "B", a = "A", sPlus = "S+"

    var id: String { rawValue }

    /// 0 for F up to 5 for S+.
    var index: Int { Rating.allCases.firstIndex(of: self)! }
}

/// A user's public profile.
struct Profile: Codable, Identifiable, Hashable {
    let id: UUID
    let username: String
    var avatarPath: String? = nil
    var bio: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, username, bio
        case avatarPath = "avatar_path"
    }

    var avatarURL: URL? {
        guard let avatarPath else { return nil }
        return try? supabase.storage.from(photosBucket).getPublicURL(path: avatarPath)
    }
}

/// A named spot you can log at again ("Home", "Work 3rd floor").
struct SavedPlace: Codable, Identifiable, Hashable {
    let id: UUID
    let name: String
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// A comment on a poop.
struct Comment: Codable, Identifiable, Hashable {
    let id: UUID
    let postId: UUID
    let userId: UUID
    let body: String
    let createdAt: Date
    /// Set when this comment is a reply to another comment.
    let replyToCommentId: UUID?
    /// Who it's replying to (filled in by the database from the comment being replied to).
    let replyToUserId: UUID?

    enum CodingKeys: String, CodingKey {
        case id, body
        case postId = "post_id"
        case userId = "user_id"
        case createdAt = "created_at"
        case replyToCommentId = "reply_to_comment_id"
        case replyToUserId = "reply_to_user_id"
    }
}

/// One person's emoji reaction on a poop.
struct Reaction: Codable, Hashable {
    let postId: UUID
    let userId: UUID
    let emoji: String

    enum CodingKeys: String, CodingKey {
        case emoji
        case postId = "post_id"
        case userId = "user_id"
    }

    static let choices = ["💩", "🔥", "😂", "🤢", "😳", "👑"]
}
