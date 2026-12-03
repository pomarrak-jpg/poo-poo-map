import SwiftUI
import AVFoundation

/// The two halves of a BeReal-style photo.
struct DualPhoto {
    /// Back camera: the poop. Shown big by default.
    var back: UIImage
    /// Front camera: your face. Shown small by default.
    var front: UIImage
}

/// Takes a selfie with the front camera, then flips and takes the back-camera shot.
struct DualCameraView: View {
    let onDone: (DualPhoto) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var camera = CameraController()
    @State private var front: UIImage?
    @State private var flash = false

    private var step: AVCaptureDevice.Position { front == nil ? .front : .back }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            CameraPreview(session: camera.session)
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .padding(.horizontal, 8)
                .padding(.top, 60)
                .padding(.bottom, 170)

            // Selfie already taken shows in the corner, like BeReal.
            if let front {
                VStack {
                    HStack {
                        Image(uiImage: front)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 110, height: 150)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white, lineWidth: 2))
                            .padding(.leading, 20)
                            .padding(.top, 76)
                        Spacer()
                    }
                    Spacer()
                }
            }

            if flash {
                Color.white.ignoresSafeArea().transition(.opacity)
            }

            VStack {
                HStack {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.white)
                    Spacer()
                    Text(front == nil ? "1/2 · Selfie 🤳" : "2/2 · The poop 💩")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Spacer()
                    if front != nil {
                        Button("Retake") {
                            front = nil
                            camera.switchTo(.front)
                        }
                        .foregroundStyle(.white)
                    } else {
                        Text("Retake").hidden()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)

                Spacer()

                if let message = camera.errorMessage {
                    Text(message)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding()
                }

                Button(action: shoot) {
                    Circle()
                        .strokeBorder(.white, lineWidth: 6)
                        .frame(width: 82, height: 82)
                        .overlay(Circle().fill(.white).padding(12))
                }
                .disabled(camera.isCapturing || !camera.isReady)
                .opacity(camera.isReady ? 1 : 0.4)
                .padding(.bottom, 50)
            }
        }
        .statusBarHidden()
        .onAppear { camera.start(.front) }
        .onDisappear { camera.stop() }
    }

    private func shoot() {
        withAnimation(.easeOut(duration: 0.12)) { flash = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            withAnimation(.easeIn(duration: 0.2)) { flash = false }
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        camera.capture { image in
            guard let image else { return }
            if let front {
                onDone(DualPhoto(back: image.resizedForUpload(), front: front))
                dismiss()
            } else {
                front = image.resizedForUpload(maxDimension: 1000)
                camera.switchTo(.back)
            }
        }
    }
}

/// Runs the camera: one session, switching between front and back.
@MainActor
final class CameraController: NSObject, ObservableObject {
    let session = AVCaptureSession()
    @Published var isReady = false
    @Published var isCapturing = false
    @Published var errorMessage: String?

    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "poopmap.camera")
    private var currentInput: AVCaptureDeviceInput?
    private var completion: ((UIImage?) -> Void)?

    func start(_ position: AVCaptureDevice.Position) {
        Task {
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                errorMessage = "Camera is off for Poop Map. Turn it on in Settings → Poop Map → Camera."
                return
            }
            queue.async { [self] in
                session.beginConfiguration()
                session.sessionPreset = .photo
                if session.canAddOutput(output) { session.addOutput(output) }
                session.commitConfiguration()
                session.startRunning()
                Task { @MainActor in self.switchTo(position) }
            }
        }
    }

    func stop() {
        queue.async { [session] in session.stopRunning() }
    }

    func switchTo(_ position: AVCaptureDevice.Position) {
        isReady = false
        queue.async { [self] in
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
                  let input = try? AVCaptureDeviceInput(device: device) else {
                Task { @MainActor in self.errorMessage = "Couldn't open the \(position == .front ? "front" : "back") camera." }
                return
            }
            session.beginConfiguration()
            if let currentInput { session.removeInput(currentInput) }
            if session.canAddInput(input) { session.addInput(input) }
            session.commitConfiguration()
            // Save selfies the way you saw them in the preview.
            if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = position == .front
            }
            Task { @MainActor in
                self.currentInput = input
                self.isReady = true
            }
        }
    }

    func capture(_ done: @escaping (UIImage?) -> Void) {
        guard !isCapturing else { return }
        isCapturing = true
        completion = done
        output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
    }
}

extension CameraController: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput,
                                 didFinishProcessingPhoto photo: AVCapturePhoto,
                                 error: Error?) {
        let image = photo.fileDataRepresentation().flatMap(UIImage.init(data:))
        Task { @MainActor in
            self.isCapturing = false
            if image == nil { self.errorMessage = "Couldn't take that photo. Try again." }
            self.completion?(image)
            self.completion = nil
        }
    }
}

/// Live camera feed.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

/// Shows both halves: one big, one small in the corner. Tap the small one to swap.
struct DualPhotoView: View {
    let backURL: URL?
    let frontURL: URL?
    var height: CGFloat = 320
    var cornerRadius: CGFloat = 24

    @State private var swapped = false

    var body: some View {
        let big = swapped ? frontURL : backURL
        let small = swapped ? backURL : frontURL

        ZStack(alignment: .topLeading) {
            RemoteImage(url: big)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius))

            if let small {
                Button {
                    withAnimation(.spring(response: 0.3)) { swapped.toggle() }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    RemoteImage(url: small)
                        .frame(width: height * 0.3, height: height * 0.4)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white, lineWidth: 2))
                        .contentShape(RoundedRectangle(cornerRadius: 14))
                        .shadow(radius: 4)
                }
                .buttonStyle(.plain)
                .padding(12)
            }
        }
    }
}

/// A photo from a URL, filling its frame.
struct RemoteImage: View {
    let url: URL?

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            case .failure:
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary)
            default:
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary)
    }
}
