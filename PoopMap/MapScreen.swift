import SwiftUI

/// Bay Area Google Map with a pin for every poop you (and your friends) locked.
struct MapScreen: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var location = LocationManager()

    enum Filter: String, CaseIterable, Identifiable {
        case mine = "Mine", friends = "Friends", all = "All"
        var id: String { rawValue }
    }

    @State private var camera: MapCamera = .bayArea
    @State private var filter: Filter = .all
    @State private var selected: Post?
    @State private var showLog = false

    private var visiblePosts: [Post] {
        switch filter {
        case .mine: model.myPosts
        case .friends: model.friendPosts
        case .all: model.posts
        }
    }

    private var pins: [MapPin] {
        visiblePosts.compactMap { post in
            guard let coordinate = post.coordinate else { return nil }
            return MapPin(
                id: post.id,
                coordinate: coordinate,
                emoji: post.emoji,
                title: model.username(for: post.userId),
                isMine: post.userId == model.userId,
                // Photo bubble for 24 hours, then back to a regular emoji pin.
                photoURL: post.isFresh ? post.imageURL : nil
            )
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                GoogleMapView(pins: pins, camera: camera) { id in
                    selected = model.posts.first { $0.id == id }
                }
                .ignoresSafeArea(edges: .bottom)

                Button {
                    showLog = true
                } label: {
                    Text("💩 Log a poop")
                        .font(.headline)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 14)
                        .background(.brown, in: Capsule())
                        .foregroundStyle(.white)
                        .shadow(radius: 6)
                }
                .padding(.bottom, 20)
            }
            .safeAreaInset(edge: .top) {
                Picker("Show", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial)
            }
            .navigationTitle("💩 Poop Map")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Bay Area") {
                        // Nudge it so tapping again still re-centers after you scroll away.
                        camera = camera == .bayArea
                            ? MapCamera(latitude: 37.6, longitude: -122.2, zoom: 9.01)
                            : .bayArea
                    }
                }
            }
            .sheet(item: $selected) { post in
                PoopDetailSheet(post: post)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showLog) {
                LogPoopView(userId: model.userId) {
                    Task { await model.refresh() }
                }
            }
            .onAppear { location.requestLocation() }
            .task { await model.refresh() }
        }
    }
}

/// Details for one poop, shown when you tap a pin.
struct PoopDetailSheet: View {
    let post: Post
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            PoopCard(post: post, username: model.username(for: post.userId))
                .padding()
        }
    }
}
