import SwiftUI
import PhotosUI

/// Anyone's profile: pic, bio, friends, stats, gallery, and a poop calendar.
struct ProfileView: View {
    let userId: UUID

    @EnvironmentObject private var model: AppModel
    @State private var profile: Profile?
    @State private var posts: [Post] = []
    @State private var friendCount: Int?
    @State private var tab: Tab = .stats
    @State private var showEdit = false
    @State private var selectedPost: Post?
    @State private var avatarItem: PhotosPickerItem?
    @State private var showAvatarPicker = false
    @State private var isUploadingAvatar = false

    enum Tab: String, CaseIterable, Identifiable {
        case stats = "📊 Stats", gallery = "🖼️ Gallery", calendar = "📅 Calendar"
        var id: String { rawValue }
    }

    private var isMe: Bool { userId == model.userId }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header

                Picker("Section", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                switch tab {
                case .stats:
                    StatsSection(posts: posts)
                case .gallery:
                    GalleryGrid(posts: posts) { selectedPost = $0 }
                case .calendar:
                    PoopCalendar(posts: posts) { selectedPost = $0 }
                }
            }
            .padding()
        }
        .navigationTitle(isMe ? "Me" : "@\(profile?.username ?? "")")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isMe {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") { showEdit = true }
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            EditProfileView()
        }
        .sheet(item: $selectedPost) { post in
            NavigationStack {
                ScrollView { PoopCard(post: post).padding() }
            }
            .presentationDetents([.medium, .large])
        }
        .refreshable { await load() }
        .task { await load() }
        .onChange(of: model.myProfile) { if isMe { profile = model.myProfile } }
        .photosPicker(isPresented: $showAvatarPicker, selection: $avatarItem, matching: .images)
        .onChange(of: avatarItem) { _, item in
            guard let item else { return }
            Task { await uploadAvatar(item) }
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            if isMe {
                // Tap your own picture to pick a photo, or go back to the cartoon.
                Menu {
                    Button("Choose a photo", systemImage: "photo") { showAvatarPicker = true }
                    if profile?.avatarPath != nil {
                        Button("Use my cartoon instead", systemImage: "face.smiling") {
                            Task { await useCartoon() }
                        }
                    }
                } label: {
                    Avatar(profile: profile, size: 96)
                        .overlay {
                            if isUploadingAvatar {
                                Circle().fill(.black.opacity(0.4))
                                ProgressView().tint(.white)
                            }
                        }
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "camera.circle.fill")
                                .font(.title)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .brown)
                        }
                }
                .buttonStyle(.plain)
                .disabled(isUploadingAvatar)
                if profile?.avatarPath == nil {
                    Text("Tap to add a profile pic").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Avatar(profile: profile, size: 96)
            }
            Text("@\(profile?.username ?? "…")")
                .font(.title2.bold())
            if let bio = profile?.bio, !bio.isEmpty {
                Text(bio)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            } else if isMe {
                Button("Add a bio") { showEdit = true }.font(.subheadline)
            }
            HStack(spacing: 28) {
                count("\(posts.count)", "poops")
                count(friendCount.map(String.init) ?? "–", "friends")
                count("\(Set(posts.map { Calendar.current.startOfDay(for: $0.createdAt) }).count)", "days")
            }
            .padding(.top, 4)
        }
    }

    private func count(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func useCartoon() async {
        guard var mine = model.myProfile else { return }
        isUploadingAvatar = true
        defer { isUploadingAvatar = false }
        do {
            try await ProfileService.clearAvatar(for: mine.id, oldPath: mine.avatarPath)
            mine.avatarPath = nil
            model.updateMyProfile(mine)
            profile = mine
        } catch {
            model.errorMessage = error.localizedDescription
        }
    }

    private func uploadAvatar(_ item: PhotosPickerItem) async {
        defer { avatarItem = nil }
        guard var mine = model.myProfile,
              let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = image.resizedForUpload(maxDimension: 600).jpegData(compressionQuality: 0.8) else { return }
        isUploadingAvatar = true
        defer { isUploadingAvatar = false }
        do {
            mine.avatarPath = try await ProfileService.uploadAvatar(jpeg, for: mine.id)
            model.updateMyProfile(mine)
            profile = mine
        } catch {
            model.errorMessage = error.localizedDescription
        }
    }

    private func load() async {
        profile = model.profile(for: userId)
        if let fresh = try? await ProfileService.fetchProfile(id: userId) {
            profile = fresh
            if isMe { model.updateMyProfile(fresh) } else { model.profiles[userId] = fresh }
        }
        if let list = try? await PostService.fetchUser(userId) { posts = list }
        friendCount = try? await ProfileService.friendCount(of: userId)
    }
}

/// Grid of everyone's photo poops, newest first.
struct GalleryGrid: View {
    let posts: [Post]
    let onTap: (Post) -> Void

    private var photoPosts: [Post] { posts.filter { $0.imageURL != nil } }

