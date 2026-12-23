import SwiftUI
import PhotosUI
import AVFoundation
import TravelKit

// The profile (server src/profile.mjs): the picture, name and travel numbers, About you, the account, and Sign out.
// The picture is a photo (cropped here to a 512 px square JPEG; the server strips its metadata), one of 18 drawn
// avatars on a colour (DiceBear "notionists", CC0, in the asset catalog as avatar-a01…a18), or initials.

/// Photos already loaded, by address, so lists don't flicker.
@MainActor enum PictureCache {
    static var images: [String: UIImage] = [:]
}

/// A person's picture in a circle: their photo, avatar or initials on their colour.
struct PersonAvatar: View {
    var picture: Picture?
    var name: String
    var size: CGFloat = 40
    var ring = false
    @Environment(AppModel.self) private var app
    @State private var image: UIImage?

    var body: some View {
        content
            .frame(width: size, height: size)
            .clipShape(.circle)
            .overlay { if ring { Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2) } }
            .task(id: picture?.url) { await load() }
            .accessibilityHidden(true)
    }

    @ViewBuilder var content: some View {
        if picture?.kind == "photo", let image {
            Image(uiImage: image).resizable().scaledToFill()
        } else if picture?.kind == "avatar", let a = picture?.avatar {
            ZStack {
                Color(hexString: picture?.bg) ?? Theme.soft
                Image("avatar-\(a)").resizable().scaledToFit()
            }
        } else {
            ZStack {
                Color(hexString: picture?.color) ?? Theme.blue
                Text(verbatim: picture?.initials ?? Picture.initials(name))
                    .font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(.white)
                    .minimumScaleFactor(0.5).lineLimit(1)
            }
        }
    }

    func load() async {
        guard picture?.kind == "photo", let url = picture?.url else { image = nil; return }
        if let hit = PictureCache.images[url] { image = hit; return }
        guard let data = try? await app.service?.file(url), let ui = UIImage(data: data) else { return }
        PictureCache.images[url] = ui
        image = ui
    }
}

