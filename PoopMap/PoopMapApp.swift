import SwiftUI
import Supabase
import WidgetKit
import GoogleMaps
import BackgroundTasks

/// Background refresh job that checks for friend poops while the app is closed.
let backgroundRefreshID = "com.pomarrak.poopmap.refresh"

@main
struct PoopMapApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    init() {
        GMSServices.provideAPIKey(Secrets.googleMapsAPIKey)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { scheduleBackgroundRefresh() }
        }
        .backgroundTask(.appRefresh(backgroundRefreshID)) {
            // Queue the next check first, then look for new friend poops.
            await scheduleBackgroundRefresh()
            await PoopNotifier.checkAll()
            await MainActor.run { WidgetCenter.shared.reloadAllTimelines() }
        }
    }
}

/// Asks iOS to wake the app in ~15 minutes. iOS decides the real timing based on how
/// often you use the app, so it may be later.
func scheduleBackgroundRefresh() {
    let request = BGAppRefreshTaskRequest(identifier: backgroundRefreshID)
    request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
    try? BGTaskScheduler.shared.submit(request)
}

/// Login → pick a username → the app.
struct RootView: View {
    @State private var session: Session?
    @State private var isLoading = true

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
            } else if let session {
                SignedInView(userId: session.user.id)
                    .id(session.user.id)
            } else {
                AuthView()
            }
        }
        .task {
            // The saved login comes first, so you only see the login screen
            // after logging out (or if the login was revoked).
            for await (event, session) in supabase.auth.authStateChanges {
                if event == .signedOut || session == nil {
                    self.session = nil
                } else if self.session?.user.id != session?.user.id {
                    self.session = session
                }
                self.isLoading = false
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }
}

/// Loads the user's profile and asks for a username the first time.
struct SignedInView: View {
    let userId: UUID
    @StateObject private var model: AppModel

    init(userId: UUID) {
        self.userId = userId
        _model = StateObject(wrappedValue: AppModel(userId: userId))
    }

    var body: some View {
        Group {
            if !model.didLoadProfile {
                ProgressView()
            } else if model.myProfile == nil {
                UsernameSetupView()
            } else {
                MainTabView()
            }
        }
        .environmentObject(model)
        .task { await model.loadProfile() }
    }
}

struct MainTabView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView {
            MapScreen()
                .tabItem { Label("Map", systemImage: "map.fill") }
            FeedScreen()
                .tabItem { Label("Feed", systemImage: "photo.stack.fill") }
            NavigationStack { ProfileView(userId: model.userId) }
                .tabItem { Label("Me", systemImage: "person.crop.circle.fill") }
            FriendsScreen()
                .tabItem { Label("Friends", systemImage: "person.2.fill") }
        }
        .tint(.brown)
        .task {
            await PoopNotifier.requestPermission()
            PushRegistration.register()
            await PushRegistration.upload()
        }
        // Shows failures from anywhere in the app (e.g. a reaction that didn't save)
        // instead of quietly undoing the tap.
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}
