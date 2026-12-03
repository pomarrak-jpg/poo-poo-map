import UIKit
import UserNotifications
import Supabase

/// Signs this phone up for instant push notifications.
///
/// Push only works in builds signed by a paid Apple account with the push entitlement
/// (the TestFlight build). In other builds iOS refuses the registration, and the app keeps
/// using its local check-every-so-often alerts instead.
enum PushRegistration {
    private static let shared = UserDefaults(suiteName: appGroupID) ?? .standard
    private static let tokenKey = "apnsDeviceToken"

    /// True once this phone has a push token, so local friend/activity alerts can step aside.
    static var isEnabled: Bool { shared.string(forKey: tokenKey) != nil }

    static func register() {
        UIApplication.shared.registerForRemoteNotifications()
    }

    /// Called by iOS with this phone's push address.
    static func didRegister(_ deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        shared.set(token, forKey: tokenKey)
        Task { await upload() }
    }

    static func didFail() {
        shared.removeObject(forKey: tokenKey)
    }

    /// Saves the token for the signed-in user. Safe to call often.
    static func upload() async {
        guard let token = shared.string(forKey: tokenKey),
              (try? await supabase.auth.session) != nil else { return }
        #if DEBUG
        let environment = "sandbox"       // builds run from Xcode
        #else
        let environment = "production"    // TestFlight / App Store
        #endif
        _ = try? await supabase.rpc("register_device", params: ["device_token": token, "env": environment]).execute()
    }

    /// Stops push to this phone (before logging out).
    static func unregister() async {
        guard let token = shared.string(forKey: tokenKey) else { return }
        _ = try? await supabase.rpc("unregister_device", params: ["device_token": token]).execute()
    }

    /// You opened the app, so nothing waiting for you needs a second nudge.
    static func markAllSeen(userId: UUID) async {
        struct Seen: Encodable {
            let seenAt: Date
            enum CodingKeys: String, CodingKey { case seenAt = "seen_at" }
        }
        _ = try? await supabase
            .from("notifications")
            .update(Seen(seenAt: .now))
            .eq("recipient_id", value: userId)
            .is("seen_at", value: nil)
            .execute()
    }
}

/// Receives the push token from iOS and shows alerts while the app is open.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PushRegistration.didRegister(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        PushRegistration.didFail()
    }

    /// Show the banner even if Poop Map is open.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
