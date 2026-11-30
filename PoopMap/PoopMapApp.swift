import SwiftUI
import Supabase

@main
struct PoopMapApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Shows the login screen or the home feed depending on whether someone is signed in.
struct RootView: View {
    @State private var session: Session?
    @State private var isLoading = true

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
            } else if let session {
                HomeView(userId: session.user.id)
            } else {
                AuthView()
            }
        }
        .task {
            for await (_, session) in supabase.auth.authStateChanges {
                self.session = session
                self.isLoading = false
            }
        }
    }
}