    var body: some View {
        if photoPosts.isEmpty {
            Text("No photos yet 📸")
                .foregroundStyle(.secondary)
                .padding(.vertical, 40)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                ForEach(photoPosts) { post in
                    Button { onTap(post) } label: {
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay {
                                AsyncImage(url: post.imageURL) { image in
                                    image.resizable().scaledToFill()
                                } placeholder: {
                                    Color.secondary.opacity(0.15)
                                }
                            }
                            .clipped()
                            .overlay(alignment: .topTrailing) {
                                if let rating = post.rating {
                                    RatingBadge(rating: rating).scaleEffect(0.8).padding(3)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .contentShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Month calendar: each day shows its poop count (and photo). Tap a day to see its poops.
struct PoopCalendar: View {
    let posts: [Post]
    let onTap: (Post) -> Void

    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)!.start
    @State private var selectedDay: Date?

    private var calendar: Calendar { .current }

    private var byDay: [Date: [Post]] {
        Dictionary(grouping: posts) { calendar.startOfDay(for: $0.createdAt) }
    }

    /// The month's days, with blanks before the 1st so weekdays line up.
    private var cells: [Date?] {
        let range = calendar.range(of: .day, in: .month, for: month)!
        let firstWeekday = calendar.component(.weekday, from: month)
        let blanks = (firstWeekday - calendar.firstWeekday + 7) % 7
        let days = range.map { calendar.date(byAdding: .day, value: $0 - 1, to: month)! }
        return Array(repeating: nil, count: blanks) + days
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left") }
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year())).font(.headline)
                Spacer()
                Button { shiftMonth(1) } label: { Image(systemName: "chevron.right") }
            }

            let symbols = calendar.veryShortWeekdaySymbols
            let ordered = Array(symbols[(calendar.firstWeekday - 1)...] + symbols[..<(calendar.firstWeekday - 1)])
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(ordered.indices, id: \.self) { i in
                    Text(ordered[i]).font(.caption2.bold()).foregroundStyle(.secondary)
                }
                ForEach(cells.indices, id: \.self) { i in
                    if let day = cells[i] {
                        dayCell(day)
                    } else {
                        Color.clear.frame(height: 48)
                    }
                }
            }

            if let selectedDay {
                let dayPosts = byDay[selectedDay, default: []]
                VStack(alignment: .leading, spacing: 8) {
                    Text(selectedDay.formatted(date: .complete, time: .omitted)).font(.headline)
                    if dayPosts.isEmpty {
                        Text("No poops this day.").foregroundStyle(.secondary)
                    }
                    ForEach(dayPosts) { post in
                        Button { onTap(post) } label: {
                            HStack {
                                Text(post.emoji)
                                Text(post.typesLabel)
                                if let rating = post.rating { RatingBadge(rating: rating) }
                                Spacer()
                                Text(post.createdAt.formatted(date: .omitted, time: .shortened))
                                    .foregroundStyle(.secondary)
                                if post.imageURL != nil { Image(systemName: "photo") }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let dayPosts = byDay[day, default: []]
        let photo = dayPosts.first { $0.imageURL != nil }
        let isSelected = selectedDay == day
        return Button {
            selectedDay = isSelected ? nil : day
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(dayPosts.isEmpty ? Color.secondary.opacity(0.08) : Color.brown.opacity(0.25))
                if let url = photo?.imageURL {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill().opacity(0.55)
                    } placeholder: { Color.clear }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .allowsHitTesting(false)
                }
                VStack(spacing: 0) {
                    Text("\(calendar.component(.day, from: day))")
                        .font(.caption2)
                        .foregroundStyle(calendar.isDateInToday(day) ? .brown : .primary)
                    if !dayPosts.isEmpty {
                        Text(dayPosts.count == 1 ? "💩" : "💩\(dayPosts.count)")
                            .font(.caption2.bold())
                    }
                }
            }
            .frame(height: 48)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? Color.brown : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }

    private func shiftMonth(_ by: Int) {
        month = calendar.date(byAdding: .month, value: by, to: month)!
        selectedDay = nil
    }
}

/// Change your profile pic and bio.
struct EditProfileView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var bio = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var newAvatar: UIImage?
    /// Go back to the cartoon headshot when saving.
    @State private var useCartoon = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 10) {
                            if let newAvatar {
                                Image(uiImage: newAvatar)
                                    .resizable().scaledToFill()
                                    .frame(width: 96, height: 96)
                                    .clipShape(Circle())
                                    .contentShape(Circle())
                            } else if useCartoon, let me = model.myProfile {
                                Avatar(profile: Profile(id: me.id, username: me.username), size: 96)
                            } else {
                                Avatar(profile: model.myProfile, size: 96)
                            }
                            PhotosPicker("Change photo", selection: $pickerItem, matching: .images)
                            if newAvatar != nil || (model.myProfile?.avatarPath != nil && !useCartoon) {
                                Button("Use my cartoon instead") {
                                    newAvatar = nil
                                    useCartoon = true
                                }
                                .font(.subheadline)
                            }
                        }
                        Spacer()
                    }
                }

                Section {
                    TextField("Say something about your bowels…", text: $bio, axis: .vertical)
                        .lineLimit(2...4)
                } header: {
                    Text("Bio")
                } footer: {
                    Text("\(bio.count)/160")
                }

                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Edit profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving { ProgressView() } else { Button("Save") { Task { await save() } } }
                }
            }
            .onAppear { bio = model.myProfile?.bio ?? "" }
            .onChange(of: pickerItem) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        newAvatar = image
                        useCartoon = false
                    }
                }
            }
        }
    }

    private func save() async {
        guard var profile = model.myProfile else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let trimmed = String(bio.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
            try await ProfileService.updateBio(trimmed.isEmpty ? nil : trimmed, for: profile.id)
            profile.bio = trimmed.isEmpty ? nil : trimmed

            if let newAvatar, let jpeg = newAvatar.resizedForUpload(maxDimension: 600).jpegData(compressionQuality: 0.8) {
                profile.avatarPath = try await ProfileService.uploadAvatar(jpeg, for: profile.id)
            } else if useCartoon, profile.avatarPath != nil {
                try await ProfileService.clearAvatar(for: profile.id, oldPath: profile.avatarPath)
                profile.avatarPath = nil
            }
            model.updateMyProfile(profile)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
