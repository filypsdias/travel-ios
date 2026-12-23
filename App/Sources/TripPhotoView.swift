import SwiftUI
import TravelKit

/// The owner changes the photo at the top of the trip, like the website's HeaderPicker: the automatic one, a landscape
/// photo from Wikimedia Commons (of the trip's place, or of what they search) or one of the family's own photos.
/// Tapping a photo saves it and closes the sheet.
struct TripPhotoView: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var options: [HeaderOption] = []
    @State private var loading = true
    @State private var failed: String?
    @State private var saving: String?
    /// What the list on screen answers; nil for the trip's own place.
    @State private var searched: String?
    /// The search running now. A newer one takes its place.
    @State private var finding: Task<Void, Never>?

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    search
                    automatic
                    commons
                    ownPhotos
                }
                .padding(20)
            }
            .screenBackground()
            .navigationTitle("Trip photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.accessibilityIdentifier("closeHeader") }
            }
            .overlay(alignment: .top) { ErrorBanner(message: Binding(get: { model.error }, set: { model.error = $0 })) }
            .disabled(saving != nil)
            .onAppear { if finding == nil { find(nil) } }
            .onDisappear { finding?.cancel() }
        }
    }

    var trip: Trip? { model.trip }

    var search: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
            TextField("Search Wikimedia Commons", text: $query)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { find(query) }
                .accessibilityIdentifier("headerSearch")
            if loading { ProgressView().controlSize(.small) }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(.white, in: .rect(cornerRadius: Theme.rMd))
        .overlay(RoundedRectangle(cornerRadius: Theme.rMd).stroke(Theme.line))
    }

    var automatic: some View {
        Button { pick(key: "auto") { await model.setCover() } } label: {
            HStack(spacing: 14) {
                Image(systemName: "wand.and.stars").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.blue)
                    .frame(width: 40, height: 40).background(Theme.soft, in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Automatic").font(Theme.title).foregroundStyle(Theme.ink)
                    Text("A landmark photo picked from the trip's name").font(Theme.small).foregroundStyle(Theme.muted)
                }
                Spacer()
                mark(on: trip?.headerIsAutomatic == true, busy: saving == "auto")
            }
            .card(radius: Theme.rLg)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("headerAuto")
        .accessibilityValue(trip?.headerIsAutomatic == true ? "Selected" : "")
    }

    @ViewBuilder
    var commons: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("From Wikimedia Commons").font(Theme.title).foregroundStyle(Theme.ink)
            if let failed {
                VStack(alignment: .leading, spacing: 10) {
                    Text(failed).font(Theme.small).foregroundStyle(Theme.muted)
                    Button("Try again") { find(searched) }
                        .buttonStyle(.bordered).controlSize(.large)
                        .accessibilityIdentifier("headerRetry")
                }
            } else if options.isEmpty && !loading {
                Text(searched != nil ? "No landscape photos for “\(searched ?? "")”. Try a landmark or a neighbourhood." : "No photos found for this trip yet. Search for a place.")
                    .font(Theme.small).foregroundStyle(Theme.muted)
            } else if options.isEmpty {
                LazyVGrid(columns: columns, spacing: 14) { ForEach(0..<4, id: \.self) { _ in tile(path: nil, on: false, busy: false) } }
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    ForEach(options) { o in
                        let on = trip?.headerMode == "picked" && trip?.headerCredit?.file == o.file
                        Button { pick(key: o.file) { await model.setCover(file: o.file) } } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                tile(path: o.preview, on: on, busy: saving == o.file)
                                Text(o.title ?? o.file).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                                Text([o.artist, o.license].compactMap { $0 }.joined(separator: " · "))
                                    .font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(2)
                            }
                        }
                        .buttonStyle(.press)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("headerOption")
                    }
                }
            }
            Text("Free photos, credited under the trip's title.").font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
    }

    @ViewBuilder
    var ownPhotos: some View {
        let photos = model.full?.photos ?? []
        VStack(alignment: .leading, spacing: 12) {
            Text("Your photos").font(Theme.title).foregroundStyle(Theme.ink)
            if photos.isEmpty {
                Text("Photos you add to the trip show up here.").font(Theme.small).foregroundStyle(Theme.muted)
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(photos) { p in
                        let on = trip?.headerMode == "photo" && trip?.coverPhotoId == p.id
                        Button { pick(key: "photo-\(p.id)") { await model.setCover(photo: p.id) } } label: {
                            tile(path: p.urls?.display ?? p.urls?.thumb, on: on, busy: saving == "photo-\(p.id)")
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel(p.caption?.isEmpty == false ? p.caption! : String(localized: "Photo"))
                        .accessibilityIdentifier("headerPhoto")
                    }
                }
            }
        }
    }

    func tile(path: String?, on: Bool, busy: Bool) -> some View {
        Color.clear
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay { RemoteImage(path: path, service: model.service) }
            .clipShape(.rect(cornerRadius: Theme.rMd))
            .overlay(RoundedRectangle(cornerRadius: Theme.rMd).stroke(on ? Theme.blue : .clear, lineWidth: 3))
            .overlay(alignment: .topTrailing) { mark(on: on, busy: busy).padding(8) }
    }

    @ViewBuilder
    func mark(on: Bool, busy: Bool) -> some View {
        if busy {
            ProgressView().controlSize(.small).frame(width: 24, height: 24).background(.white, in: .circle)
        } else if on {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).symbolRenderingMode(.palette)
                .foregroundStyle(.white, Theme.blue)
                .accessibilityLabel("Selected")
        }
    }

    /// Photos for what was typed, or (nil, or nothing typed) for the trip's place.
    func find(_ typed: String?) {
        let q = typed?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        finding?.cancel()
        loading = true; failed = nil
        searched = q.isEmpty ? nil : q
        finding = Task {
            do {
                let r = try await model.headerOptions(q)
                guard !Task.isCancelled else { return }
                withAnimation(Theme.spring) { options = r.options }
                // The place it looked for, unless they already started typing.
                if q.isEmpty, query.isEmpty { query = r.query }
            } catch {
                guard !Task.isCancelled else { return }
                failed = (error as? APIError)?.reason == "photos_busy" ? String(localized: "Photo search is busy right now. Try again in a moment.")
                    : String(localized: "Couldn't search Wikimedia Commons: \(error.localizedDescription)")
            }
            loading = false
        }
    }

    /// Saves the choice, closes the sheet, and the trip's front page shows the new photo.
    func pick(key: String, _ save: @escaping () async -> Bool) {
        guard saving == nil else { return }
        saving = key
        Task {
            let ok = await save()
            saving = nil
            if ok { dismiss() }
        }
    }
}

/// "Photo: Jane Doe · CC BY-SA 4.0 · Wikimedia Commons" under the trip's title, linking to the photo's page.
struct PhotoCredit: View {
    var credit: HeaderCredit
    var body: some View {
        let text = Text(credit.line).font(.system(size: 12)).foregroundStyle(Theme.muted)
        Group {
            if let page = credit.page, let url = URL(string: page), url.scheme == "https" {
                Link(destination: url) { text.underline(color: Theme.muted.opacity(0.4)) }
            } else { text }
        }
        .lineLimit(2).multilineTextAlignment(.center)
        .accessibilityIdentifier("headerCredit")
    }
}
