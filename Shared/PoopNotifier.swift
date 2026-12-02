import Foundation
import UserNotifications
import Supabase

/// Local notifications for friend poops and "you haven't pooped" reminders.
///
/// These are checked whenever the app or widget refreshes (not instant push),
/// so a friend alert can arrive a few minutes to about an hour after they post.
enum PoopNotifier {
    private static let shared = UserDefaults(suiteName: appGroupID) ?? .standard
    private static let lastSeenKey = "lastNotifiedFriendPoopAt"
    private static var center: UNUserNotificationCenter { .current() }

    // MARK: Friend poops

    /// Loads recent friend poops and notifies about any we haven't told you about yet.
    /// Used by the widget and background refresh, which don't have the app's data loaded.
    static func checkForFriendPoops() async {
        guard let session = try? await supabase.auth.session else { return }
        do {
            let posts: [Post] = try await supabase
                .from("posts")
                .select()
                .neq("user_id", value: session.user.id)
                .order("created_at", ascending: false)
                .limit(10)
                .execute()
                .value
            let ids = Array(Set(posts.map(\.userId))).map(\.uuidString)
            var names: [UUID: String] = [:]
            if !ids.isEmpty {
                let profiles: [Profile] = try await supabase
                    .from("profiles")
                    .select()
                    .in("id", values: ids)
                    .execute()
                    .value
                names = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0.username) })
            }
            await notifyNewFriendPoops(posts, myId: session.user.id, usernames: names)
        } catch {
            // Offline or signed out; try again next refresh.
        }
    }

    /// You're looking at the app, so these poops don't need an alert later.
    static func markSeen(_ posts: [Post], myId: UUID) {
        guard let newest = posts.filter({ $0.userId != myId }).map(\.createdAt).max() else { return }
        let lastSeen = shared.object(forKey: lastSeenKey) as? Date ?? .distantPast
        if newest > lastSeen { shared.set(newest, forKey: lastSeenKey) }
    }

    /// Asks once for permission to send notifications.
    static func requestPermission() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// Sends one notification per friend poop newer than the last one we notified about.
    static func notifyNewFriendPoops(_ posts: [Post], myId: UUID, usernames: [UUID: String]) async {
        let friendPosts = posts
            .filter { $0.userId != myId }
            .sorted { $0.createdAt < $1.createdAt }
        guard let newest = friendPosts.last?.createdAt else { return }

        // First time ever: remember where we are instead of alerting about old poops.
        guard let lastSeen = shared.object(forKey: lastSeenKey) as? Date else {
            shared.set(newest, forKey: lastSeenKey)
            return
        }
        let fresh = friendPosts.filter { $0.createdAt > lastSeen }
        guard !fresh.isEmpty else { return }
        shared.set(newest, forKey: lastSeenKey)

        for post in fresh.suffix(5) {
            let name = usernames[post.userId].map { "@\($0)" } ?? "A friend"
            let content = UNMutableNotificationContent()
            content.title = "\(name) just pooped \(post.emoji)"
            var body = post.typesLabel
            if let place = post.placeName { body += " · \(place)" }
            if let caption = post.caption, !caption.isEmpty { body += "\n\"\(caption)\"" }
            content.body = body
            content.sound = .default
            // Using the post id means a poop is only ever announced once.
            let request = UNNotificationRequest(identifier: "friend-poop-\(post.id)", content: content, trigger: nil)
            try? await center.add(request)
        }
    }

    // MARK: Testing

    /// Sends a sample friend-poop alert (using a real recent friend poop if there is one)
    /// after a few seconds, so you can lock your phone and see it arrive.
    /// Returns false if notifications are turned off.
    @discardableResult
    static func sendTestAlert(latestFriendPost: Post?, username: String?) async -> Bool {
        await requestPermission()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return false
        }

        let content = UNMutableNotificationContent()
        if let post = latestFriendPost {
            content.title = "\(username.map { "@\($0)" } ?? "A friend") just pooped \(post.emoji)"
            content.body = [post.typesLabel, post.placeName].compactMap { $0 }.joined(separator: " · ")
        } else {
            content.title = "@bestie just pooped 🪨🐍"
            content.body = "Hard + Long · San Francisco"
        }
        content.subtitle = "🧪 Test alert"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: "test-\(UUID())", content: content, trigger: trigger))
        return true
    }

    // MARK: "Haven't pooped" reminders

    private static let reminderHour = 20 // 8 PM
    private static let reminderDays = 4

    /// Schedules an 8 PM nudge for each of the next few days you haven't logged a poop.
    /// Call again whenever you log one, so today's nudge gets cancelled.
    static func scheduleNoPoopReminders(lastPoopAt: Date?) {
        let ids = (0..<reminderDays).map { "no-poop-\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let messages = [
            "No 💩 logged today. Everything moving okay down there?",
            "Still no 💩 today. Drink some water, eat some fiber 🥦",
            "Your gut misses you 💩 Log one when it happens!",
            "Day without a 💩? Your friends are out-pooping you 👀",
        ]

        for offset in 0..<reminderDays {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fireAt = calendar.date(bySettingHour: reminderHour, minute: 0, second: 0, of: day),
                  fireAt > .now else { continue }
            if let lastPoopAt, calendar.isDate(lastPoopAt, inSameDayAs: day) { continue }

            let content = UNMutableNotificationContent()
            content.title = "Poop check 🚽"
            content.body = messages[offset % messages.count]
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireAt),
                repeats: false
            )
            center.add(UNNotificationRequest(identifier: ids[offset], content: content, trigger: trigger))
        }
    }
}
