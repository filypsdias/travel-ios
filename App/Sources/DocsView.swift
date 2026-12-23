import SwiftUI
import PhotosUI
import QuickLook
import UniformTypeIdentifiers
import TravelKit

/// Boarding passes (codes redrawn on the phone) and each traveller's documents with their files.
struct DocsView: View {
    @Environment(TripModel.self) private var model
    @Namespace private var passNS
    @State private var openPass: Pass?
    @State private var editDoc: DocEdit?
    @State private var addTraveller = false
    @State private var newName = ""

    var body: some View {
        if let full = model.full {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    passes(full.passes ?? [])
                    ForEach(full.travellers) { t in travellerSection(t) }
                    if !IdentityDocs.on {
                        Text("Please don't add passports, visas, driving licences or other identity documents: Tripola doesn't keep them.")
                            .font(Theme.small).foregroundStyle(Theme.muted)
                            .accessibilityIdentifier("noIdentityDocs")
                    }
                    if model.canEdit {
                        Button { addTraveller = true } label: {
                            Label("Add a traveller", systemImage: "person.badge.plus").frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .screenBackground()
            .navigationTitle("Documents")
            .refreshable { await model.load() }
            .fullScreenCover(item: $openPass) { pass in
                PassView(pass: pass)
                    .environment(model)
                    .navigationTransition(.zoom(sourceID: pass.id, in: passNS))
            }
            .sheet(item: $editDoc) { e in DocForm(edit: e).environment(model) }
            .alert("Add a traveller", isPresented: $addTraveller) {
                TextField("Name", text: $newName)
                Button("Add") { let n = newName; newName = ""; Task { await model.setTravellers { try await model.service.addTraveller(trip: model.id, name: n, isSelf: false) } } }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    @ViewBuilder
    func passes(_ passes: [Pass]) -> some View {
        if !passes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Boarding passes")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(passes) { p in
                            Button { openPass = p } label: { PassCard(pass: p) }
                                .buttonStyle(.press)
                                .matchedTransitionSource(id: p.id, in: passNS) { $0.clipShape(.rect(cornerRadius: Theme.rLg)) }
                                .accessibilityIdentifier("pass-\(p.id)")
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollClipDisabled()
            }
        }
    }

    func travellerSection(_ t: Traveller) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Avatars(names: [t.name])
                Text(t.name).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                if model.canEdit {
                    Menu {
                        ForEach(DocKind.offered, id: \.self) { k in
                            Button(k.label, systemImage: k.symbol) { editDoc = DocEdit(traveller: t.id, doc: nil, kind: k) }
                        }
                    } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                }
            }
            if t.documents.isEmpty {
                Text("No documents yet").font(Theme.small).foregroundStyle(Theme.muted).card()
            }
            ForEach(t.documents) { d in
                DocRow(doc: d) { editDoc = DocEdit(traveller: t.id, doc: d, kind: d.kind) }
            }
        }
    }
}

struct DocEdit: Identifiable { var id = UUID(); var traveller: Int; var doc: TravelKit.Document?; var kind: DocKind }

