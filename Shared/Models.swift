import Foundation
import CoreLocation
import Supabase

/// The kinds of poop you can log.
enum PoopType: String, Codable, CaseIterable, Identifiable {
    case long, short, hard, solid, liquid

    var id: String { rawValue }

    var emoji: String {
        switch self {
        case .long: "🐍"
        case .short: "🤏"
        case .hard: "🪨"
        case .solid: "💩"
        case .liquid: "💦"
        }
    }

    var label: String { rawValue.capitalized }
}

/// A logged poop (row in the `posts` table).
struct Post: Codable, Identifiable, Hashable {
    let id: UUID
    let userId: UUID
    let imagePath: String?
    let caption: String?
    let createdAt: Date
    let latitude: Double?
    let longitude: Double?
    let placeName: String?
    /// Old single-type column, still read for poops logged before multi-type.
    let poopType: PoopType?
    /// Every type this poop was (e.g. hard + long).
    let poopTypes: [PoopType]?

    enum CodingKeys: String, CodingKey {
        case id, caption, latitude, longitude
        case userId = "user_id"
        case imagePath = "image_path"
        case createdAt = "created_at"
        case placeName = "place_name"
        case poopType = "poop_type"
        case poopTypes = "poop_types"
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

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// Up to two type emojis, e.g. "🪨🐍".
    var emoji: String {
        types.isEmpty ? "💩" : types.prefix(2).map(\.emoji).joined()
    }
}

/// A user's public profile.
struct Profile: Codable, Identifiable, Hashable {
    let id: UUID
    let username: String
}
