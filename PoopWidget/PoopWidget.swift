import WidgetKit
import SwiftUI
import ImageIO
import Supabase

// Locket-style home screen widget: shows your friends' latest poop.

struct PoopEntry: TimelineEntry {
    enum State {
        case poop(username: String, emoji: String, typeLabel: String, place: String?, postedAt: Date, image: UIImage?)
        case noFriendsPoops
        case signedOut
    }

    let date: Date
    let state: State
}

struct PoopProvider: TimelineProvider {
    func placeholder(in context: Context) -> PoopEntry {
        PoopEntry(date: .now, state: .poop(
            username: "bestie", emoji: "💩", typeLabel: "Solid",
            place: "San Francisco", postedAt: .now, image: nil
        ))
    }

    func getSnapshot(in context: Context, completion: @escaping (PoopEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        Task { completion(await loadEntry()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PoopEntry>) -> Void) {
        Task {
            // The widget refreshes even when the app is closed, so it also sends friend-poop, reaction, and comment alerts.
            await PoopNotifier.checkAll()
            let entry = await loadEntry()
            // iOS decides the exact timing; this asks for a refresh about every 15 minutes.
            let next = Calendar.current.date(byAdding: .minute, value: 15, to: .now)!
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }

    private func loadEntry() async -> PoopEntry {
        guard let session = try? await supabase.auth.session else {
            return PoopEntry(date: .now, state: .signedOut)
        }
        do {
            // The database only returns your own and your friends' posts.
            let posts: [Post] = try await supabase
                .from("posts")
                .select()
                .neq("user_id", value: session.user.id)
                .order("created_at", ascending: false)
                .limit(1)
                .execute()
                .value

            guard let post = posts.first else {
                return PoopEntry(date: .now, state: .noFriendsPoops)
            }

            let profiles: [Profile] = try await supabase
                .from("profiles")
                .select()
                .eq("id", value: post.userId)
                .limit(1)
                .execute()
                .value

            var image: UIImage?
            if let url = post.imageURL,
               let (data, _) = try? await URLSession.shared.data(from: url) {
                image = downsample(data, maxPixels: 700)
            }

            return PoopEntry(date: .now, state: .poop(
                username: profiles.first?.username ?? "a friend",
                emoji: post.emoji,
                typeLabel: post.typesLabel,
                place: post.placeName,
                postedAt: post.createdAt,
                image: image
            ))
        } catch {
            return PoopEntry(date: .now, state: .noFriendsPoops)
        }
    }

    /// Widgets have a small memory budget, so shrink photos before showing them.
    private func downsample(_ data: Data, maxPixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

struct PoopWidgetView: View {
    let entry: PoopEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch entry.state {
        case let .poop(username, emoji, typeLabel, place, postedAt, image):
            ZStack(alignment: .bottomLeading) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Text(emoji)
                        .font(.system(size: family == .systemSmall ? 64 : 96))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(emoji) @\(username)")
                        .font(.caption.bold())
                    Text(subtitle(typeLabel: typeLabel, place: place, postedAt: postedAt))
                        .font(.caption2)
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
                .padding(8)
            }

        case .noFriendsPoops:
            message("💩", "No friend poops yet")

        case .signedOut:
            message("🔑", "Open Poop Map to log in")
        }
    }

    private func subtitle(typeLabel: String, place: String?, postedAt: Date) -> String {
        let time = postedAt.formatted(.relative(presentation: .named))
        if family != .systemSmall, let place { return "\(typeLabel) · \(place) · \(time)" }
        return "\(typeLabel) · \(time)"
    }

    private func message(_ emoji: String, _ text: String) -> some View {
        VStack(spacing: 6) {
            Text(emoji).font(.largeTitle)
            Text(text)
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
    }
}

struct PoopWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PoopWidget", provider: PoopProvider()) { entry in
            PoopWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.brown.opacity(0.2) }
        }
        .configurationDisplayName("Friends' Poops")
        .description("Your friends' latest poop, right on your home screen.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

@main
struct PoopWidgetBundle: WidgetBundle {
    var body: some Widget {
        PoopWidget()
    }
}
