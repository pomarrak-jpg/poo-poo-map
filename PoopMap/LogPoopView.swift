import SwiftUI
import PhotosUI

/// Log a poop: grab your location, pick a type, add a photo if you want, and lock it.
struct LogPoopView: View {
    private static let previewPinID = UUID()

    let userId: UUID
    let onLocked: () -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var location = LocationManager()

    @State private var poopTypes: Set<PoopType> = [.solid]
    /// The photo as taken (shrunk and upright). Never uploaded when a style is on.
    @State private var image: UIImage?
    @State private var photoStyle: PhotoStyle = .original
    /// `image` with the style applied: what your friends will see.
    @State private var styledImage: UIImage?
    @State private var caption = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var isLocking = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("📍 Where") {
                    locationRow
                }

                Section {
                    typePicker
                } header: {
                    Text("💩 What kind")
                } footer: {
                    Text("Pick as many as fit.")
                }

                Section("📸 Photo for your friends' widget (optional)") {
                    photoSection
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
                    .disabled(isLocking || poopTypes.isEmpty)
                } footer: {
                    Text(location.location == nil
                         ? "No location yet. You can still lock it, but it won't show on the map."
                         : "Your friends will see this on their map and widget.")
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
            .onChange(of: pickerItem) { _, item in
                Task { await loadPicked(item) }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { setPhoto($0) }
                    .ignoresSafeArea()
            }
            .onChange(of: photoStyle) { restyle() }
        }
    }

    // MARK: Sections

    @ViewBuilder
    private var locationRow: some View {
        if let loc = location.location {
            VStack(alignment: .leading, spacing: 8) {
                GoogleMapView(
                    pins: [MapPin(id: Self.previewPinID, coordinate: loc.coordinate,
                                  emoji: pinEmoji, title: "", isMine: true)],
                    camera: MapCamera(latitude: loc.coordinate.latitude,
                                      longitude: loc.coordinate.longitude, zoom: 17),
                    showsMyLocation: false,
                    isInteractive: false
                )
                .frame(height: 140)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .allowsHitTesting(false)

                Text(location.placeName ?? "Pinned your spot")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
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

    /// Selected types in a fixed order, so "Hard + Long" always reads the same way.
    private var orderedTypes: [PoopType] {
        PoopType.allCases.filter(poopTypes.contains)
    }

    private var pinEmoji: String {
        orderedTypes.isEmpty ? "💩" : orderedTypes.prefix(2).map(\.emoji).joined()
    }

    private var typePicker: some View {
        HStack(spacing: 8) {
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
        if let image {
            VStack(spacing: 12) {
                ZStack(alignment: .topTrailing) {
                    Image(uiImage: styledImage ?? image)
                        .resizable()
                        .interpolation(photoStyle == .pixel ? .none : .high)
                        .scaledToFill()
                        .frame(height: 260)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    Button {
                        self.image = nil
                        styledImage = nil
                        photoStyle = .original
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.white, .black.opacity(0.6))
                    }
                    .padding(8)
                }

                Picker("Style", selection: $photoStyle) {
                    ForEach(PhotoStyle.allCases) { style in
                        Text("\(style.emoji) \(style.rawValue)").tag(style)
                    }
                }
                .pickerStyle(.segmented)

                Button {
                    setPhoto(image.flippedHorizontally())
                } label: {
                    Label("Flip", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        } else {
            HStack {
                if CameraPicker.isAvailable {
                    Button {
                        showCamera = true
                    } label: {
                        Label("Camera", systemImage: "camera.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label("Library", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: Actions

    private func loadPicked(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        defer { pickerItem = nil }
        if let data = try? await item.loadTransferable(type: Data.self),
           let picked = UIImage(data: data) {
            setPhoto(picked)
        } else {
            errorMessage = "Couldn't load that photo."
        }
    }

    /// Stores the photo upright and upload-sized, then re-applies the current style.
    private func setPhoto(_ picked: UIImage) {
        image = picked.resizedForUpload()
        restyle()
    }

    private func restyle() {
        guard let image else { styledImage = nil; return }
        styledImage = PhotoEffects.apply(photoStyle, to: image)
    }

    private func lock() async {
        isLocking = true
        errorMessage = nil
        defer { isLocking = false }

        // Only the styled version leaves the phone.
        let jpeg = (styledImage ?? image)?.jpegData(compressionQuality: 0.7)
        let trimmed = caption.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            try await PostService.lockPoop(
                userId: userId,
                types: orderedTypes,
                jpegData: jpeg,
                caption: trimmed.isEmpty ? nil : trimmed,
                latitude: location.location?.coordinate.latitude,
                longitude: location.location?.coordinate.longitude,
                placeName: location.placeName
            )
            onLocked()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
