import SwiftUI
import Supabase

/// Add friends by username, accept requests, and see who you're friends with.
struct FriendsScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var usernameToAdd = ""
    @State private var isSending = false
    @State private var message: String?
    @State private var notificationMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text("Your username")
                        Spacer()
                        Text("@\(model.myProfile?.username ?? "")")
                            .bold()
                            .textSelection(.enabled)
                    }
                } footer: {
                    Text("Tell your friends this so they can add you.")
                }

                Section("➕ Add a friend") {
                    HStack {
                        TextField("their username", text: $usernameToAdd)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { Task { await send() } }
                        Button {
                            Task { await send() }
                        } label: {
                            if isSending { ProgressView() } else { Text("Add") }
                        }
                        .disabled(usernameToAdd.trimmingCharacters(in: .whitespaces).isEmpty || isSending)
                    }
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                }

                if !model.incomingRequests.isEmpty {
                    Section("📬 Requests") {
                        ForEach(model.incomingRequests) { request in
                            HStack {
                                Text("@\(model.username(for: request.requesterId))")
                                Spacer()
                                Button("Accept") {
                                    Task {
                                        try? await FriendService.accept(request)
                                        await model.refresh()
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.brown)
                                Button("Decline", role: .destructive) {
                                    Task {
                                        try? await FriendService.remove(request)
                                        await model.refresh()
                                    }
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }

                Section("👥 Friends") {
                    if model.friends.isEmpty {
                        Text("No friends yet. Add someone above!")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.friends) { friendship in
                        let friendId = friendship.otherUser(me: model.userId)
                        NavigationLink {
                            ProfileView(userId: friendId)
                        } label: {
                            HStack {
                                Avatar(profile: model.profile(for: friendId), size: 32)
                                Text("@\(model.username(for: friendId))")
                                Spacer()
                                Text("\(model.posts.filter { $0.userId == friendId }.count) 💩")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) {
                                Task {
                                    try? await FriendService.remove(friendship)
                                    await model.refresh()
                                }
                            }
                        }
                    }
                }

                if !model.outgoingRequests.isEmpty {
                    Section("⏳ Waiting on") {
                        ForEach(model.outgoingRequests) { request in
                            Text("@\(model.username(for: request.addresseeId))")
                                .foregroundStyle(.secondary)
                                .swipeActions {
                                    Button("Cancel", role: .destructive) {
                                        Task {
                                            try? await FriendService.remove(request)
                                            await model.refresh()
                                        }
                                    }
                                }
                        }
                    }
                }

                Section {
                    Button("🔔 Send a test notification") {
                        Task {
                            let latest = model.friendPosts.first
                            let ok = await PoopNotifier.sendTestAlert(
                                latestFriendPost: latest,
                                username: latest.map { model.username(for: $0.userId) }
                            )
                            notificationMessage = ok
                                ? "Sending in 5 seconds. Lock your phone or go to the home screen 👀"
                                : "Notifications are off. Turn them on in Settings → Poop Map → Notifications."
                        }
                    }
                    if let notificationMessage {
                        Text(notificationMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("🔔 Notifications")
                } footer: {
                    Text("Friend alerts can take 15–60 minutes. You also get an 8 PM nudge on days you haven't logged a poop.")
                }

                Section {
                    Button("Log out", role: .destructive) {
                        Task {
                            await PushRegistration.unregister()
                            try? await supabase.auth.signOut()
                        }
                    }
                }
            }
            .navigationTitle("Friends")
            .refreshable { await model.refresh() }
        }
    }

    private func send() async {
        let name = usernameToAdd.trimmingCharacters(in: .whitespaces).lowercased()
            .replacingOccurrences(of: "@", with: "")
        guard !name.isEmpty else { return }
        isSending = true
        message = nil
        defer { isSending = false }
        do {
            try await FriendService.sendRequest(from: model.userId, toUsername: name)
            message = "Request sent to @\(name) 🎉"
            usernameToAdd = ""
            await model.refresh()
        } catch {
            message = error.localizedDescription
        }
    }
}
