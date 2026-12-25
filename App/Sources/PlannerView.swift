import SwiftUI
import MapKit
import TravelKit

/// The AI planner behind New trip: "Where do you want to go?", a few questions, then a day-by-day draft of
/// real places. Places are found on Apple Maps on the phone. Nothing is saved on the server until Create trip;
/// the chat and draft are kept on the phone so closing the screen doesn't lose them.
@MainActor @Observable
final class PlannerModel {
    /// The brief, widget and assumed note are optional so chats saved by older versions still open.
    /// `job` is the turn still running on the server, kept with the messages it answers.
    struct Saved: Codable {
        var messages: [ChatMessage]; var draft: PlanDraft?; var chips: [String]; var multi: Bool?
        var brief: PlanBrief?; var ui: PlanUI?; var assumed: [String]?; var job: String?
        var mustLabels: MustLabels?
        var answered: [String: Answered]?
        /// The create request's key, kept with the draft so a retry after closing the app is still the same request.
        var request: String?
    }

    /// The question a widget tap answered and the answer, by the id of the chat line it became: "Edit answer"
    /// shows that widget again, filled in.
    struct Answered: Codable { var ui: PlanUI; var answer: PlanAnswer }

    /// A turn to send again from the Try again chip.
    struct Retry { var text: String; var answer: PlanAnswer?; var edit: String? }

    let service: any TravelService
    var messages: [ChatMessage] = []
    var draft: PlanDraft?
    var chips: [String] = []
    /// The chips are tick boxes: pick all that apply, or Other with a few words.
    var multi = false
    /// The server's trip brief (W1). Sent back exactly as it came; nil with an older server, which hides the brief bar.
    var brief: PlanBrief?
    /// The widget for the question just asked (who, when, budget). Drawn instead of the chips; the chips stay as the fallback.
    var ui: PlanUI?
    /// Topics the AI just filled in with a guess ("✎ Assumed: When").
    var assumed: [String] = []
    /// The must-see widgets' last labels, for the 📌 Yours / ♥ Liked badges on the draft.
    var mustLabels = MustLabels()
    var answered: [String: Answered] = [:]
    /// Photos, stars and opening hours for the draft's places, by `key` (POST /api/places/info).
    var info: [String: PlaceInfo] = [:]
    var thinking = false
    /// The server's turn being waited for (travel #120): asked about every 1.5 s, also after coming back to the app.
    var job: String?
    /// Days drafted so far, while the server drafts them.
    var progress: PlanJob.Progress?
    /// The last turn couldn't finish: the Try again chip sends it again.
    var retry: Retry?
    var creating = false
    private var request: String?
    var locating = false
    var error: String?
    var signedOut = false

    @ObservationIgnored private var found: [String: PlanPlace] = [:]
    @ObservationIgnored private var tried: Set<String> = []
    @ObservationIgnored private var region: MKCoordinateRegion?
    @ObservationIgnored private var regionFor = ""
    @ObservationIgnored private var poller: Task<Void, Never>?
    /// The question as it was before the running turn, so a failed turn can put it back.
    @ObservationIgnored private var before: (chips: [String], multi: Bool, ui: PlanUI?, brief: PlanBrief?)?
    @ObservationIgnored private var asked: Retry?
    /// An answer being edited: its line and answer before, to put back if the turn fails.
    @ObservationIgnored private var undoEdit: (id: UUID, content: String, answered: Answered?)?
    @ObservationIgnored private var infoAsked: Set<String> = []
    /// An edited answer while a question was still open: the reply (usually that question again) takes its place.
    @ObservationIgnored private var swapReply = false
    /// The chat before a typed line was edited, put back if the new turn fails.
    @ObservationIgnored private var undoText: (messages: [ChatMessage], answered: [String: Answered])?
    /// The demo never keeps its chat, so every demo run (and UI test) starts fresh.
    private static let kept = "planner"
    private var storeKey: String? { service.isDemo ? nil : Self.kept }
    /// Signing out takes the chat kept on this iPhone with it.
    static func forget() { UserDefaults.standard.removeObject(forKey: kept) }

    /// `resume` reopens the chat kept from last time (a finished-draft notification); otherwise it starts from scratch.
    init(service: any TravelService, resume: Bool = false) {
        self.service = service
        if resume, let k = storeKey, let data = UserDefaults.standard.data(forKey: k), let s = try? JSONDecoder().decode(Saved.self, from: data) {
            messages = s.messages; draft = s.draft; chips = s.chips; multi = s.multi ?? false
            brief = s.brief; ui = s.ui; assumed = s.assumed ?? []; mustLabels = s.mustLabels ?? MustLabels()
            answered = s.answered ?? [:]
            request = s.request
            // A draft still running when the app was closed: keep waiting for it (`resume()` picks it up).
            if let j = s.job { job = j; thinking = true }
        }
    }

    var hasDays: Bool { !(draft?.days.isEmpty ?? true) }

    func save() {
        guard let k = storeKey else { return }
        if messages.isEmpty && draft == nil { UserDefaults.standard.removeObject(forKey: k); return }
        if let data = try? JSONEncoder().encode(Saved(messages: Array(messages.suffix(60)), draft: draft, chips: chips, multi: multi,
                                                                brief: brief, ui: ui, assumed: assumed, job: job, mustLabels: mustLabels, answered: answered, request: request)) { UserDefaults.standard.set(data, forKey: k) }
    }

    func reset() {
        poller?.cancel(); poller = nil
        messages = []; draft = nil; chips = []; multi = false; brief = nil; ui = nil; assumed = []; error = nil; tried = []; mustLabels = MustLabels()
        answered = [:]; info = [:]; infoAsked = []
        job = nil; progress = nil; retry = nil; thinking = false; request = nil
        save()
    }

    /// One chat turn. A widget tap also sends its value (`answer`); a tap on the brief re-opens a topic (`edit`).
    /// The server drafts it as a job; the reply comes from asking about the job until it's done.
    /// Returns false when it couldn't even start, so the text can go back in the field.
    func send(_ text: String, answer: PlanAnswer? = nil, edit: String? = nil) async -> Bool {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !thinking else { return true }
        // Kept so a failed turn puts the question back as it was.
        before = (chips: chips, multi: multi, ui: ui, brief: brief)
        asked = Retry(text: q, answer: answer, edit: edit)
        undoEdit = nil
        withAnimation(Theme.spring) {
            let m = ChatMessage(role: "user", content: q)
            messages.append(m)
            if let answer, let ui, ui.topic == answer.topic { answered[m.id.uuidString] = Answered(ui: ui, answer: answer) }
            if let answer, let b = brief, let mark = Self.mark(answer, line: q, ui: ui) { brief = b.marking(answer.topic, label: mark) }
            chips = []; multi = false; ui = nil; assumed = []; error = nil; retry = nil; progress = nil; thinking = true
        }
        do {
            let j = try await service.plannerStart(messages: messages, draft: draft, brief: brief, answer: answer, edit: edit)
            job = j.job
            save()
            handle(j)
            return true
        } catch {
            fail(error, again: false)
            return false
        }
    }

