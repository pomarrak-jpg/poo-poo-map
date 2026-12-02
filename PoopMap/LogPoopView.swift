import SwiftUI
import CoreLocation

/// Log a poop: grab your location, pick a type, add a photo if you want, and lock it.
struct LogPoopView: View {
    private static let previewPinID = UUID()

    let userId: UUID
    let onLocked: () -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @StateObject private var location = LocationManager()

    /// A saved place you picked instead of your GPS spot.
    @State private var savedPlace: SavedPlace?
    @State private var showNamePrompt = false
    @State private var newPlaceName = ""
    @State private var rating: Rating?
    @State private var styleStrength = 0.5

    @State private var poopTypes: Set<PoopType> = []
    /// The photo as taken (shrunk and upright). Never uploaded when a style is on.
    @State private var image: UIImage?
    @State private var photoStyle: PhotoStyle = .original
    /// `image` with the style applied: what your friends will see.
    @State private var styledImage: UIImage?
    @State private var caption = ""
    /// Front-camera selfie from the BeReal-style capture.
    @State private var selfie: UIImage?
    /// Whether the selfie is shown big in the preview (tap the small one to swap).
    @State private var previewSwapped = false
    @State private var showCamera = false
    @State private var isLocking = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    locationRow
                    savedPlacesRow
                } header: {
                    Text("📍 Where")
                }

                Section {
                    RatingSlider(rating: $rating)
                        .padding(.vertical, 6)
                } header: {
                    Text("🏆 Rate it")
                }

                Section {
                    typePicker
                } header: {
                    Text("💩 What kind")
                } footer: {
                    Text("Pick at least one. As many as fit.")
                }

                Section {
                    photoSection
                } header: {
                    Text("📸 Photo")
                } footer: {
                    Text("Selfie first, then the back camera. Style only changes the poop pic.")
                }

                Section {
                    TextField("Caption (optional)", text: $caption, axis: .vertical)
                        .lineLimit(1...3)
                }

                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }

                Section {
                    Button {
                        Task { await lock() }
                    } label: {
                        HStack {
                            Spacer()
                            if isLocking {
                                ProgressView()
                            } else {
                                Text("🔒 Lock it")
                                    .font(.headline)
                            }
                            Spacer()
                        }
                    }
                    .disabled(isLocking || !missing.isEmpty)
                } footer: {
                    if !missing.isEmpty {
                        Text("Still need: " + missing.joined(separator: ", "))
                            .foregroundStyle(.orange)
                    } else {
                        Text(spot == nil
                             ? "No location yet. You can still lock it, but it won't show on the map."
                             : "Your friends will see this on their map and widget.")
                    }
                }
            }
            .navigationTitle("Log a poop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .interactiveDismissDisabled(isLocking)
            .onAppear { location.requestLocation() }
            .fullScreenCover(isPresented: $showCamera) {
                DualCameraView { photo in
                    selfie = photo.front
                    previewSwapped = false
                    setPhoto(photo.back)
                }
            }
            .onChange(of: photoStyle) { restyle() }
            .onChange(of: styleStrength) { restyle() }
            .alert("Name this spot", isPresented: $showNamePrompt) {
                TextField("e.g. Home, Work 3rd floor", text: $newPlaceName)
                Button("Save") { Task { await saveCurrentSpot() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Next time, tap it to log here in one go.")
            }
        }
    }

    // MARK: Sections

    /// Where the poop will be pinned: the saved place you picked, or your GPS spot.
    private var spot: (coordinate: CLLocationCoordinate2D, name: String?)? {
        if let savedPlace { return (savedPlace.coordinate, savedPlace.name) }
        if let loc = location.location { return (loc.coordinate, location.placeName) }
        return nil
    }

    @ViewBuilder
    private var locationRow: some View {
        if let spot {
            VStack(alignment: .leading, spacing: 8) {
                GoogleMapView(
                    pins: [MapPin(id: Self.previewPinID, coordinate: spot.coordinate,
                                  emoji: pinEmoji, title: "", isMine: true)],
                    camera: MapCamera(latitude: spot.coordinate.latitude,
                                      longitude: spot.coordinate.longitude, zoom: 17),
                    showsMyLocation: false,
                    isInteractive: false
                )
                .frame(height: 140)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .allowsHitTesting(false)

                HStack {
                    Text(savedPlace.map { "⭐️ \($0.name)" } ?? location.placeName ?? "Pinned your spot")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if savedPlace == nil, location.location != nil {
                        Button("Save spot") {
                            newPlaceName = ""
                            showNamePrompt = true
                        }
                        .font(.subheadline)
                    }
                }
            }
        } else if let message = location.errorMessage {
            VStack(alignment: .leading, spacing: 6) {
                Text(message).font(.subheadline)
                Button("Try again") { location.requestLocation() }
            }
        } else {
            HStack {
                ProgressView()
                Text("Finding where you are…").foregroundStyle(.secondary)
            }
        }
    }

    /// Chips for your saved places. Tap one to log there; tap again to go back to GPS.
    @ViewBuilder
    private var savedPlacesRow: some View {
        if !model.savedPlaces.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("📍 Here", isOn: savedPlace == nil) { savedPlace = nil }
                    ForEach(model.savedPlaces) { place in
                        chip("⭐️ \(place.name)", isOn: savedPlace == place) {
                            savedPlace = savedPlace == place ? nil : place
                        }
                        .contextMenu {
                            Button("Delete spot", systemImage: "trash", role: .destructive) {
                                Task {
                                    try? await PlaceService.delete(place)
                                    if savedPlace == place { savedPlace = nil }
                                    model.savedPlaces.removeAll { $0 == place }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(isOn ? Color.brown : Color.secondary.opacity(0.15), in: Capsule())
                .foregroundStyle(isOn ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    /// Selected types in a fixed order, so "Hard + Long" always reads the same way.
    private var orderedTypes: [PoopType] {
        PoopType.allCases.filter(poopTypes.contains)
    }

    private var pinEmoji: String {
        orderedTypes.isEmpty ? "💩" : orderedTypes.prefix(2).map(\.emoji).joined()
    }

    /// Everything required before a poop can be locked.
    private var missing: [String] {
        var list: [String] = []
        if poopTypes.isEmpty { list.append("a type") }
        if rating == nil { list.append("a tier") }
        if image == nil || selfie == nil { list.append("a photo") }
        return list
    }

    private var typePicker: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(PoopType.allCases) { type in
                let isOn = poopTypes.contains(type)
                Button {
                    if isOn { poopTypes.remove(type) } else { poopTypes.insert(type) }
                } label: {
                    VStack(spacing: 4) {
                        Text(type.emoji).font(.title2)
                        Text(type.label).font(.caption2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(isOn ? Color.brown.opacity(0.25) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(isOn ? Color.brown : Color.secondary.opacity(0.3),
                                    lineWidth: isOn ? 2 : 1)
                    )
                    .overlay(alignment: .topTrailing) {
                        if isOn {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.brown)
                                .padding(3)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var photoSection: some View {
        if let image, let selfie {
            let big = previewSwapped ? selfie : (styledImage ?? image)
            let small = previewSwapped ? (styledImage ?? image) : selfie
            VStack(spacing: 12) {
                ZStack(alignment: .topLeading) {
                    Image(uiImage: big)
                        .resizable()
                        .interpolation(photoStyle == .pixel && !previewSwapped ? .none : .high)
                        .scaledToFill()
                        .frame(height: 300)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .contentShape(RoundedRectangle(cornerRadius: 14))
                    Button {
                        withAnimation(.spring(response: 0.3)) { previewSwapped.toggle() }
                    } label: {
                        Image(uiImage: small)
                            .resizable()
                            .interpolation(photoStyle == .pixel && previewSwapped ? .none : .high)
                            .scaledToFill()
                            .frame(width: 90, height: 120)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white, lineWidth: 2))
                            .contentShape(RoundedRectangle(cornerRadius: 12))
                            .shadow(radius: 4)
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                }

                Picker("Style", selection: $photoStyle) {
                    ForEach(PhotoStyle.allCases) { style in
                        Text("\(style.emoji) \(style.rawValue)").tag(style)
                    }
                }
                .pickerStyle(.segmented)

                if photoStyle.hasStrength {
                    HStack {
                        Text("Light").font(.caption).foregroundStyle(.secondary)
                        Slider(value: $styleStrength, in: 0...1)
                        Text("Heavy").font(.caption).foregroundStyle(.secondary)
                    }
                }

                Button {
                    showCamera = true
                } label: {
                    Label("Retake", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        } else {
            Button {
                showCamera = true
            } label: {
                VStack(spacing: 6) {
                    Image(systemName: "camera.fill").font(.largeTitle)
                    Text("Take your poop pic").font(.headline)
                    Text("🤳 selfie, then 💩").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            }
            .buttonStyle(.bordered)
            .tint(.brown)
        }
    }

    // MARK: Actions

    /// Stores the photo upright and upload-sized, then re-applies the current style.
    private func setPhoto(_ picked: UIImage) {
        image = picked.resizedForUpload()
        restyle()
    }

    private func restyle() {
        guard let image else { styledImage = nil; return }
        styledImage = PhotoEffects.apply(photoStyle, strength: styleStrength, to: image)
    }

    private func saveCurrentSpot() async {
        let name = newPlaceName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, let loc = location.location else { return }
        do {
            let place = try await PlaceService.save(
                name: String(name.prefix(40)),
                latitude: loc.coordinate.latitude,
                longitude: loc.coordinate.longitude
            )
            model.savedPlaces.insert(place, at: 0)
            savedPlace = place
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func lock() async {
        isLocking = true
        errorMessage = nil
        defer { isLocking = false }

        // Only the styled poop pic leaves the phone, never the original.
        guard missing.isEmpty,
              let back = (styledImage ?? image)?.jpegData(compressionQuality: 0.7),
              let front = selfie?.jpegData(compressionQuality: 0.7) else { return }
        let trimmed = caption.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            try await PostService.lockPoop(
                userId: userId,
                types: orderedTypes,
                rating: rating!,
                backJPEG: back,
                frontJPEG: front,
                caption: trimmed.isEmpty ? nil : trimmed,
                latitude: spot?.coordinate.latitude,
                longitude: spot?.coordinate.longitude,
                placeName: spot?.name
            )
            onLocked()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
