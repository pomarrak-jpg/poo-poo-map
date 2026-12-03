import SwiftUI
import CoreLocation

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
    /// The poops at the pin you tapped (one, or several at the same spot).
    @State private var selected: PoopGroup?
    @State private var showLog = false

    /// Only the last 24 hours show on the map. Older poops still count in stats and profiles.
    private var visiblePosts: [Post] {
        let source: [Post] = switch filter {
        case .mine: model.myPosts
        case .friends: model.friendPosts
        case .all: model.posts
        }
        return source.filter(\.isFresh)
    }

    /// Poops within ~30 m of each other share one pin, newest on top.
    private var groups: [PoopGroup] {
        PoopGroup.cluster(visiblePosts.filter { $0.coordinate != nil })
    }

    private var pins: [MapPin] {
        groups.map { group in
            let top = group.posts[0]
            // The newest photo at this spot is on top; the badge says how many more there are.
            let photo = group.posts.first { $0.imageURL != nil }
            return MapPin(
                id: group.id,
                coordinate: group.coordinate,
                emoji: top.emoji,
                title: group.posts.count > 1 ? "\(group.posts.count) poops" : model.username(for: top.userId),
                isMine: group.posts.allSatisfy { $0.userId == model.userId },
                photoURL: photo?.imageURL,
                count: group.posts.count
            )
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                GoogleMapView(pins: pins, camera: camera) { id in
                    selected = groups.first { $0.id == id }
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
            .sheet(item: $selected) { group in
                PoopGroupSheet(group: group)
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

/// Poops at one spot on the map.
struct PoopGroup: Identifiable {
    let posts: [Post]   // newest first
    var id: UUID { posts[0].id }
    var coordinate: CLLocationCoordinate2D { posts[0].coordinate! }

    /// Groups poops that are within `meters` of each other.
    static func cluster(_ posts: [Post], meters: Double = 30) -> [PoopGroup] {
        var buckets: [[Post]] = []
        for post in posts.sorted(by: { $0.createdAt > $1.createdAt }) {
            guard let c = post.coordinate else { continue }
            let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
            if let i = buckets.firstIndex(where: { bucket in
                let a = bucket[0].coordinate!
                return CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: here) < meters
            }) {
                buckets[i].append(post)
            } else {
                buckets.append([post])
            }
        }
        return buckets.map(PoopGroup.init)
    }
}

/// Shown when you tap a pin: the poop, or a swipeable stack if several happened there.
struct PoopGroupSheet: View {
    let group: PoopGroup
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if group.posts.count > 1 {
                        Text("\(group.posts.count) poops at this spot 💩")
                            .font(.headline)
                    }
                    ForEach(group.posts.filter { p in model.posts.contains { $0.id == p.id } }) { post in
                        PoopCard(post: post)
                    }
                }
                .padding()
            }
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