    /// "Edit answer" on a widget line: the line changes in place, later answers stay, and the new answer goes to
    /// the server, which applies it and drafts the days again (as the web does, web/src/components/Planner.tsx).
    func editAnswer(_ id: UUID, line: String, answer: PlanAnswer, ui answeredUI: PlanUI) async {
        let q = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !thinking, let i = messages.firstIndex(where: { $0.id == id }) else { return }
        before = (chips: chips, multi: multi, ui: ui, brief: brief)
        asked = nil
        undoEdit = (id: id, content: messages[i].content, answered: answered[id.uuidString])
        swapReply = messages.last?.role == "assistant" && ui != nil
        withAnimation(Theme.spring) {
            messages[i].content = q
            answered[id.uuidString] = Answered(ui: answeredUI, answer: answer)
            if let b = brief, let mark = Self.mark(answer, line: q, ui: answeredUI) { brief = b.marking(answer.topic, label: mark) }
            chips = []; multi = false; ui = nil; assumed = []; error = nil; retry = nil; progress = nil; thinking = true
        }
        do {
            let j = try await service.plannerStart(messages: messages, draft: draft, brief: brief, answer: answer, edit: nil)
            job = j.job
            save()
            handle(j)
        } catch {
            fail(error, again: false)
        }
    }

    /// "Edit" on a typed line: it and everything after it go, and the planner carries on from the new words.
    func editText(_ id: UUID, to text: String) async {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !thinking, let i = messages.firstIndex(where: { $0.id == id }) else { return }
        undoText = (messages, answered)
        withAnimation(Theme.spring) {
            for m in messages[i...] { answered[m.id.uuidString] = nil }
            messages.removeSubrange(i...)
        }
        _ = await send(q)
    }

    /// The brief chip's label for picks just sent, so interests (and needs under Who) show ✓ at once (travel #121);
    /// the job's brief and then the reply's replace it. Nil for answers the server words itself (dates, budget…).
    static func mark(_ a: PlanAnswer, line: String, ui: PlanUI?) -> String? {
        guard a.fields["dontknow"] == nil else { return nil }
        let ids = a.fields["ids"]?.array?.compactMap(\.string) ?? a.fields["needs"]?.array?.compactMap(\.string) ?? []
        switch ui {
        case .tiles(let p)? where p.topic == a.topic:
            let labels = p.options.filter { ids.contains($0.id) }.map(\.label)
            return labels.isEmpty ? nil : PlanBrief.short(labels)
        case .who(let p)? where a.topic == "who":
            return [line, PlanBrief.short(p.needOptions.filter { ids.contains($0.id) }.map(\.label))].filter { !$0.isEmpty }.joined(separator: " · ")
        default: return nil
        }
    }

    /// Sends the turn that couldn't finish once more.
    func tryAgain() async {
        guard let r = retry ?? asked else { return }
        _ = await send(r.text, answer: r.answer, edit: r.edit)
    }

    /// Back in the app (or the planner opened again): keep waiting for a turn still running.
    func resume() {
        guard let id = job, poller == nil else { return }
        thinking = true
        poller = Task { await poll(id) }
    }

    /// The app went to the background: stop asking, quietly. The job keeps running on the server.
    func pause() {
        poller?.cancel(); poller = nil
    }

    private func handle(_ j: PlanJob) {
        if j.done, let r = j.result { finish(r); return }
        if let e = j.failure { fail(e, again: true); return }
        withAnimation(Theme.spring) { progress = j.progress; if let b = j.brief { brief = b } }
        poller?.cancel()
        poller = Task { await poll(j.job) }
    }

    /// Asks about the job every 1.5 s. Being offline for a moment, or in the background, never shows an error:
    /// it just asks again. A job the server no longer knows (404) shows Try again.
    private func poll(_ id: String) async {
        defer { if job == id || job == nil { poller = nil } }
        while !Task.isCancelled, job == id {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, job == id else { return }
            do {
                let j = try await service.plannerJob(id)
                guard job == id else { return }
                if j.done, let r = j.result { finish(r); return }
                if let e = j.failure { fail(e, again: true); return }
                if j.progress != progress { withAnimation(Theme.spring) { progress = j.progress } }
                // The brief as it stands while drafting: the picks just sent show ✓ (travel #121).
                if let b = j.brief, b != brief { withAnimation(Theme.spring) { brief = b } }
            } catch let e as APIError where e.status == 404 {
                fail(APIError(status: 404, message: String(localized: "Couldn't finish the draft.")), again: true)
                return
            } catch let e as APIError where e.isSignedOut {
                fail(e, again: false)
                return
            } catch let e as APIError where e.status >= 400 && e.status != 429 && e.status < 500 {
                fail(e, again: true)
                return
            } catch {
                // Offline for a moment, the server restarting, a timeout: ask again next time.
                continue
            }
        }
    }

    private func finish(_ r: PlanReply) {
        job = nil; poller = nil; before = nil; undoEdit = nil; undoText = nil
        let swap = swapReply
        swapReply = false
        withAnimation(Theme.spring) {
            if swap, messages.last?.role == "assistant" { messages.removeLast() }
            messages.append(ChatMessage(role: "assistant", content: r.reply))
            chips = r.chips ?? []
            multi = r.multi ?? false
            ui = r.ui
            if case .mustPick(let p)? = r.ui { mustLabels = p.labels }
            if case .mustCards(let p)? = r.ui { mustLabels = p.labels }
            assumed = r.assumed ?? []
            if let b = r.brief { brief = b }
            if var d = r.draft { fill(&d); draft = d }
            progress = nil
            thinking = false
        }
        save()
        Task { await locate(); await loadInfo() }
    }

    /// Photos, stars, prices and hours for the draft's places, 20 at a time, each place asked once.
    /// Kept for this chat only; a failure just leaves the cards plain.
    func loadInfo() async {
        guard let d = draft else { return }
        var seen = Set<String>()
        let want = d.days.flatMap(\.places).filter { p in
            let k = Self.key(p)
            return !infoAsked.contains(k) && seen.insert(k).inserted
        }.map { PlaceQuery(name: $0.name, area: $0.area, lat: $0.lat, lng: $0.lng) }
        guard !want.isEmpty else { return }
        for q in want { infoAsked.insert(q.key) }
        let destination = d.destination
        for start in stride(from: 0, to: want.count, by: 20) {
            let batch = Array(want[start..<min(start + 20, want.count)])
            guard let r = try? await service.placesInfo(destination: destination, places: batch) else {
                for q in batch { infoAsked.remove(q.key) }
                continue
            }
            let got = r.byKey(batch)
            withAnimation(.smooth) { info.merge(got) { _, new in new } }
        }
    }