struct DocRow: View {
    @Environment(TripModel.self) private var model
    var doc: TravelKit.Document
    var edit: () -> Void
    @State private var preview: URL?
    @State private var importing = false
    @State private var photo: PhotosPickerItem?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: edit) {
                HStack(spacing: 14) {
                    Image(systemName: doc.kind.symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.blue)
                        .frame(width: 40, height: 40).background(Theme.soft, in: .rect(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(doc.title).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                        Text([doc.status.label, doc.expires.map { String(localized: "Expires \(Fmt.short($0)) \(String($0.prefix(4)))") }].compactMap { $0 }.joined(separator: " · "))
                            .font(Theme.small).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Badge(verbatim: doc.status.label, color: doc.status == .have ? Theme.green : doc.status == .applied ? Theme.blue : Theme.orange)
                }
            }
            .buttonStyle(.plain)
            ForEach(doc.warnings ?? [], id: \.text) { w in
                Label(w.text, systemImage: w.level == "bad" ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(w.level == "bad" ? Theme.red : Theme.orange)
            }
            HStack(spacing: 10) {
                if let f = doc.file {
                    Button { Task { await open(f) } } label: {
                        Label("\(f.name) · \(Fmt.fileSize(f.size))", systemImage: "doc.viewfinder").lineLimit(1)
                    }
                    .font(.system(size: 13, weight: .medium))
                    .buttonStyle(.glass)
                }
                Spacer()
                if busy { ProgressView() }
                if model.canEdit {
                    Menu {
                        Button("Choose a file", systemImage: "folder") { importing = true }
                        PhotosPicker(selection: $photo, matching: .images) { Label("Choose a photo", systemImage: "photo") }
                        if doc.file != nil {
                            Button("Remove file", systemImage: "trash", role: .destructive) {
                                Task { await model.setTravellers { try await model.service.removeDocumentFile(doc.id) } }
                            }
                        }
                    } label: {
                        Label(doc.file == nil ? "Attach" : "Replace", systemImage: "paperclip").font(.system(size: 13, weight: .medium))
                    }
                }
            }
        }
        .card(radius: Theme.rLg)
        .quickLookPreview($preview)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
            guard case .success(let url) = result else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { return }
            let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/pdf"
            Task { await upload(data, name: url.lastPathComponent, type: type) }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.85) ?? data
                    await upload(jpeg, name: "\(doc.title).jpg", type: "image/jpeg")
                }
                photo = nil
            }
        }
    }

    func upload(_ data: Data, name: String, type: String) async {
        busy = true; defer { busy = false }
        guard data.count <= 15_000_000 else { model.error = String(localized: "That file is bigger than 15 MB."); return }
        await model.setTravellers { try await model.service.setDocumentFile(doc.id, data: data, name: name, type: type) }
    }

    func open(_ f: DocFile) async {
        busy = true; defer { busy = false }
        do {
            let data = try await model.service.file(f.url)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("doc-\(doc.id)-\(f.name)")
            try data.write(to: url, options: .completeFileProtection)
            preview = url
        } catch { model.error = error.localizedDescription }
    }
}

struct DocForm: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var edit: DocEdit
    @State private var kind: DocKind = .insurance
    @State private var label = ""
    @State private var status: DocStatus = .todo
    @State private var hasExpiry = false
    @State private var expires = Date()
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $kind) { ForEach(DocKind.offered, id: \.self) { Label($0.label, systemImage: $0.symbol).tag($0) } }
                Section {
                    TextField("Name (optional), e.g. Car rental receipt", text: $label)
                } footer: {
                    if !IdentityDocs.on { Text("Please don't add passports, visas, driving licences or other identity documents: Tripola doesn't keep them.") }
                }
                Picker("Status", selection: $status) { ForEach(DocStatus.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                Toggle("Has an expiry date", isOn: $hasExpiry.animation())
                if hasExpiry { DatePicker("Expires", selection: $expires, displayedComponents: .date).id("expires-\(Fmt.ymd(expires))").environment(\.timeZone, Fmt.tz) }
                TextField("Notes", text: $notes, axis: .vertical)
                if edit.doc != nil {
                    Button("Delete document", role: .destructive) {
                        Task { if await model.setTravellers({ try await model.service.deleteDocument(edit.doc!.id) }) { dismiss() } }
                    }
                }
            }
            .navigationTitle(edit.doc == nil ? "New document" : "Edit document")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } } }
            }
            .onAppear {
                kind = edit.kind
                if let d = edit.doc {
                    label = d.label ?? ""; status = d.status; notes = d.notes ?? ""
                    if let e = Fmt.date(d.expires) { hasExpiry = true; expires = e }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    func save() async {
        let body: Fields = ["kind": .string(kind.rawValue), "label": .text(label), "status": .string(status.rawValue),
                          "expires": hasExpiry ? .string(Fmt.ymd(expires)) : .null, "notes": .text(notes)]
        let ok = await model.setTravellers {
            if let d = edit.doc { try await model.service.updateDocument(d.id, body) } else { try await model.service.addDocument(traveller: edit.traveller, body) }
        }
        if ok { dismiss() }
    }
}

// MARK: - Boarding passes

struct PassCard: View {
    var pass: Pass
    var color: Color { Color(hexString: pass.color) ?? Theme.blue }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(pass.carrier ?? pass.title ?? String(localized: "Pass")).font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(pass.number ?? "").font(.system(size: 14, weight: .semibold, design: .monospaced))
            }
            HStack(alignment: .center) {
                VStack(alignment: .leading) {
                    Text(pass.fromCode ?? "—").font(.system(size: 30, weight: .bold))
                    Text(pass.fromName ?? "").font(.system(size: 11)).lineLimit(1)
                }
                Spacer()
                Image(systemName: "airplane").font(.system(size: 18, weight: .semibold))
                Spacer()
                VStack(alignment: .trailing) {
                    Text(pass.toCode ?? "—").font(.system(size: 30, weight: .bold))
                    Text(pass.toName ?? "").font(.system(size: 11)).lineLimit(1)
                }
            }
            HStack {
                field("Passenger", pass.passenger ?? pass.traveller ?? "")
                Spacer()
                field("Date", Fmt.short(pass.date))
                Spacer()
                field("Seat", pass.seat ?? "—")
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(width: 300)
        .background(
            LinearGradient(colors: [color, color.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: .rect(cornerRadius: Theme.rLg)
        )
        .shadow(color: color.opacity(0.35), radius: 14, y: 8)
    }

    func field(_ l: LocalizedStringKey, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l).textCase(.uppercase).font(.system(size: 9, weight: .semibold)).opacity(0.75)
            Text(v).font(.system(size: 14, weight: .semibold)).lineLimit(1)
        }
    }
}