/// Overlapping pictures of the people on a trip.
struct PeopleAvatars: View {
    var people: [Person]
    var size: CGFloat = 36
    var body: some View {
        HStack(spacing: -size * 0.28) {
            ForEach(people.prefix(4)) { p in PersonAvatar(picture: p.picture, name: p.name, size: size, ring: true) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(people.map(\.name).joined(separator: ", "))
    }
}

/// Square, centred and at most `side` pixels: what the server wants for a profile photo.
func squareJPEG(_ image: UIImage, side: CGFloat = 512) -> Data? {
    let w = image.size.width, h = image.size.height
    guard w > 0, h > 0 else { return nil }
    let s = min(side, min(w, h) * image.scale)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let out = UIGraphicsImageRenderer(size: CGSize(width: s, height: s), format: format).image { _ in
        let k = s / min(w, h)
        image.draw(in: CGRect(x: (s - w * k) / 2, y: (s - h * k) / 2, width: w * k, height: h * k))
    }
    return out.jpegData(compressionQuality: 0.86)
}

/// The server's short refusal codes, in the app's language.
func profileError(_ error: Error) -> String {
    switch (error as? APIError)?.reason {
    case "name_required": String(localized: "Enter your name.")
    case "bad_airport": String(localized: "We don't know that airport code. Use three letters, like BSB.")
    case "bad_currency": String(localized: "Pick a currency from the list.")
    case "bad_birthday": String(localized: "Pick both a day and a month, or neither.")
    case "bad_avatar": String(localized: "Pick one of the avatars and a colour.")
    default: error.localizedDescription
    }
}

struct ProfileView: View {
    var service: any TravelService
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var info: ProfileInfo?
    @State private var error: String?
    @State private var editing = false
    @State private var choosing = false
    /// The picture was just removed: say so under the initials that replaced it.
    @State private var removed = false

    var user: User? { info?.user }

    var body: some View {
        NavigationStack {
            List {
                Section { header }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                if let error {
                    Label(error, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red)
                }
                Section("About you") {
                    row("house.fill", Theme.blue, "Home city", user?.homeCity)
                    row("airplane", Theme.orange, "Home airport", user?.homeAirport.map { code in [code, user?.homeAirportCity].compactMap { $0 }.joined(separator: " · ") })
                    row("banknote.fill", Theme.green, "Currency", user?.currency.map(Self.currencyShort))
                    row("gift.fill", Color(hex: 0xFF375F), "Birthday", Self.birthdayText(user?.birthday))
                }
                Section("Account") {
                    row("envelope.fill", Theme.blue, "Email", user?.email)
                    row("key.fill", Color(hex: 0x111111), "Signed in with", signedInWith)
                    // Same in-app picker as Account → App language: applies at once and is saved on the account.
                    NavigationLink { LanguageSettingsView() } label: {
                        row("globe", Color(hex: 0x5E5CE6), "Language", languageName)
                    }
                    .accessibilityIdentifier("profileLanguage")
                }
                Section {
                    Button(role: .destructive) { dismiss(); Task { await app.signOut() } } label: {
                        Text(service.isDemo ? "Leave the demo" : "Sign out").fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("profileSignOut")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("Trips", systemImage: "chevron.left").labelStyle(.titleAndIcon) }
                        .accessibilityIdentifier("closeProfile")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { editing = true }.disabled(info == nil).accessibilityIdentifier("profileEdit")
                }
            }
            .sheet(isPresented: $editing) {
                if let info { EditProfileView(service: service, info: info) { saved($0) } }
            }
            .sheet(isPresented: $choosing) {
                if let info { PictureSheet(service: service, info: info) { saved($0) } }
            }
            .task { await load() }
            .refreshable { await load() }
        }
        .accessibilityIdentifier("profile")
    }

    var header: some View {
        VStack(spacing: 6) {
            Button { choosing = true } label: {
                PersonAvatar(picture: user?.picture, name: user?.name ?? app.userName, size: 104)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 32, height: 32).background(Theme.blue, in: .circle)
                            .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    }
            }
            .buttonStyle(.press)
            .disabled(info == nil)
            .accessibilityLabel("Change picture")
            .accessibilityIdentifier("profilePicture")
            .padding(.bottom, 4)
            Text(verbatim: user?.name ?? app.userName).font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
            Button("Change picture") { choosing = true }
                .font(.system(size: 15, weight: .semibold))
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
                .disabled(info == nil)
                .accessibilityIdentifier("profileChangePicture")
            if removed {
                Label("Picture removed. Your initials are visible.", systemImage: "checkmark.circle")
                    .font(Theme.small).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("pictureRemoved")
            }
            if let line = subtitle {
                Text(verbatim: line).font(.system(size: 14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            }
            HStack(spacing: 0) {
                stat(info?.stats.trips, "Trips")
                Divider().frame(height: 34)
                stat(info?.stats.countries, "Countries")
                Divider().frame(height: 34)
                stat(info?.stats.daysAway, "Days away")
            }
            .padding(.vertical, 12)
            .background(.background, in: .rect(cornerRadius: Theme.rMd))
            .padding(.top, 12)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("profileStats")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    var subtitle: String? {
        let since = Fmt.instant(user?.createdAt).map { String(localized: "Member since \($0.formatted(.dateTime.month(.abbreviated).year()))") }
        let parts = [user?.homeCity, since].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var signedInWith: String {
        let p = [user?.apple == true ? "Apple" : nil, user?.google == true ? "Google" : nil].compactMap { $0 }
        return p.isEmpty ? String(localized: "Email and password") : p.joined(separator: ", ")
    }

    func stat(_ n: Int?, _ label: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: n.map { $0.formatted() } ?? "–").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    func row(_ symbol: String, _ tint: Color, _ title: LocalizedStringKey, _ value: String?, chevron: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 30, height: 30).background(tint, in: .rect(cornerRadius: 8))
            Text(title).foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            Text(verbatim: value ?? String(localized: "Not set")).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
            if chevron { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted.opacity(0.5)) }
        }
        .accessibilityElement(children: .combine)
    }

    static func currencyShort(_ code: String) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = code
        let symbol = f.currencySymbol ?? code
        return symbol == code ? code : "\(code) · \(symbol)"
    }

    static func birthdayText(_ s: String?) -> String? {
        guard let b = Birthday.parts(s), let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2000, month: b.month, day: b.day)) else { return nil }
        return date.formatted(.dateTime.day().month(.wide))
    }

    var languageName: String {
        app.chosenLanguage.flatMap { c in AppLanguage.all.first { $0.code == c }?.name } ?? String(localized: "Automatic")
    }

    func load() async {
        do { saved(try await service.profile()); error = nil }
        catch { withAnimation { self.error = error.localizedDescription } }
    }

    func saved(_ p: ProfileInfo) {
        if let was = info?.user.picture?.kind { removed = was != "initials" && p.user.picture?.kind == "initials" }
        info = p
        app.userName = p.user.name
        app.userPicture = p.user.picture
        UserDefaults.standard.set(p.user.name, forKey: "userName")
    }
}

