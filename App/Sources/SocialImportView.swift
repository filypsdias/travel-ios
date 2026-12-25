import SwiftUI
import TravelKit

/// The idea to go to in a trip that "View saved ideas" is about to open.
@MainActor
enum IdeaFocus { static var next: (trip: Int, link: String)? }

/// "Import from social media" inside a trip: paste a link, check the places, save them as ideas.
/// The steps live in SocialImportFlow; this only shows them.
struct SocialImportView: View {
    @State private var flow: SocialImportFlow
    /// "View saved ideas": the post's link and what was saved.
    var view: (String, PostSaved) -> Void
    /// Something was saved, so the trip behind has to load again.
    var changed: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var service: any TravelService
    @State private var picking = false
    @State private var picked: Int?
    @State private var reading: Task<Void, Never>?
    @State private var left = false
    @State private var tip: Int?
    @FocusState private var typing: Bool

    init(service: any TravelService, trip: Int, view: @escaping (String, PostSaved) -> Void, changed: @escaping () -> Void) {
        _flow = State(initialValue: SocialImportFlow(service: service, trip: trip))
        _service = State(initialValue: service)
        self.view = view
        self.changed = changed
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if picking { tripPicker } else { content }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .bottomAction { actions }
            .screenBackground()
            .navigationTitle(Text("Add ideas"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { leading }
            }
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(flow.step == .saving)
        .task { await flow.loadTrips() }
        .onDisappear { reading?.cancel(); flow.back() }
        .onChange(of: flow.step) { _, step in announce(step) }
        .onChange(of: flow.count) { _, n in
            if flow.step == .review { AccessibilityNotification.Announcement(n == 0 ? String(localized: "Select at least one place") : String(localized: "Save \(n) ideas")).post() }
        }
        .onChange(of: typing) { _, on in if !on { left = true } }
    }

    // MARK: Header and buttons

    @ViewBuilder
    private var leading: some View {
        if picking {
            Button("Back") { picking = false }.accessibilityIdentifier("socialBack")
        } else {
            switch flow.step {
            case .link, .reading, .saved:
                Button("Close") { dismiss() }.accessibilityIdentifier("socialClose")
            case .review, .problem, .manual:
                Button("Back") { flow.back() }.accessibilityIdentifier("socialBack")
            case .saving:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if picking {
            primary("Done", id: "socialTripDone", on: picked != nil) {
                if let picked { flow.choose(trip: picked) }
                picking = false
            }
        } else {
            switch flow.step {
            case .link:
                secondary("Enter a place without AI", id: "socialManual", on: flow.link != nil) { flow.enterByHand() }
                primary("Find places", id: "socialFind", on: flow.link != nil && flow.trip != nil) { read() }
            case .review:
                primary(saveLabel, id: "socialSave", on: flow.canSave) { save() }
            case .problem(.featureOff):
                secondary("Change link", id: "socialChange", on: true) { flow.back() }
            case .problem(let p):
                if p == .failed || p == .aiUnavailable {
                    secondary("Try again", id: "socialRetry", on: true) { reading = Task { await flow.readAgain() } }
                }
                secondary("Change link", id: "socialChange", on: true) { flow.back() }
                primary(saveLabel, id: "socialSave", on: flow.canSave) { save() }
            case .manual:
                secondary("Change link", id: "socialChange", on: true) { flow.back() }
                primary(saveLabel, id: "socialSave", on: flow.canSave) { save() }
            case .saved(let saved):
                secondary("Import another post", id: "socialAnother", on: true) { left = false; tip = nil; flow.another() }
                primary("View saved ideas", id: "socialView", on: true) {
                    view(flow.reading?.post.url ?? flow.link ?? "", saved)
                    dismiss()
                }
            case .reading, .saving:
                EmptyView()
            }
        }
    }

    private var saveLabel: LocalizedStringKey {
        if flow.saveError == .unsure { return "Try again" }
        return flow.count == 0 ? "Select at least one place" : "Save \(flow.count) ideas"
    }

    private func primary(_ title: LocalizedStringKey, id: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(title).font(Theme.title).frame(maxWidth: .infinity, minHeight: 30) }
            .buttonStyle(.borderedProminent).controlSize(.large).buttonBorderShape(.capsule)
            .disabled(!on)
            .accessibilityIdentifier(id)
    }

    private func secondary(_ title: LocalizedStringKey, id: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(title).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }
            .disabled(!on)
            .accessibilityIdentifier(id)
    }

    // MARK: Screens

    @ViewBuilder
    private var content: some View {
        switch flow.step {
        case .link:
            heading("link", "Import from social media", "Paste a public link from Instagram, TikTok or X.")
            linkField
            note("sparkles", "AI looks for places in the caption or cover image. You choose what to save.")
            saveTo
            note("info.circle", "Ideas have no day or time. Trip members can see the saved places and link.")
        case .reading:
            busy("Reading the post…", detail: network)
            Text("Nothing has been saved.").font(Theme.small).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
        case .review:
            Text("Choose places").font(Theme.display(26)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            if let post = flow.reading?.post {
                Text(verbatim: [network, post.author ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(Theme.small).foregroundStyle(Theme.muted)
            }
            Text("Check the places AI found before saving.").font(Theme.small).foregroundStyle(Theme.muted)
            VStack(spacing: 0) {
                ForEach(flow.places) { placeRow($0) }
            }
            .background(.white, in: .rect(cornerRadius: 19))
            saveTo
            note("info.circle", "Saved as ideas, without a day or time.")
            problemLine
        case .problem(.featureOff):
            heading("exclamationmark.triangle", "Import is unavailable right now", nil)
        case .problem(let p):
            problemHeading(p)
            manualForm
        case .manual:
            heading("pencil", "Enter a place", "Type a place to save it with the post link. AI won’t read the post.")
            manualForm
        case .saving:
            busy("Saving…", detail: flow.trip?.title ?? "")
        case .saved(let saved):
            savedScreen(saved)
        }
    }

    @ViewBuilder
    private func problemHeading(_ p: SocialImportFlow.Problem) -> some View {
        switch p {
        case .unreadable: heading("lock", "Can’t open this post", "It may be private. Enter a place or change the link.")
        case .noPlaces: heading("mappin.slash", "No places found", "Enter a name or change the link.")
        case .aiLimit: heading("hourglass", "Today’s AI limit is reached", nil)
        case .aiUnavailable: heading("sparkles", "AI is unavailable right now", nil)
        case .aiOff: heading("sparkles", "AI is off. Enter a place, or turn AI on in your account’s AI features.", nil)
        case .failed, .featureOff: heading("wifi.exclamationmark", "Couldn’t read the post. Try again.", nil)
        }
    }

    private func heading(_ symbol: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.blue)
                .frame(width: 44, height: 44)
                .background(Theme.soft, in: .rect(cornerRadius: 12))
                .accessibilityHidden(true)
            Text(title).font(Theme.display(26)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            if let text { Text(text).font(Theme.body).foregroundStyle(Theme.muted) }
        }
    }

    private func note(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label { Text(text) } icon: { Image(systemName: symbol) }
            .font(Theme.small).foregroundStyle(Theme.muted)
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
    }

    private var linkField: some View {
        let wrong = !flow.input.isEmpty && flow.link == nil && (left || !typing)
        return VStack(alignment: .leading, spacing: 8) {
            label("Post link")
            HStack(spacing: 10) {
                Image(systemName: "link").foregroundStyle(Theme.muted).accessibilityHidden(true)
                TextField(text: Bindable(flow).input) { Text(verbatim: "https://…") }
                    .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($typing)
                    .submitLabel(.done)
                    .onSubmit { left = true }
                    .accessibilityLabel(Text("Post link"))
                    .accessibilityIdentifier("socialLink")
                if flow.input.isEmpty {
                    // The system's own button: it reads the clipboard only when tapped.
                    PasteButton(payloadType: String.self) { texts in
                        Task { @MainActor in flow.input = texts.first ?? ""; left = true }
                    }
                    .labelStyle(.titleOnly)
                } else {
                    clear { flow.input = ""; left = false }.accessibilityLabel(Text("Clear link"))
                }
            }
            .padding(.leading, 14).padding(.trailing, 8)
            .frame(minHeight: 56)
            .background(.white, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(wrong ? Theme.red : Theme.line, lineWidth: 1))
            if wrong {
                Text("Paste one Instagram, TikTok or X post link.").font(Theme.small).foregroundStyle(Theme.red)
                    .accessibilityIdentifier("socialInvalid")
            }
        }
    }

    private func clear(_ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: "xmark.circle").foregroundStyle(Theme.muted).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var manualForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            label("Place name")
            HStack(spacing: 10) {
                Image(systemName: "mappin").foregroundStyle(Theme.muted).accessibilityHidden(true)
                TextField(text: Bindable(flow).name) { Text("Place name") }
                    .onChange(of: flow.name) { _, t in if t.count > SocialImportFlow.maxName { flow.name = String(t.prefix(SocialImportFlow.maxName)) } }
                    .accessibilityIdentifier("socialName")
                if !flow.name.isEmpty { clear { flow.name = "" }.accessibilityLabel(Text("Clear")) }
            }
            .padding(.leading, 14).padding(.trailing, 8)
            .frame(minHeight: 56)
            .background(.white, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line, lineWidth: 1))
        }
        saveTo
        note("info.circle", "Ideas have no day or time. Trip members can see the saved places and link.")
        problemLine
    }