    /// The turn failed: its message comes out, the question goes back, and (when it got going) Try again resends it.
    private func fail(_ error: Error, again: Bool) {
        if let e = error as? APIError, e.isSignedOut { signedOut = true }
        job = nil; poller = nil
        // After reopening the app the turn isn't in memory any more: its message is the last one.
        let redo = undoEdit != nil || undoText != nil ? nil : again ? asked ?? messages.last.flatMap { $0.role == "user" ? Retry(text: $0.content) : nil } : nil
        withAnimation {
            if let u = undoEdit, let i = messages.firstIndex(where: { $0.id == u.id }) {
                // An edited answer that didn't go through: the line and answer go back as they were.
                messages[i].content = u.content
                answered[u.id.uuidString] = u.answered
                if let b = before { chips = b.chips; multi = b.multi; ui = b.ui; brief = b.brief }
            } else if let u = undoText {
                // An edited typed line that didn't go through: the chat as it was before the edit.
                messages = u.messages; answered = u.answered
            } else if messages.last?.role == "user" { messages.removeLast() }
            self.error = error.localizedDescription
            if let b = before, asked?.answer != nil || asked?.edit != nil { chips = b.chips; multi = b.multi; ui = b.ui }
            if let b = before, asked?.answer != nil { brief = b.brief }
            retry = redo
            progress = nil
            thinking = false
        }
        before = nil
        undoEdit = nil; undoText = nil
        swapReply = false
        save()
        // A turn that started and then needed a plan (LiveService offers it only for the request itself): with one, it goes again.
        if again, let need = (error as? APIError)?.plan, let ask = PlanGate.shared.ask {
            Task { if await ask(need), !thinking { await tryAgain() } }
        }
    }

    /// "When, Budget" for the ✎ Assumed note, in the brief's own (translated) titles.
    var assumedTitles: String {
        assumed.map { t in brief?.items.first { $0.topic == t }?.title ?? t.capitalized }.joined(separator: ", ")
    }

    func remove(day: Int, place: Int) {
        guard var d = draft, d.days.indices.contains(day), d.days[day].places.indices.contains(place) else { return }
        withAnimation(Theme.spring) { d.days[day].places.remove(at: place); draft = d }
        save()
    }

    func create() async -> Int? {
        guard let d = draft else { return nil }
        creating = true; error = nil
        defer { creating = false }
        let key = request ?? UUID().uuidString
        request = key; save()
        do {
            let id = try await service.plannerCreate(draft: d, requestId: key)
            reset()
            return id
        } catch {
            if let e = error as? APIError, e.isSignedOut { signedOut = true }
            withAnimation { self.error = error.localizedDescription }
            return nil
        }
    }

    // MARK: Apple Maps

    static func key(_ p: PlanPlace) -> String { "\(p.name.lowercased())|\(p.area.lowercased())" }

    /// Positions already found stay on places the AI sends again.
    private func fill(_ d: inout PlanDraft) {
        for di in d.days.indices {
            for pi in d.days[di].places.indices where d.days[di].places[pi].lat == nil {
                if let hit = found[Self.key(d.days[di].places[pi])] {
                    d.days[di].places[pi].lat = hit.lat; d.days[di].places[pi].lng = hit.lng
                    if (d.days[di].places[pi].address ?? "").isEmpty { d.days[di].places[pi].address = hit.address }
                }
            }
        }
    }

    /// Look up each place without a position near the destination, one at a time (Apple Maps throttles bursts).
    func locate() async {
        guard let d = draft, !d.destination.isEmpty, !locating else { return }
        let todo = d.days.flatMap(\.places).filter { $0.lat == nil && !tried.contains(Self.key($0)) }
        guard !todo.isEmpty else { return }
        locating = true
        defer { locating = false }
        if regionFor != d.destination {
            regionFor = d.destination
            region = await Self.search(d.destination, near: nil, types: .address)?.region
        }
        for p in todo {
            let k = Self.key(p)
            guard !tried.contains(k) else { continue }
            tried.insert(k)
            let query = [p.name, p.area, d.destination].filter { !$0.isEmpty }.joined(separator: ", ")
            guard let hit = await Self.search(query, near: region, types: [.pointOfInterest, .address]) else { continue }
            if let region, CLLocation(latitude: hit.lat, longitude: hit.lng).distance(from: CLLocation(latitude: region.center.latitude, longitude: region.center.longitude)) > 150_000 { continue }
            var place = p; place.lat = hit.lat; place.lng = hit.lng; place.address = hit.address
            found[k] = place
            guard var now = draft else { return }
            fill(&now)
            withAnimation(.smooth) { draft = now }
        }
        save()
    }

    struct Hit { var lat: Double; var lng: Double; var address: String?; var region: MKCoordinateRegion }

    static func search(_ query: String, near region: MKCoordinateRegion?, types: MKLocalSearch.ResultType) async -> Hit? {
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = query
        r.resultTypes = types
        if let region { r.region = region }
        guard let res = try? await MKLocalSearch(request: r).start(), let item = res.mapItems.first else { return nil }
        let c = item.placemark.coordinate
        return Hit(lat: c.latitude, lng: c.longitude, address: item.placemark.title, region: res.boundingRegion)
    }
}