/// Profile picture: take a photo, choose one, pick an avatar, initials, or remove it.
struct PictureSheet: View {
    var service: any TravelService
    var info: ProfileInfo
    var done: (ProfileInfo) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var item: PhotosPickerItem?
    @State private var camera = false
    @State private var avatars = false
    @State private var busy = false
    @State private var error: String?
    @State private var cameraDenied = false
    @State private var confirmingInitials = false
    @Environment(\.openURL) private var openURL

    /// UI tests (-cameraDenied): the simulator has no camera to refuse.
    static var testDenied: Bool { ProcessInfo.processInfo.arguments.contains("-cameraDenied") }
    var kind: String { info.user.picture?.kind ?? "initials" }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack { Spacer(); PersonAvatar(picture: info.user.picture, name: info.user.name, size: 84); Spacer() }
                        .listRowBackground(Color.clear)
                } footer: {
                    Text("People on your trips see your picture. Photos are cropped to a circle and made smaller before they're saved.")
                }
                if cameraDenied {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Camera unavailable", systemImage: "exclamationmark.circle.fill")
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.red)
                            Text("To take a photo, allow camera access in iPhone Settings. Your picture hasn't changed.")
                                .font(Theme.small).foregroundStyle(Theme.ink)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("cameraDenied")
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        .accessibilityIdentifier("cameraSettings")
                    }
                }
                Section {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) || Self.testDenied {
                        Button { Task { await takePhoto() } } label: { option("camera.fill", Theme.blue, "Take photo") }
                            .accessibilityIdentifier("pictureCamera")
                    }
                    PhotosPicker(selection: $item, matching: .images) { option("photo.on.rectangle", Color(hex: 0x30B158), "Choose from library") }
                        .accessibilityIdentifier("pictureLibrary")
                    Button { avatars = true } label: {
                        option("face.smiling", Color(hex: 0xFF9F0A), "Pick an avatar", detail: String(localized: "\(Picture.avatars.count) avatars"))
                    }
                    .accessibilityIdentifier("pictureAvatar")
                    Button { confirmingInitials = true } label: {
                        option("textformat", Color(hex: 0x8E8E93), kind == "initials" ? "Use my initials" : "Remove and use initials")
                    }
                    .disabled(kind == "initials")
                    .accessibilityIdentifier("pictureInitials")
                }
                if busy || error != nil {
                    Section {
                        if busy { HStack { ProgressView(); Text("Saving…").foregroundStyle(Theme.muted) } }
                        if let error { Label(error, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red) }
                    }
                }
            }
            .disabled(busy)
            .navigationDestination(isPresented: $confirmingInitials) { initialsPreview }
            .navigationTitle("Profile picture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("pictureCancel") }
            }
            .onChange(of: item) { _, picked in
                guard let picked else { return }
                Task {
                    let data = try? await picked.loadTransferable(type: Data.self)
                    await upload(data.flatMap(UIImage.init(data:)))
                    item = nil
                }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraPicker { image in Task { await upload(image) } }.ignoresSafeArea()
            }
            .sheet(isPresented: $avatars) {
                AvatarPicker(service: service, info: info) { p in done(p); dismiss() }
            }
        }
        .presentationDetents([.large])
        .accessibilityIdentifier("photoSheet")
    }

    /// What removing the picture leaves, before it happens.
    var initialsPreview: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    Text("Use initials instead?").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)
                    Text("People on your trips will see this.").font(Theme.small).foregroundStyle(Theme.muted)
                    PersonAvatar(picture: Picture(kind: "initials", initials: Picture.initials(info.user.name), color: info.user.picture?.color), name: info.user.name, size: 104)
                        .padding(.vertical, 8)
                    Text("Your current picture will be removed.").font(Theme.small).foregroundStyle(Theme.ink)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                Button(role: .destructive) { Task { await run { try await service.useInitials() } } } label: {
                    Text("Remove and use initials").frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("pictureRemove")
                Button { confirmingInitials = false } label: { Text("Cancel").fontWeight(.semibold).frame(maxWidth: .infinity) }
                    .accessibilityIdentifier("initialsCancel")
            }
            if busy || error != nil {
                Section {
                    if busy { HStack { ProgressView(); Text("Saving…").foregroundStyle(Theme.muted) } }
                    if let error { Label(error, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red) }
                }
            }
        }
        .disabled(busy)
        .navigationTitle("Profile picture")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The camera if iOS allows it (asking the first time); otherwise say how to allow it and leave the picture alone.
    func takePhoto() async {
        if Self.testDenied { withAnimation { cameraDenied = true }; return }
        let allowed: Bool = switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .video)
        default: false
        }
        if allowed { camera = true } else { withAnimation { cameraDenied = true } }
    }

    func option(_ symbol: String, _ tint: Color, _ title: LocalizedStringKey, detail: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 30, height: 30).background(tint, in: .rect(cornerRadius: 8))
            Text(title).foregroundStyle(Theme.ink)
            Spacer()
            if let detail { Text(verbatim: detail).foregroundStyle(Theme.muted) }
        }
    }

    func upload(_ image: UIImage?) async {
        guard let image, let jpeg = squareJPEG(image) else {
            withAnimation { error = String(localized: "That picture couldn't be opened. Try a JPEG or PNG photo.") }
            return
        }
        await run { try await service.uploadPicture(jpeg: jpeg) }
    }

    func run(_ op: () async throws -> ProfileInfo) async {
        busy = true; error = nil
        defer { busy = false }
        do { done(try await op()); dismiss() }
        catch { withAnimation { self.error = profileError(error) } }
    }
}

