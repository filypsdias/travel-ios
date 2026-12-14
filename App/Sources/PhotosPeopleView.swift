import SwiftUI
import PhotosUI
import TravelKit

// MARK: - Photos

struct PhotosView: View {
    @Environment(TripModel.self) private var model
    @State private var picks: [PhotosPickerItem] = []
    @State private var uploading = 0
    @State private var viewing: Photo?
    @Namespace private var photoNS

    var body: some View {
        let photos = model.full?.photos ?? []
        ScrollView {
            if photos.isEmpty && uploading == 0 {
                EmptyState(symbol: "photo.on.rectangle.angled", title: "No photos yet", text: "Add photos from your library. Everyone on the trip sees them.")
            }
            if uploading > 0 {
                Label("Uploading \(uploading) photo\(uploading == 1 ? "" : "s")…", systemImage: "icloud.and.arrow.up")
                    .font(.system(size: 14, weight: .medium)).padding(.horizontal, 14).padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule).padding(.top, 8)
                    .symbolEffect(.pulse)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 3)], spacing: 3) {
                ForEach(photos) { p in
                    Button { viewing = p } label: {
                        Color.clear.aspectRatio(1, contentMode: .fit)
                            .overlay(RemoteImage(path: p.urls?.thumb, service: model.service))
                            .clipped()
                    }
                    .buttonStyle(.press)
                    .matchedTransitionSource(id: p.id, in: photoNS)
                }
            }
            .padding(.horizontal, 3)
        }
        .screenBackground()
        .navigationTitle("Photos")
        .toolbar {
            if model.canEdit {
                PhotosPicker(selection: $picks, maxSelectionCount: 30, matching: .images) { Image(systemName: "plus") }
            }
        }
        .onChange(of: picks) { _, items in
            guard !items.isEmpty else { return }
            picks = []
            Task { await upload(items) }
        }
        .fullScreenCover(item: $viewing) { p in
            PhotoViewer(photo: p).environment(model).navigationTransition(.zoom(sourceID: p.id, in: photoNS))
        }
    }

    /// Sends the original, then the display and thumbnail sizes made on the phone (the server doesn't resize).
    func upload(_ items: [PhotosPickerItem]) async {
        uploading = items.count
        for item in items {
            defer { uploading -= 1 }
            guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { continue }
            let original = image.jpegData(compressionQuality: 0.9) ?? data
            let ok = await model.run {
                let photo = try await model.service.uploadPhoto(trip: model.id, data: original, name: "IMG_\(Int(Date().timeIntervalSince1970)).jpg", takenAt: nil)
                if let d = image.resized(maxSide: 1600).jpegData(compressionQuality: 0.82) { try await model.service.putPhotoVariant(photo.id, variant: "display", jpeg: d) }
                if let t = image.resized(maxSide: 480).jpegData(compressionQuality: 0.75) { try await model.service.putPhotoVariant(photo.id, variant: "thumb", jpeg: t) }
            }
            if !ok { break }
        }
        await model.load()
    }
}

extension UIImage {
    func resized(maxSide: CGFloat) -> UIImage {
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}

struct PhotoViewer: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var photo: Photo
    @State private var scale: CGFloat = 1
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            RemoteImage(path: photo.urls?.display ?? photo.urls?.thumb, service: model.service, contentMode: .fit)
                .scaleEffect(scale)
                .gesture(MagnifyGesture().onChanged { scale = max(1, $0.magnification) }.onEnded { _ in withAnimation(Theme.spring) { scale = 1 } })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") } }
                    if model.canEdit {
                        ToolbarItem(placement: .primaryAction) { Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") } }
                    }
                }
                .toolbarBackground(.hidden, for: .navigationBar)
                .confirmationDialog("Delete this photo for everyone?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        Task { if await model.run({ try await model.service.deletePhoto(photo.id) }) { await model.load(); dismiss() } }
                    }
                }
        }
    }
}