struct PlannerView: View {
    var service: any TravelService
    var created: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppModel.self) private var app
    @State private var model: PlannerModel
    @State private var ownText = ""
    /// Set when Home pushes the planner: the composer's words are Home's, so they survive going back.
    private let kept: Binding<String>?
    private var text: String {
        get { kept?.wrappedValue ?? ownText }
        nonmutating set { if let kept { kept.wrappedValue = newValue } else { ownText = newValue } }
    }
    private var textBinding: Binding<String> { kept ?? $ownText }
    private var pushed: Bool { kept != nil }
    /// A starter tapped while something is already written: add it, or leave the draft alone.
    @State private var starter: String?
    @State private var tab: Tab = .chat
    @State private var manual = false
    @State private var dayFilter: Int?
    /// The chat was scrolled by hand since the last turn: the brief folds to one line (travel #121).
    @State private var scrolled = false
    /// The folded brief opened again by a tap, until the next turn or scroll.
    @State private var briefOpen = false
    /// Bumped when the must-see cards open their recap (local, no new message): the chat scrolls to its last button.
    @State private var recapOpened = 0
    @State private var camera: MapCameraPosition = .automatic
    /// Your own line tapped (shows "Edit answer"), the one being edited, and the new words for a typed line.
    @State private var tapped: UUID?
    @State private var editing: UUID?
    @State private var editWords = ""
    /// The place card opened in the detail sheet.
    @State private var opened: PlaceSheet?
    @FocusState private var focused: Bool

    enum Tab: String, CaseIterable {
        case chat = "Chat", plan = "Plan"
        var label: String {
            switch self {
            case .chat: String(localized: "Chat")
            case .plan: String(localized: "Plan")
            }
        }
    }

    init(service: any TravelService, resume: Bool = false, created: @escaping (Int) -> Void) {
        self.service = service; self.created = created
        _model = State(initialValue: PlannerModel(service: service, resume: resume))
        kept = nil
    }

    /// Pushed onto Home's stack with a chat and draft Home holds. Starters fill the composer; nothing sends itself.
    init(service: any TravelService, model: PlannerModel, draftText: Binding<String>, created: @escaping (Int) -> Void) {
        self.service = service; self.created = created
        _model = State(initialValue: model)
        kept = draftText
    }

    let ideas: [(icon: String, text: String, tint: Color)] = [
        ("building.2.fill", String(localized: "New York with a toddler"), Theme.blue), ("ticket.fill", String(localized: "Orlando theme parks"), Theme.orange),
        ("leaf.fill", String(localized: "Lisbon in spring"), Color(hex: 0xE0457B)), ("fork.knife", String(localized: "Buenos Aires for food"), Theme.green),
    ]

    var body: some View {
        if pushed { screen.toolbar(.visible, for: .navigationBar) } else { NavigationStack { screen } }
    }

    private var screen: some View {
            Group {
                if tab == .plan && model.hasDays { planView.transition(.move(edge: .trailing).combined(with: .opacity)) }
                else { chatView.transition(.move(edge: .leading).combined(with: .opacity)) }
            }
            .background {
                ZStack { Theme.paper; if model.messages.isEmpty { sky.transition(.opacity) } }
                    .ignoresSafeArea().animation(Theme.spring, value: model.messages.isEmpty)
            }
            .navigationTitle(model.hasDays ? "" : "New trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !pushed {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("closePlanner")
                    }
                }
                if model.hasDays {
                    ToolbarItem(placement: .principal) {
                        Picker("View", selection: $tab.animation(Theme.spring)) {
                            ForEach(Tab.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented).frame(width: 190)
                        .accessibilityIdentifier("plannerTab")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Add the trip yourself", systemImage: "square.and.pencil") { manual = true }
                        Button("Start over", systemImage: "arrow.counterclockwise", role: .destructive) {
                            withAnimation(Theme.spring) { model.reset(); tab = .chat; dayFilter = nil }
                        }
                        .disabled(model.messages.isEmpty)
                    } label: { Image(systemName: "ellipsis") }
                    .accessibilityIdentifier("plannerMenu")
                }
            }
            .safeAreaInset(edge: .bottom, spacing: tab == .plan && model.hasDays ? 0 : nil) {
                if tab == .plan && model.hasDays { BottomAction { createBar } } else { inputBar }
            }
            .sheet(isPresented: $manual) {
                NewTripView(service: service) { id in dismiss(); created(id) }
                    .presentationDetents([.large])
            }
            .sheet(item: $opened) { o in
                PlaceDetailSheet(sheet: PlaceSheet(id: o.id, place: o.place, info: model.info[PlannerModel.key(o.place)] ?? o.info), service: service, currency: model.draft?.currency)
                    .presentationDetents([.medium, .large])
            }
            .onChange(of: model.hasDays) { _, has in
                if has { withAnimation(Theme.spring) { tab = .plan } }
            }
            .onChange(of: model.signedOut) { _, out in
                if out { dismiss(); Task { await app.signOut() } }
            }
            .task { model.resume(); await model.locate(); await model.loadInfo() }
            // Backgrounded: stop asking about the draft (no "offline"); back: pick it up again.
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { model.resume() } else if phase == .background { model.pause() }
            }
            .onDisappear { model.pause() }
            .confirmationDialog("You already have a draft.", isPresented: Binding(get: { starter != nil }, set: { if !$0 { starter = nil } }), titleVisibility: .visible) {
                Button("Add to draft") { if let s = starter { text = "\(text) \(s)"; focused = true } }
                Button("Cancel", role: .cancel) {}
            }
    }

    // MARK: Chat

    var chatView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if model.messages.isEmpty { hero }
                    ForEach(Array(model.messages.enumerated()), id: \.element.id) { n, m in
                        VStack(alignment: .trailing, spacing: 8) {
                            bubble(m, n)
                            if m.role == "user" { editor(m) }
                        }
                        .id(m.id)
                    }
                    if model.thinking { drafting }
                    if let e = model.error {
                        Label(e, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red)
                            .accessibilityIdentifier("plannerError")
                            .transition(.opacity)
                    }
                    if model.retry != nil && !model.thinking {
                        TryAgainChip { Task { await model.tryAgain() } }
                            .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
                    }
                    if !model.assumed.isEmpty && !model.thinking {
                        Label("Assumed: \(model.assumedTitles). Tap it above to change.", systemImage: "pencil")
                            .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.orange)
                            .accessibilityIdentifier("plannerAssumed")
                            .transition(.opacity)
                    }
                    // The widget for the question replaces its chips; the chips stay for a widget this app can't draw.
                    if let ui = model.ui, !model.thinking {
                        widget(ui) { line, a in reply(line, answer: a) }
                            .id("widget-\(model.messages.count)")
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    } else if model.multi && !model.chips.isEmpty && !model.thinking {
                        Picks(options: model.chips) { send($0) }
                            .id(model.messages.count)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    } else if !model.chips.isEmpty && !model.thinking {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(model.chips, id: \.self) { c in
                                    Button { send(c) } label: {
                                        Text(c).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                                            .padding(.horizontal, 14).padding(.vertical, 9)
                                            .glassEffect(.regular.interactive(), in: .capsule)
                                    }
                                    .buttonStyle(.press)
                                    .accessibilityIdentifier("chip-\(c)")
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .scrollIndicators(.hidden)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                    if !model.hasDays, !model.thinking, let d = model.draft, !d.goals.isEmpty {
                        concierge(d)
                    }
                    if model.hasDays && !model.thinking, let d = model.draft {
                        Button { withAnimation(Theme.spring) { tab = .plan } } label: {
                            Label("See the plan · \(d.placeCount) places", systemImage: "map.fill")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("seePlan")
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let b = model.brief, !b.items.isEmpty, !model.messages.isEmpty {
                    if briefFolded && !briefOpen { foldedBrief(b) } else { briefBar(b) }
                }
            }
            // Scrolling by hand folds the brief (and closes one opened by a tap) until the next turn.
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { withAnimation(Theme.spring) { scrolled = true; briefOpen = false } }
            }
            .onChange(of: model.messages.count) { withAnimation(Theme.spring) { scrolled = false; briefOpen = false }; scroll(proxy) }
            // Drafting folds a brief opened by a tap, as on the website, so the reply has room.
            .onChange(of: model.thinking) { _, now in
                if now { withAnimation(Theme.spring) { briefOpen = false } }
                scroll(proxy)
            }
            // A widget is the answer: put the keyboard away so it doesn't cover the widget's button.
            .onChange(of: model.ui != nil) { _, shown in if shown { focused = false } }
            .onChange(of: recapOpened) {
                Task { @MainActor in
                    await Task.yield()
                    if reduceMotion { proxy.scrollTo("end", anchor: .bottom) } else { withAnimation(Theme.spring) { proxy.scrollTo("end", anchor: .bottom) } }
                }
            }
            .onAppear { if !model.messages.isEmpty { scroll(proxy, animated: false) } }
        }
    }

    /// To the bottom of the chat; a new widget stops with its top just under the brief instead, so its first row
    /// isn't hidden (a short one is all in view either way).
    func scroll(_ proxy: ScrollViewProxy, animated: Bool = true) {
        let widget = model.ui != nil && !model.thinking
        let go = { if widget { proxy.scrollTo("widget-\(model.messages.count)", anchor: .top) } else { proxy.scrollTo("end", anchor: .bottom) } }
        // After the new rows are laid out.
        Task { @MainActor in
            await Task.yield()
            if animated { withAnimation(Theme.spring) { go() } } else { go() }
        }
    }

    var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Where are we\nflying next?")
                .font(.system(size: 34, weight: .semibold)).tracking(-0.6).foregroundStyle(Theme.ink)
                .accessibilityIdentifier("plannerHeading")
                .padding(.horizontal, 4)

            // Bento: the AI does it all on the big tile; beside it, adding the trip yourself and a shortcut
            // (QA F-68: "+" offers both ways, with the AI or by hand).
            HStack(spacing: 10) {
                Button { focused = true } label: {
                    tile(icon: "sparkles", title: String(localized: "Plan it\nfor me"), detail: String(localized: "Tell me the dream, I do the rest"), big: true)
                        .background(LinearGradient(colors: [PlaneMascot.body1, Theme.blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(alignment: .topTrailing) {
                            PlaneMascot(mood: .wave, size: 150).rotationEffect(.degrees(-8)).offset(x: 16, y: 30).allowsHitTesting(false)
                        }
                        .clipShape(.rect(cornerRadius: 28))
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("planForMe")
                // "Use my miles" is hidden until the planner can really search award seats (travel #83).
                VStack(spacing: 10) {
                    Button { manual = true } label: {
                        tile(icon: "square.and.pencil", title: String(localized: "Add it myself"), detail: String(localized: "Dates, places and bookings by hand"))
                            .background(.white.opacity(0.9), in: .rect(cornerRadius: 28))
                    }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("manualTrip")
                    shortcut("beach.umbrella.fill", String(localized: "Weekend getaway"), String(localized: "2–3 days, close by"), [Color(hex: 0xFFE58A), PlaneMascot.sun], ask: String(localized: "A weekend getaway close to home"))
                }
            }
            .frame(height: 300)

            Text("Ideas to start").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                .padding(.top, 6).padding(.horizontal, 4)
            VStack(spacing: 8) {
                ForEach(ideas, id: \.text) { idea in
                    Button { suggest(idea.text) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: idea.icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(idea.tint)
                                .frame(width: 34, height: 34).background(idea.tint.opacity(0.14), in: .circle)
                            Text(idea.text).font(.system(size: 15)).foregroundStyle(Theme.ink.opacity(0.85))
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted.opacity(0.6))
                        }
                        .padding(.leading, 8).padding(.trailing, 16).frame(height: 50)
                        .background(.white.opacity(0.9), in: .capsule)
                        .shadow(color: Color(hex: 0x14284F).opacity(0.05), radius: 8, y: 2)
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel(idea.text)
                }
            }
        }
        .padding(.top, 8)
    }

    func tile(icon: String, title: String, detail: String, big: Bool = false) -> some View {
        VStack(alignment: .leading) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(big ? .white : Theme.ink)
                .frame(width: 36, height: 36).background(.white.opacity(big ? 0.25 : 0.55), in: .circle)
            Spacer()
            Text(title).font(.system(size: big ? 26 : 17, weight: .semibold)).lineSpacing(-2)
                .foregroundStyle(big ? .white : Theme.ink).multilineTextAlignment(.leading)
            Text(detail).font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(big ? .white.opacity(0.85) : Theme.ink.opacity(0.6)).multilineTextAlignment(.leading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    func shortcut(_ icon: String, _ title: String, _ detail: String, _ colors: [Color], ask: String) -> some View {
        Button { suggest(ask) } label: {
            tile(icon: icon, title: title, detail: detail)
                .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 28))
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("shortcut-\(title)")
    }

    /// The onboarding's morning sky, kept while the planner is still empty.
    var sky: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(hex: 0xCFE3FF), Color(hex: 0xE6F0FF), Theme.paper], startPoint: .top, endPoint: .center)
            SkyClouds().frame(height: 260).opacity(0.8)
        }
    }

    /// While the AI drafts: the plane flying (still with Reduce Motion), "Drafting your trip…" and the days done.
    var drafting: some View {
        HStack(spacing: 12) {
            PlaneMascot(mood: .fly, size: 76)
            VStack(alignment: .leading, spacing: 4) {
                Text("Drafting your trip…").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                if let p = model.progress, p.total > 0 {
                    Text("\(min(p.done, p.total)) of \(p.total) days").font(.system(size: 13).monospacedDigit()).foregroundStyle(Theme.muted)
                        .contentTransition(.numericText())
                    ProgressView(value: Double(min(p.done, p.total)), total: Double(p.total))
                        .tint(Theme.blue).frame(width: 120)
                } else {
                    typing
                }
            }
        }
        .padding(.vertical, 6).padding(.leading, 4).padding(.trailing, 16)
        .background(.white, in: .rect(cornerRadius: 22))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("plannerDrafting")
        .transition(.scale(scale: 0.8, anchor: .bottomLeading).combined(with: .opacity))
    }

    var typing: some View {
        HStack(spacing: 6) {
            ForEach(0..<3) { i in
                Circle().fill(Theme.muted).frame(width: 7, height: 7)
                    .phaseAnimator([0.3, 1]) { c, p in c.opacity(p) } animation: { _ in .easeInOut(duration: 0.5).delay(Double(i) * 0.15) }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    func bubble(_ m: ChatMessage, _ n: Int) -> some View {
        let mine = m.role == "user"
        let text = Text(LocalizedStringKey(m.content))
            .font(Theme.body)
            .foregroundStyle(mine ? .white : Theme.ink)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(mine ? Theme.blue : .white, in: .rect(cornerRadius: 18))
        if mine {
            // Your own line: a tap shows "Edit answer" under it, a long press offers it in a menu.
            text
                .opacity(editing == m.id ? 0.55 : 1)
                .contentShape(.rect(cornerRadius: 18))
                .onTapGesture { guard !model.thinking, editing == nil else { return }; withAnimation(Theme.spring) { tapped = tapped == m.id ? nil : m.id } }
                .contextMenu {
                    Button("Edit answer", systemImage: "pencil") { startEdit(m) }.disabled(model.thinking)
                    Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = m.content }
                }
                .accessibilityIdentifier("myBubble-\(n)")
                .accessibilityAction(named: Text("Edit answer")) { startEdit(m) }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 40)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            text
                .textSelection(.enabled)
                .accessibilityIdentifier("bubble-\(n)")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 40)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    func startEdit(_ m: ChatMessage) {
        guard !model.thinking else { return }
        withAnimation(Theme.spring) { tapped = nil; editing = m.id; editWords = m.content }
    }

    func stopEdit() { withAnimation(Theme.spring) { editing = nil; editWords = "" } }

    /// Under your own line: the "Edit answer" button after a tap, then the editor. A widget answer shows the same
    /// widget again, filled in with what you picked; a typed line becomes a text field.
    @ViewBuilder
    func editor(_ m: ChatMessage) -> some View {
        if editing == m.id {
            if let a = model.answered[m.id.uuidString] {
                VStack(alignment: .leading, spacing: 8) {
                    widget(a.ui.prefilled(with: a.answer)) { line, answer in
                        stopEdit()
                        if let answer {
                            Task { await model.editAnswer(m.id, line: line, answer: answer, ui: a.ui) }
                        } else {
                            Task { await model.editText(m.id, to: line) }
                        }
                    }
                    .id("edit-\(m.id)")
                    cancelEdit
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("answerEditor")
                .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Your message", text: $editWords, axis: .vertical)
                        .lineLimit(1...5)
                        .padding(12)
                        .background(.white, in: .rect(cornerRadius: 14))
                        .accessibilityIdentifier("editText")
                    if model.messages.last?.id != m.id {
                        Label("Messages after this one are removed and the planner picks up from here.", systemImage: "exclamationmark.triangle")
                            .font(Theme.small).foregroundStyle(Theme.orange)
                    }
                    HStack {
                        cancelEdit
                        Spacer()
                        Button("Save") {
                            let words = editWords
                            stopEdit()
                            Task { await model.editText(m.id, to: words) }
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(editWords.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || editWords == m.content)
                        .accessibilityIdentifier("editSave")
                    }
                }
                .padding(.leading, 40)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        } else if tapped == m.id {
            Button { startEdit(m) } label: {
                Label("Edit answer", systemImage: "pencil").font(.system(size: 14, weight: .semibold))
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("editAnswer")
            .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .topTrailing)))
        }
    }

    var cancelEdit: some View {
        Button("Cancel", role: .cancel) { stopEdit() }
            .font(.system(size: 15, weight: .medium))
            .accessibilityIdentifier("editCancel")
    }

    var inputBar: some View {
        HStack(spacing: 10) {
            TextField(model.messages.isEmpty ? "New York, Orlando, Lisbon…" : "Reply", text: textBinding, axis: .vertical)
                .lineLimit(1...4)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit { send(text) }
                .disabled(model.thinking)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .accessibilityIdentifier("plannerField")
            Button { send(text) } label: {
                Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 36, height: 36).background(text.isEmpty ? Theme.line : Theme.blue, in: .circle)
            }
            .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || model.thinking)
            .padding(.trailing, 6)
            .accessibilityIdentifier("plannerSend")
        }
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    /// A ready-made line: from Home it waits in the composer to be edited.
    func suggest(_ s: String) {
        guard pushed else { send(s); return }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { text = s; focused = true } else { starter = s }
    }

    func send(_ s: String) {
        let q = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !model.thinking else { return }
        focused = false
        text = ""
        Task { if !(await model.send(q)) && text.isEmpty { text = q } }
    }

    /// A widget tap or a brief chip: the readable line goes in the chat, the value with it. Nothing goes back
    /// in the text field when it fails; the widget stays to tap again.
    func reply(_ line: String, answer: PlanAnswer? = nil, edit: String? = nil) {
        guard !model.thinking else { return }
        Task { _ = await model.send(line, answer: answer, edit: edit) }
    }

    // MARK: Trip brief (W1) and widgets (W3, W4, W6)

    /// What the AI knows so far, one chip per topic: ✓ known, ✎ assumed, – skipped, ? not asked yet.
    /// Tapping a chip asks that question again.
    func briefBar(_ b: PlanBrief) -> some View {
        // The chips wrap onto more lines, as on the website, so every topic stays in view however long "Who" gets.
        HStack(alignment: .top, spacing: 0) {
            Flow(spacing: 6) {
                ForEach(b.items) { item in
                    Button { reply(String(localized: "Change: \(item.title)"), edit: item.topic) } label: { briefChip(item) }
                        .buttonStyle(.press)
                        .disabled(model.thinking)
                        .accessibilityIdentifier("brief-\(item.topic)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 8)
            if briefFolded {
                Button { withAnimation(Theme.spring) { briefOpen = false } } label: {
                    Image(systemName: "chevron.up").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.muted)
                        .frame(width: 36, height: 36).contentShape(.rect)
                }
                .buttonStyle(.press)
                .padding(.trailing, 8)
                .accessibilityLabel("Fold the trip brief")
                .accessibilityIdentifier("plannerBriefFold")
            }
        }
        .background(.bar)
        // A container, so each chip keeps its own brief-<topic> identifier.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plannerBrief")
    }

    /// The brief folds to one line while a widget is open, the days are drafted or the chat was scrolled,
    /// so it doesn't cover the chat (travel #121).
    var briefFolded: Bool { model.ui != nil || model.thinking || scrolled }

    /// "Trip brief · 4/7 ✓ · 2 people · Orlando · Oct 2027…": one line; a tap shows every chip again.
    func foldedBrief(_ b: PlanBrief) -> some View {
        let done = b.items.filter { $0.state != "unknown" }
        let line = done.map { $0.label.isEmpty || $0.label == "–" ? $0.title : $0.label }.joined(separator: " · ")
        return Button { withAnimation(Theme.spring) { briefOpen = true } } label: {
            HStack(spacing: 8) {
                Text("Trip brief").font(.system(size: 11.5, weight: .bold)).tracking(0.6).textCase(.uppercase).foregroundStyle(Theme.muted)
                HStack(spacing: 2) {
                    Text(verbatim: "\(done.count)/\(b.items.count)").monospacedDigit()
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy))
                }
                .font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.blue)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Theme.blue.opacity(0.1), in: .capsule)
                Text(verbatim: line).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.8)).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 16).frame(height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(.bar)
        .accessibilityLabel(Text(verbatim: String(localized: "Trip brief") + ", \(done.count)/\(b.items.count): \(line)"))
        .accessibilityHint("Show the trip brief")
        .accessibilityIdentifier("plannerBriefFolded")
    }

    func briefChip(_ item: BriefItem) -> some View {
        let label = item.label.isEmpty ? item.title : item.label
        let style: (mark: String, text: String, tint: Color) = switch item.state {
        case "known": ("✓", label, Theme.blue)
        case "assumed": ("✎", label, Theme.orange)
        case "skipped": ("–", item.title, Theme.muted)
        // Must-sees while the cards are up: "📍 2 + picking…".
        case "picking": ("📍", label, Theme.blue)
        default: ("?", item.title, Theme.muted)
        }
        let tint = style.tint
        let dashed = item.state == "assumed" || item.state == "unknown" || item.state == "picking"
        return HStack(spacing: 5) {
            Text(verbatim: style.mark).font(.system(size: 13, weight: .bold))
            Text(verbatim: style.text).font(.system(size: 13, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(item.state == "known" ? Theme.ink : tint)
        .padding(.horizontal, 11).padding(.vertical, 7)
        .background(item.state == "known" ? Theme.soft : .white.opacity(0.9), in: .capsule)
        .overlay(Capsule().strokeBorder(tint.opacity(dashed ? 0.7 : 0.3), style: StrokeStyle(lineWidth: 1, dash: dashed ? [4, 3] : [])))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(item.title): \(item.state == "unknown" || item.state == "skipped" ? "–" : label)"))
        .accessibilityHint("Change")
    }

    @ViewBuilder
    func widget(_ ui: PlanUI, done: @escaping (String, PlanAnswer?) -> Void) -> some View {
        switch ui {
        case .who(let p): WhoWidget(props: p) { done($0, $1) }
        case .when(let p): WhenWidget(props: p) { done($0, $1) }
        case .budget(let p): BudgetWidget(props: p) { done($0, $1) }
        case .compare(let p): CompareWidget(props: p) { done($0, $1) }
        case .tiles(let p): TilesWidget(props: p) { done($0, $1) }
        case .mustPick(let p):
            MustPickWidget(props: p, search: { q in (try? await service.plannerMustSeeSearch(destination: p.destination, query: q)) ?? [] }) { done($0, $1) }
        case .mustCards(let p): MustCardsWidget(props: p, onRecap: { recapOpened += 1 }) { done($0, $1) }
        }
    }

    // MARK: Plan

    struct Pin: Identifiable { var id: String; var n: Int; var name: String; var kind: ItemKind; var coord: CLLocationCoordinate2D }

    func pins(_ d: PlanDraft) -> [Pin] {
        var out: [Pin] = []
        for (di, day) in d.days.enumerated() where dayFilter == nil || dayFilter == di {
            for (pi, p) in day.places.enumerated() {
                if let lat = p.lat, let lng = p.lng {
                    out.append(Pin(id: "\(di)-\(pi)", n: pi + 1, name: p.name, kind: ItemKind(rawValue: p.kind) ?? .activity, coord: CLLocationCoordinate2D(latitude: lat, longitude: lng)))
                }
            }
        }
        return out
    }

    @ViewBuilder
    var planView: some View {
        if let d = model.draft {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ErrorBanner(message: $model.error).padding(.horizontal, -16)
                    summary(d)
                    if !d.goals.isEmpty { concierge(d) }
                    map(d)
                    dayChips(d)
                    ForEach(Array(d.days.enumerated()), id: \.offset) { di, day in
                        if dayFilter == nil || dayFilter == di { daySection(di, day) }
                    }
                    Text("Costs are the AI's estimates for activities and food, not prices from the places. Places become ideas on the trip; confirm them later.")
                        .font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
                .padding(16)
            }
        }
    }

    func summary(_ d: PlanDraft) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(d.title.isEmpty ? d.destination : d.title).font(Theme.display(24)).foregroundStyle(Theme.ink)
                .accessibilityIdentifier("planTitle")
            Text([d.destination, d.startDate == nil && d.month == nil ? "" : d.dates, d.travelers.map { String(localized: "\($0) travellers") } ?? ""]
                .filter { !$0.isEmpty }.joined(separator: " · "))
                .font(Theme.small).foregroundStyle(Theme.muted)
            let tags = [d.pace?.capitalized, d.kids.isEmpty ? nil : String(localized: "With \(d.kids)")].compactMap { $0 } + d.interests.prefix(4).map { $0.capitalized }
            if !tags.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) { ForEach(tags, id: \.self) { Badge(verbatim: $0, color: Theme.blue) } }
                }
                .scrollIndicators(.hidden)
            }
            Divider().padding(.vertical, 2)
            let total = d.estimatedTotal
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Estimated").font(Theme.small).foregroundStyle(Theme.muted)
                    Text(Fmt.money(total, d.currency)).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink).contentTransition(.numericText())
                }
                Spacer()
                if let b = d.budgetBrl, b > 0 {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Budget").font(Theme.small).foregroundStyle(Theme.muted)
                        Text(Fmt.money(b, d.currency)).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                    }
                }
            }
            if let b = d.budgetBrl, b > 0 {
                let over = total > b
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.line)
                        Capsule().fill(over ? Theme.orange : Theme.green).frame(width: g.size.width * min(1, total / b))
                    }
                }
                .frame(height: 8)
                Text(over ? "About \(Fmt.money(total - b, d.currency)) over budget. Ask the AI for cheaper picks." : "\(Fmt.money(b - total, d.currency)) left for everything else.")
                    .font(.system(size: 13)).foregroundStyle(over ? Theme.orange : Theme.muted)
            }
        }
        .card()
    }

    /// What the AI Concierge starts looking for as soon as the trip is created.
    func concierge(_ d: PlanDraft) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("The AI Concierge will search for", systemImage: "sparkles")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.blue)
            ForEach(Array(d.goals.enumerated()), id: \.offset) { _, g in
                let kind = GoalKind(rawValue: g.kind) ?? .custom
                HStack(spacing: 10) {
                    GoalIcon(kind: kind, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(g.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                        if !g.prompt.isEmpty { Text(g.prompt).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(2) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Text("Real places near you, ranked by fit, ready on the trip's AI Concierge page.")
                .font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
        .accessibilityIdentifier("plannerConcierge")
    }

    func map(_ d: PlanDraft) -> some View {
        let p = pins(d)
        return Map(position: $camera) {
            ForEach(p) { pin in
                Annotation(pin.name, coordinate: pin.coord, anchor: .bottom) {
                    ZStack {
                        Circle().fill(Theme.color(for: pin.kind)).frame(width: 30, height: 30)
                            .overlay(Circle().stroke(.white, lineWidth: 3))
                            .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                        Text(verbatim: "\(pin.n)").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    }
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .frame(height: 240)
        .clipShape(.rect(cornerRadius: Theme.rLg))
        .overlay {
            if p.isEmpty {
                Label(model.locating ? "Finding the places on the map…" : "No map positions yet", systemImage: model.locating ? "location.magnifyingglass" : "mappin.slash")
                    .font(.system(size: 14, weight: .medium))
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .glassEffect(.regular, in: .capsule)
            }
        }
        .onChange(of: p.map(\.id).joined(separator: ",")) { withAnimation(.smooth(duration: 0.8)) { camera = .automatic } }
        .accessibilityIdentifier("planMap")
    }

    func dayChips(_ d: PlanDraft) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(String(localized: "All days"), on: dayFilter == nil) { dayFilter = nil }
                ForEach(d.days.indices, id: \.self) { i in chip(String(localized: "Day \(i + 1)"), on: dayFilter == i) { dayFilter = i } }
            }
        }
        .scrollIndicators(.hidden)
    }

    func chip(_ t: String, on: Bool, tap: @escaping () -> Void) -> some View {
        Button { withAnimation(Theme.spring) { tap() } } label: {
            Text(t).font(.system(size: 14, weight: .semibold)).foregroundStyle(on ? .white : Theme.ink)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(on ? Theme.blue : .clear, in: .capsule)
                .glassEffect(on ? .identity : .regular.interactive(), in: .capsule)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("dayChip-\(t)")
    }

    func daySection(_ di: Int, _ day: PlanDay) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("DAY \(di + 1)").font(Theme.badge).kerning(0.4).foregroundStyle(Theme.blue)
                if day.date != nil { Text(Fmt.weekdayDate(day.date)).font(Theme.small).foregroundStyle(Theme.muted) }
            }
            if !day.title.isEmpty { Text(day.title).font(Theme.title).foregroundStyle(Theme.ink) }
            if day.places.isEmpty { Text("Nothing planned. Ask the AI to add something.").font(Theme.small).foregroundStyle(Theme.muted) }
            ForEach(Array(day.places.enumerated()), id: \.offset) { pi, p in placeRow(di, pi, p) }
        }
        .card()
        .accessibilityIdentifier("planDay-\(di + 1)")
    }

    func placeRow(_ di: Int, _ pi: Int, _ p: PlanPlace) -> some View {
        let info = model.info[PlannerModel.key(p)]
        return HStack(alignment: .top, spacing: 12) {
            // The photo (or the kind's icon) and the name open the place card: photo, stars, hours and links.
            let open = { opened = PlaceSheet(id: "\(di)-\(pi)", place: p, info: info) }
            HStack(alignment: .top, spacing: 12) {
                    Button(action: open) { PlaceThumb(place: p, info: info, service: service) }
                        .buttonStyle(.press)
                        .accessibilityLabel(Text("Details for \(p.name)"))
                        .accessibilityIdentifier("placeCard-\(di + 1)-\(pi + 1)")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            MealLabel.pill(p.meal)
                            if let m = p.must { mustBadge(m) }
                        }
                        RatingLine(info: info)
                        let meta = [p.time.map { Fmt.time($0) }, p.area.isEmpty ? nil : p.area, p.durationMin.map(duration)].compactMap { $0 }
                        if !meta.isEmpty { Text(meta.joined(separator: " · ")).font(Theme.small).foregroundStyle(Theme.muted) }
                        if !p.why.isEmpty { Text(p.why).font(.system(size: 14)).foregroundStyle(Theme.muted).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true) }
                    }
            }
            .contentShape(.rect)
            .onTapGesture(perform: open)
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 8) {
                if let c = p.estCostBrl { Text(c == 0 ? String(localized: "Free") : Fmt.money(c, model.draft?.currency)).font(.system(size: 14, weight: .semibold)).foregroundStyle(c == 0 ? Theme.green : Theme.ink) }
                Menu { placeActions(di, pi, p) } label: {
                    Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.muted)
                        .frame(width: 32, height: 28).contentShape(.rect)
                        .accessibilityLabel("More for \(p.name)")
                        .accessibilityIdentifier("placeMenu-\(di + 1)-\(pi + 1)")
                }
                .accessibilityIdentifier("placeMenu-\(di + 1)-\(pi + 1)")
            }
        }
        // Keep the name, 📌 / ♥ badge and cost reachable one by one; the context menu would otherwise fold the row into one element.
        .accessibilityElement(children: .contain)
        .contentShape(.rect)
        .contextMenu { placeActions(di, pi, p) }
    }

    /// 📌 Yours / ♥ Liked on a place the person picked in the must-see step; the server makes sure it stays in the days.
    func mustBadge(_ m: String) -> some View {
        let pin = m == "pin"
        let word = model.mustLabels[pin ? "yours" : "liked"]
        return Text(verbatim: (pin ? "📌" : "♥") + (word.isEmpty ? "" : " " + word))
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(pin ? .white : Theme.red)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(pin ? Theme.ink : Theme.red.opacity(0.1), in: .capsule)
            .accessibilityIdentifier(pin ? "mustBadgePin" : "mustBadgeLike")
    }

    @ViewBuilder
    func placeActions(_ di: Int, _ pi: Int, _ p: PlanPlace) -> some View {
        Button("Details", systemImage: "info.circle") { opened = PlaceSheet(id: "\(di)-\(pi)", place: p, info: model.info[PlannerModel.key(p)]) }
        Button("Swap for something else", systemImage: "arrow.triangle.2.circlepath") {
            withAnimation(Theme.spring) { tab = .chat }
            send(String(localized: "Swap \(p.name) on day \(di + 1) for something else."))
        }
        Button("Remove", systemImage: "trash", role: .destructive) { model.remove(day: di, place: pi) }
    }

    func duration(_ m: Int) -> String { m < 60 ? String(localized: "\(m) min") : m % 60 == 0 ? String(localized: "\(m / 60) h") : String(localized: "\(m / 60) h \(m % 60)") }

    var createBar: some View {
        let n = model.draft?.placeCount ?? 0
        return Button {
            Task {
                if let id = await model.create() { dismiss(); created(id) }
            }
        } label: {
            HStack(spacing: 8) {
                if model.creating { ProgressView().tint(.white) } else { Image(systemName: "checkmark.circle.fill") }
                Text(model.creating ? "Creating the trip…" : "Create trip with \(n) places").font(.system(size: 17, weight: .semibold))
            }
        }
        .disabled(model.creating || n == 0)
        .accessibilityIdentifier("createPlannedTrip")
    }
}

