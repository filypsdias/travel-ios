import AVFoundation
import PhotosUI
import SwiftUI
import Vision

/// A photo of a garment, made ready on the phone before anything is sent.
enum ClothesPhoto {
    enum Problem: Error { case unreadable, face }

    static func ready(_ data: Data) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            guard let image = UIImage(data: data) else { throw Problem.unreadable }
            return try make(image)
        }.value
    }
    static func ready(_ image: UIImage) async throws -> Data {
        try await Task.detached(priority: .userInitiated) { try make(image) }.value
    }

    /// Drawn again smaller, so the place, time and everything else inside the file are gone. A photo that shows a face
    /// is refused, and so is one that couldn't be checked.
    private static func make(_ image: UIImage) throws -> Data {
        guard image.size.width > 0, image.size.height > 0 else { throw Problem.unreadable }
        let small = image.resized(maxSide: 1280)
        guard let cg = small.cgImage, let jpeg = small.jpegData(compressionQuality: 0.82) else { throw Problem.unreadable }
        let faces = VNDetectFaceRectanglesRequest()
        do { try VNImageRequestHandler(cgImage: cg, options: [:]).perform([faces]) } catch { throw Problem.unreadable }
        guard (faces.results ?? []).isEmpty else { throw Problem.face }
        return jpeg
    }
}

/// "Take a photo" and "Choose a photo", with what can go wrong: the camera is off for the app, or the photo shows a face.
struct ClothesPhotoButtons: View {
    /// There's a photo already, and these replace it.
    var replacing = false
    /// The photo, checked and ready to send.
    var picked: (Data) -> Void

    private enum Issue { case noCamera, face, unreadable }
    @State private var camera = false
    @State private var item: PhotosPickerItem?
    @State private var busy = false
    @State private var issue: Issue?

    var body: some View {
        VStack(spacing: 12) {
            if let issue { note(issue) }
            if busy {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Checking the photo on your phone…").font(Theme.small).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityElement(children: .combine)
            } else {
                if UIImagePickerController.isSourceTypeAvailable(.camera), issue != .noCamera {
                    Button(action: takePhoto) { Label("Take a photo", systemImage: "camera.fill").frame(maxWidth: .infinity) }
                        .accessibilityIdentifier("takeClothesPhoto")
                }
                PhotosPicker(selection: $item, matching: .images) {
                    Label(replacing ? "Choose a different photo" : "Choose a photo", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("chooseClothesPhoto")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .tint(Theme.blue)
        .onChange(of: item) { _, new in
            guard let new else { return }
            item = nil
            use {
                guard let data = try await new.loadTransferable(type: Data.self) else { throw ClothesPhoto.Problem.unreadable }
                return try await ClothesPhoto.ready(data)
            }
        }
        .fullScreenCover(isPresented: $camera) {
            CameraPicker(front: false, editing: false) { image in
                guard let image else { return }
                use { try await ClothesPhoto.ready(image) }
            }
            .ignoresSafeArea()
        }
    }

    private func takePhoto() {
        withAnimation { issue = nil }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted: withAnimation { issue = .noCamera }
        case .notDetermined:
            Task {
                if await AVCaptureDevice.requestAccess(for: .video) { camera = true } else { withAnimation { issue = .noCamera } }
            }
        default: camera = true
        }
    }

    private func use(_ make: @escaping () async throws -> Data) {
        withAnimation { issue = nil; busy = true }
        Task {
            do {
                let jpeg = try await make()
                busy = false
                picked(jpeg)
            } catch {
                withAnimation {
                    busy = false
                    issue = (error as? ClothesPhoto.Problem) == .face ? .face : .unreadable
                }
            }
        }
    }

    @ViewBuilder private func note(_ issue: Issue) -> some View {
        switch issue {
        case .noCamera:
            VStack(spacing: 12) {
                WardrobeNote(symbol: "camera.fill", color: Theme.muted, title: "The camera is off for Tripola", text: "Turn it on in Settings, or choose a photo you already have.")
                Button("Open iPhone Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .accessibilityIdentifier("openCameraSettings")
            }
        case .face:
            WardrobeNote(symbol: "eye.slash.fill", color: Theme.orange, title: "This photo wasn't sent", text: "It seems to show a face. Take another one of the garment alone.")
        case .unreadable:
            WardrobeNote(symbol: "exclamationmark.triangle.fill", color: Theme.orange, title: "The photo couldn't be read", text: "That photo couldn't be read. Choose another one.")
        }
    }
}

/// A symbol, a title and a line under it: something to know before going on.
struct WardrobeNote: View {
    var symbol: String
    var color: Color = Theme.blue
    var title: LocalizedStringKey
    var text: LocalizedStringKey
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(color).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.body.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(text).font(Theme.small).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .padding(14)
        .background(color.opacity(0.1), in: .rect(cornerRadius: Theme.rMd, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