/// The camera, for "Take photo": the front one with a square crop for a picture of the person, else the back one.
struct CameraPicker: UIViewControllerRepresentable {
    var front = true
    var editing = true
    var picked: (UIImage?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.cameraDevice = front ? .front : .rear
        c.allowsEditing = editing
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.picked((info[.editedImage] ?? info[.originalImage]) as? UIImage)
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

/// 18 avatars in a grid and 8 background colours, with a large preview.
struct AvatarPicker: View {
    var service: any TravelService
    var info: ProfileInfo
    var done: (ProfileInfo) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var avatar = Picture.avatars[0]
    @State private var bg = Picture.backgrounds[1]
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    PersonAvatar(picture: Picture(kind: "avatar", avatar: avatar, bg: bg, initials: ""), name: info.user.name, size: 132)
                        .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
                        .padding(.top, 8)
                        .accessibilityIdentifier("avatarPreview")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
                        ForEach(Array(Picture.avatars.enumerated()), id: \.element) { i, a in
                            Button { withAnimation(Theme.spring) { avatar = a } } label: {
                                PersonAvatar(picture: Picture(kind: "avatar", avatar: a, bg: bg, initials: ""), name: "", size: 68)
                                    .padding(3)
                                    .overlay(Circle().strokeBorder(a == avatar ? Theme.blue : .clear, lineWidth: 3))
                            }
                            .buttonStyle(.press)
                            .accessibilityLabel(Text("Avatar \(i + 1)"))
                            .accessibilityAddTraits(a == avatar ? .isSelected : [])
                            .accessibilityIdentifier("avatar-\(a)")
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Background").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted).textCase(.uppercase)
                        HStack(spacing: 0) {
                            ForEach(Array(Picture.backgrounds.enumerated()), id: \.element) { i, c in
                                Button { withAnimation(Theme.spring) { bg = c } } label: {
                                    Circle().fill(Color(hexString: c) ?? .gray).frame(width: 32, height: 32)
                                        .overlay(Circle().strokeBorder(.black.opacity(0.08), lineWidth: 1))
                                        .padding(3)
                                        .overlay(Circle().strokeBorder(c == bg ? Theme.blue : .clear, lineWidth: 2.5))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.press)
                                .accessibilityLabel(Text("Colour \(i + 1)"))
                                .accessibilityAddTraits(c == bg ? .isSelected : [])
                                .accessibilityIdentifier("bg-\(c)")
                            }
                        }
                    }
                    if let error { Label(error, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red) }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Pick an avatar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else {
                        Button("Done") { Task { await save() } }.fontWeight(.semibold).accessibilityIdentifier("avatarDone")
                    }
                }
            }
            .onAppear {
                if info.user.picture?.kind == "avatar" {
                    avatar = info.user.picture?.avatar ?? avatar
                    bg = info.user.picture?.bg ?? bg
                }
            }
        }
        .accessibilityIdentifier("avatarSheet")
    }

    func save() async {
        busy = true; error = nil
        defer { busy = false }
        do { done(try await service.pickAvatar(avatar, bg: bg)); dismiss() }
        catch { withAnimation { self.error = profileError(error) } }
    }
}

/// Edit profile: name, home city and airport, the currency new trips start in, a birthday, and deleting the account.
struct EditProfileView: View {
    var service: any TravelService
    var info: ProfileInfo
    var saved: (ProfileInfo) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var current: ProfileInfo?
    @State private var name = ""
    @State private var city = ""
    @State private var airport = ""
    @State private var currency = ""
    @State private var month = 0
    @State private var day = 0
    @State private var picture = false
    @State private var deleting = false
    @State private var busy = false
    @State private var error: String?