/// Full-screen pass that zooms out of its card. Turns the screen brightness up while showing the code.
struct PassView: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var pass: Pass
    @State private var code: UIImage?
    @State private var brightness: CGFloat?
    @State private var confirmDelete = false

    var color: Color { Color(hexString: pass.color) ?? Theme.blue }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    PassCard(pass: pass).frame(maxWidth: .infinity)
                    VStack(spacing: 18) {
                        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 14) {
                            GridRow { info("Boarding", pass.boarding); info("Gate", pass.gate); info("Terminal", pass.terminal) }
                            GridRow { info("Zone", pass.zone); info("Seat", pass.seat); info("Booking", pass.confirmation) }
                        }
                        ForEach(pass.fields ?? [], id: \.label) { f in
                            HStack { Text(f.label).foregroundStyle(Theme.muted); Spacer(); Text(f.value).foregroundStyle(Theme.ink) }.font(Theme.small)
                        }
                        Group {
                            if let code {
                                Image(uiImage: code).interpolation(.none).resizable().scaledToFit()
                                    .frame(maxWidth: pass.barcodeFormat == .pdf417 || pass.barcodeFormat == .code128 ? .infinity : 230)
                            } else if let img = pass.image {
                                RemoteImage(path: img, service: model.service, contentMode: .fit).frame(height: 230)
                            } else {
                                Label("No code on this pass", systemImage: "qrcode").foregroundStyle(Theme.muted)
                            }
                        }
                        .padding(16)
                        .background(.white, in: .rect(cornerRadius: Theme.rMd))
                        .accessibilityIdentifier("passCode")
                        if let alt = pass.barcodeAlt { Text(alt).font(.system(size: 13, design: .monospaced)).foregroundStyle(Theme.muted) }
                    }
                    .padding(20)
                    .frame(width: 300)
                    .background(.white, in: UnevenRoundedRectangle(bottomLeadingRadius: Theme.rLg, bottomTrailingRadius: Theme.rLg))
                    .overlay(alignment: .top) {
                        Line().stroke(Theme.line, style: StrokeStyle(lineWidth: 2, dash: [6, 6])).frame(height: 1)
                    }
                    .offset(y: -8)
                    .zIndex(-1)
                }
                .padding(.top, 12)
                .padding(.bottom, 40)
            }
            .background(color.opacity(0.12).ignoresSafeArea())
            .navigationTitle(pass.traveller ?? String(localized: "Boarding pass"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityIdentifier("closePass") }
                if model.canEdit {
                    ToolbarItem(placement: .primaryAction) {
                        Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                    }
                }
            }
            .confirmationDialog("Delete this pass?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    Task {
                        if await model.run({ let p = try await model.service.deletePass(pass.id); model.full?.passes = p }) { dismiss() }
                    }
                }
            }
        }
        .onAppear {
            code = CodeImage.make(pass.barcode, format: pass.barcodeFormat)
            if code != nil, let screen = currentScreen { brightness = screen.brightness; screen.brightness = 1 }
        }
        .onDisappear { if let brightness, let screen = currentScreen { screen.brightness = brightness } }
    }

    var currentScreen: UIScreen? { (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen }

    @ViewBuilder
    func info(_ l: LocalizedStringKey, _ v: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l).textCase(.uppercase).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted)
            Text(v?.isEmpty == false ? v! : "—").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
        }
    }
}

struct Line: Shape {
    func path(in rect: CGRect) -> Path { Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: rect.width, y: 0)) } }
}