/// "Pick all that apply": tick boxes for the planner's question, an Other box that opens a short text field,
/// and Continue, which sends the picks as one answer ("Shopping, Attractions, Other: a Broadway show").
struct Picks: View {
    var options: [String]
    var send: (String) -> Void
    @State private var picked: [String] = []
    @State private var other = false
    @State private var otherText = ""
    @FocusState private var otherFocused: Bool

    var answer: [String] {
        let o = otherText.trimmingCharacters(in: .whitespacesAndNewlines)
        return picked + (other && !o.isEmpty ? [String(localized: "Other: \(o)")] : [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pick all that apply").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.muted)
            Flow(spacing: 8) {
                ForEach(options, id: \.self) { o in
                    box(o, on: picked.contains(o)) {
                        if let i = picked.firstIndex(of: o) { picked.remove(at: i) } else { picked.append(o) }
                    }
                    .accessibilityIdentifier("pick-\(o)")
                }
                box(String(localized: "Other"), on: other) {
                    other.toggle()
                    otherFocused = other
                }
                .accessibilityIdentifier("pick-Other")
            }
            if other {
                TextField("Tell me in a few words, e.g. jazz clubs", text: $otherText)
                    .focused($otherFocused)
                    .submitLabel(.done)
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .background(.white, in: .rect(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.blue.opacity(0.4), lineWidth: 1))
                    .accessibilityLabel("Something else")
                    .accessibilityIdentifier("pickOtherText")
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            Button { send(answer.joined(separator: ", ")) } label: {
                Text(answer.count > 1 ? "Continue with \(answer.count)" : "Continue")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(.glassProminent)
            .disabled(answer.isEmpty)
            .accessibilityIdentifier("picksContinue")
        }
        .animation(Theme.spring, value: picked)
        .animation(Theme.spring, value: other)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pick all that apply")
    }

    func box(_ title: String, on: Bool, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 7) {
                Image(systemName: on ? "checkmark.square.fill" : "square")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(on ? Theme.blue : Theme.muted)
                    .contentTransition(.symbolEffect(.replace))
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(on ? Theme.soft : .white.opacity(0.9), in: .capsule)
            .overlay(Capsule().stroke(on ? Theme.blue.opacity(0.5) : Theme.line, lineWidth: 1))
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(on ? [.isSelected] : [])
        .accessibilityValue(on ? "Ticked" : "Not ticked")
    }
}

/// Lays its children out in rows, wrapping to the next line when a row is full.
struct Flow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for i in row.items {
                let size = fitted(subviews[i], width: bounds.width)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    /// Its natural size, or as wide as a row at most, so a long label truncates instead of running off the side.
    func fitted(_ view: LayoutSubview, width: CGFloat) -> CGSize {
        let natural = view.sizeThatFits(.unspecified)
        return natural.width <= width ? natural : view.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for i in subviews.indices {
            let size = fitted(subviews[i], width: width)
            if !rows[rows.count - 1].items.isEmpty && rows[rows.count - 1].width + spacing + size.width > width { rows.append(Row()) }
            var r = rows[rows.count - 1]
            r.width += (r.items.isEmpty ? 0 : spacing) + size.width
            r.height = max(r.height, size.height)
            r.items.append(i)
            rows[rows.count - 1] = r
        }
        return rows
    }
}