    var shown: ProfileInfo { current ?? info }
    var months: [String] { Calendar.current.standaloneMonthSymbols }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 8) {
                        PersonAvatar(picture: shown.user.picture, name: name.isEmpty ? shown.user.name : name, size: 84)
                        Button("Change picture") { picture = true }.font(.system(size: 15, weight: .semibold))
                            .accessibilityIdentifier("editChangePicture")
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
                Section {
                    field("Name") { TextField("Name", text: $name).textContentType(.name).accessibilityIdentifier("editName") }
                    field("Home city") {
                        TextField("e.g. Brasília, Brazil", text: $city).textContentType(.addressCity).accessibilityIdentifier("editCity")
                    }
                    field("Home airport") {
                        HStack {
                            TextField("BSB", text: $airport)
                                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                                .onChange(of: airport) { _, v in
                                    let clean = String(v.uppercased().filter(\.isLetter).prefix(3))
                                    if clean != v { airport = clean }
                                }
                                .accessibilityIdentifier("editAirport")
                            if airport == shown.user.homeAirport, let c = shown.user.homeAirportCity {
                                Text(verbatim: c).foregroundStyle(Theme.muted)
                            }
                        }
                    }
                    Picker("Currency", selection: $currency) {
                        Text("Automatic").tag("")
                        ForEach(Currencies.codes, id: \.self) { c in
                            Text(verbatim: [c, Locale.current.localizedString(forCurrencyCode: c)].compactMap { $0 }.joined(separator: " · ")).tag(c)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    .accessibilityIdentifier("editCurrency")
                } footer: {
                    Text("Your home city and airport help the planner suggest flights and nearby trips. Your currency is used for new trips. Only your name and picture are shown to people on your trips.")
                }
                Section {
                    Picker("Month", selection: $month) {
                        Text("Not set").tag(0)
                        ForEach(1...12, id: \.self) { m in Text(verbatim: months[m - 1].localizedCapitalized).tag(m) }
                    }
                    .accessibilityIdentifier("editMonth")
                    if month > 0 {
                        Picker("Day", selection: $day) {
                            Text("Not set").tag(0)
                            ForEach(1...Birthday.days(in: month), id: \.self) { d in Text(verbatim: "\(d)").tag(d) }
                        }
                        .accessibilityIdentifier("editDay")
                    }
                } header: {
                    Text("Birthday (optional)")
                } footer: {
                    Text("Day and month")
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red)
                        .accessibilityIdentifier("editError")
                }
                Section {
                    Button(role: .destructive) { deleting = true } label: { Label("Delete account", systemImage: "trash") }
                        .accessibilityIdentifier("deleteAccount")
                }
            }
            .disabled(busy)
            .navigationTitle("Edit profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("editCancel") }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else {
                        Button("Save") { Task { await save() } }.fontWeight(.semibold)
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                            .accessibilityIdentifier("profileSave")
                    }
                }
            }
            .onChange(of: month) { _, m in if day > Birthday.days(in: m) { day = Birthday.days(in: m) } }
            .sheet(isPresented: $picture) { PictureSheet(service: service, info: shown) { p in current = p; saved(p) } }
            .sheet(isPresented: $deleting) { DeleteAccountView(service: service, hasPassword: info.user.hasPassword ?? true) }
            .onAppear(perform: fill)
        }
        .accessibilityIdentifier("editProfile")
    }

    func field<C: View>(_ label: LocalizedStringKey, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
            content()
        }
    }

    func fill() {
        let u = info.user
        name = u.name; city = u.homeCity ?? ""; airport = u.homeAirport ?? ""; currency = u.currency ?? ""
        if let b = Birthday.parts(u.birthday) { month = b.month; day = b.day }
    }

    func save() async {
        busy = true; error = nil
        defer { busy = false }
        if (month == 0) != (day == 0) { withAnimation { error = String(localized: "Pick both a day and a month, or neither.") }; return }
        let body: [String: JSON] = [
            "name": .string(name.trimmingCharacters(in: .whitespacesAndNewlines)),
            "home_city": .text(city.trimmingCharacters(in: .whitespacesAndNewlines)),
            "home_airport": .text(airport),
            "currency": .text(currency),
            "birthday": month > 0 ? .string(Birthday.text(month: month, day: day)) : .null,
        ]
        do { saved(try await service.saveProfile(body)); dismiss() }
        catch { withAnimation { self.error = profileError(error) } }
    }
}