    @ViewBuilder
    private var saveTo: some View {
        VStack(alignment: .leading, spacing: 8) {
            label("Save to")
            Button { picked = flow.tripId; typing = false; picking = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "suitcase").foregroundStyle(Theme.blue)
                    if let trip = flow.trip {
                        Text(verbatim: trip.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                    } else {
                        Text("Choose a trip you can edit").font(Theme.body).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .frame(minHeight: 56)
                .background(.white, in: .rect(cornerRadius: 14))
            }
            .buttonStyle(.press)
            .disabled(!flow.tripsLoaded)
            .accessibilityIdentifier("socialTrip")
        }
    }

    @ViewBuilder
    private var tripPicker: some View {
        heading("suitcase", "Save to", "Choose a trip you can edit")
        ForEach(flow.trips) { t in
            Button { picked = t.id } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: t.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                        if t.startDate == nil && (t.month ?? "").isEmpty {
                            Text("No dates yet").font(Theme.small).foregroundStyle(Theme.muted)
                        } else {
                            Text(verbatim: t.startDate == nil ? Fmt.monthYear(t.month) : Fmt.range(t.startDate, t.endDate)).font(Theme.small).foregroundStyle(Theme.muted)
                        }
                    }
                    Spacer()
                    if picked == t.id { Image(systemName: "checkmark").foregroundStyle(Theme.blue) }
                }
                .multilineTextAlignment(.leading)
                .padding(14)
                .background(.white, in: .rect(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(picked == t.id ? Theme.blue : .clear, lineWidth: 1.5))
            }
            .buttonStyle(.press)
            .accessibilityAddTraits(picked == t.id ? .isSelected : [])
            .accessibilityIdentifier("socialTrip-\(t.id)")
        }
    }

    private func placeRow(_ p: PostPlace) -> some View {
        let on = flow.picked.contains(p.id)
        return Button { flow.toggle(p) } label: {
            HStack(spacing: 12) {
                Image(systemName: p.kind == .food ? "fork.knife" : "mappin.and.ellipse").foregroundStyle(Theme.blue)
                    .frame(width: 44, height: 44)
                    .background(Theme.soft, in: .rect(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: p.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                    if let where_ = p.location, !where_.isEmpty { Text(verbatim: where_).font(Theme.small).foregroundStyle(Theme.muted) }
                    if let far = flow.otherCountry(p) { Text("This place seems to be in another country (\(far)), and this trip doesn't go there.").font(Theme.small).foregroundStyle(Theme.overage).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("otherCountry") }
                }
                Spacer()
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 24)).foregroundStyle(on ? Theme.blue : Theme.muted)
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(minHeight: 70)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("socialPlace")
    }

    @ViewBuilder
    private var problemLine: some View {
        if let error = flow.saveError {
            Group {
                switch error {
                case .unsure: Text("Couldn’t confirm the save")
                case .chooseTrip: Text("Choose another trip")
                case .featureOff: Text("Import is unavailable right now")
                case .other(let message): Text(verbatim: message)
                }
            }
            .font(Theme.small).foregroundStyle(Theme.red)
            .accessibilityIdentifier("socialError")
        }
    }

    private func busy(_ title: LocalizedStringKey, detail: String) -> some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text(title).font(Theme.display(22)).foregroundStyle(Theme.ink)
            if !detail.isEmpty { Text(verbatim: detail).font(Theme.small).foregroundStyle(Theme.muted) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 140)
    }

    @ViewBuilder
    private func savedScreen(_ saved: PostSaved) -> some View {
        let already = saved.already ?? 0
        Image(systemName: "checkmark").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.blue)
            .frame(width: 44, height: 44).background(Theme.soft, in: .rect(cornerRadius: 12))
            .accessibilityHidden(true)
        Group {
            if saved.added == 0 { Text("Already in this trip") } else { Text("\(saved.added) ideas saved") }
        }
        .font(Theme.display(26)).foregroundStyle(Theme.ink)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("socialSaved")
        Text("\(saved.title) · No day or time assigned.").font(Theme.body).foregroundStyle(Theme.muted)
        if saved.added > 0 && already > 0 {
            Text("Saved: \(saved.added) · Already in this trip: \(already)").font(Theme.small).foregroundStyle(Theme.muted)
        }
        // The server says how many were new, not which: list them only when all were.
        if saved.added == flow.sentTitles.count {
            ForEach(flow.sentTitles, id: \.self) { title in
                Label { Text(verbatim: title) } icon: { Image(systemName: "mappin.and.ellipse") }
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
            }
        }
        if let user = tip { tipCard(user) }
    }

    private func tipCard(_ user: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label("Add Tripola to your share menu", systemImage: "square.and.arrow.up").font(.system(size: 16, weight: .semibold))
                Spacer()
                Button { tip = nil } label: { Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(.rect) }
                    .accessibilityLabel(Text("Close"))
                    .accessibilityIdentifier("socialTipClose")
            }
            Text("In the iPhone share menu, swipe the app row left, tap More, then Edit, and add Tripola. If it isn’t listed, copy the link and paste it here.")
                .font(Theme.small)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 14).padding(.bottom, 14).padding(.top, 4)
        .background(Theme.soft, in: .rect(cornerRadius: 14))
        .onAppear { ShareTip.shown(user: user) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("socialTip")
    }

    // MARK: Doing

    private var network: String { flow.reading?.post.source ?? URL(string: flow.link ?? "").map { SharedPost(url: $0.absoluteString, network: "web").source } ?? "" }

    private func read() {
        typing = false
        reading = Task { await flow.read() }
    }

    private func save() {
        typing = false
        Task {
            await flow.save()
            guard case .saved(let saved) = flow.step else { return }
            changed()
            if saved.added > 0, let user = try? await service.me().user.id, ShareTip.wanted(user: user) { tip = user }
        }
    }

    private func announce(_ step: SocialImportFlow.Step) {
        let words: String? = switch step {
        case .reading: String(localized: "Reading the post…")
        case .saving: String(localized: "Saving…")
        case .review: String(localized: "Choose places")
        case .saved(let s): s.added == 0 ? String(localized: "Already in this trip") : String(localized: "\(s.added) ideas saved")
        case .problem, .manual, .link: nil
        }
        if let words { AccessibilityNotification.Announcement(words).post() }
    }
}
