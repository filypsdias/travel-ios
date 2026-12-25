import SwiftUI
import TravelKit

/// The trip wardrobe, opened from the Packing list: the person's own clothes, and an outfit for each day.
/// Nobody else on the trip sees it.
enum WardrobeStep: Hashable {
    case how
    case form(WardrobeItem?, Data?)
    case read(Int)
    case plan(Int?)
    case result(Int)
    case done(plan: Int, added: Int)
}

@MainActor @Observable
final class WardrobeModel {
    let trip: TripModel
    var data: Wardrobe?
    var path: [WardrobeStep] = []
    var error: String?
    /// Only while this is open: photos of someone's clothes aren't saved on the phone.
    @ObservationIgnored private var photos: [String: UIImage] = [:]

    init(trip: TripModel) { self.trip = trip }

    var service: any TravelService { trip.service }
    var travellers: [Traveller] { trip.full?.travellers ?? [] }

    func load() async {
        do {
            let w = try await service.wardrobe(trip: trip.id)
            withAnimation(Theme.spring) { data = w; error = nil }
        } catch { if !Task.isCancelled { withAnimation { self.error = Self.say(error) } } }
    }

    func photo(_ path: String?) async -> UIImage? {
        guard let path else { return nil }
        if let known = photos[path] { return known }
        guard let d = try? await service.clothesPhoto(path), let image = UIImage(data: d) else { return nil }
        photos[path] = image
        return image
    }

    func put(_ item: WardrobeItem) {
        if let i = data?.items.firstIndex(where: { $0.id == item.id }) { data?.items[i] = item } else { data?.items.append(item) }
    }

    func seePlans() async {
        if let ask = PlanGate.shared.ask, await ask(PlanNeed(code: "plan_required", feature: "wardrobe", tripId: trip.id)) { await load() }
    }

    /// The packing list changed on the server: show it behind this too.
    func packed(_ r: OutfitPacked) {
        withAnimation(Theme.spring) { trip.full?.tasks = r.tasks; data?.put(r.plan) }
    }

    static func say(_ error: Error) -> String {
        switch (error as? APIError)?.reason {
        case "photo_unreadable": return String(localized: "That photo couldn't be read. Choose another one.")
        case "photo_too_large": return String(localized: "The photo is too large.")
        case "wardrobe_full": return String(localized: "Your wardrobe is full. Remove something first.")
        case "ai_failed": return String(localized: "The AI didn't answer this time.")
        default: return error.localizedDescription
        }
    }
}

struct WardrobeView: View {
    @State private var model: WardrobeModel
    @Environment(\.dismiss) private var dismiss

    /// Where "back to the packing list" goes when this wasn't opened from that list.
    var openPacking: (() -> Void)?

    init(trip: TripModel, openPacking: (() -> Void)? = nil) {
        _model = State(initialValue: WardrobeModel(trip: trip))
        self.openPacking = openPacking
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            WardrobeHome(model: model)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("closeWardrobe")
                    }
                }
                .navigationDestination(for: WardrobeStep.self) { screen($0) }
        }
        .task { await model.load() }
    }

    @ViewBuilder private func screen(_ step: WardrobeStep) -> some View {
        switch step {
        case .how: WardrobeHow(keepDays: model.data?.keepDays ?? 30)
        case .form(let item, let jpeg): ClothesForm(model: model, item: item, jpeg: jpeg)
        case .read(let id): ClothesReading(model: model, id: id)
        case .plan(let who): OutfitForm(model: model, first: who)
        case .result(let id):
            if let plan = model.data?.plans.first(where: { $0.id == id }) { OutfitResult(model: model, plan: plan) }
        case .done(let id, let added):
            if let plan = model.data?.plans.first(where: { $0.id == id }) { OutfitDone(model: model, plan: plan, added: added) { dismiss(); openPacking?() } }
        }
    }
}

// MARK: - Home

private struct WardrobeHome: View {
    @Bindable var model: WardrobeModel
    @State private var confirmAll = false
    @State private var clearing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let data = model.data {
                    if data.allowed { planButton } else { WardrobePreview { Task { await model.seePlans() } } }
                    ForEach(data.plans) { planRow($0) }
                    clothes(data)
                } else if let error = model.error {
                    VStack(spacing: 14) {
                        Text(error).font(Theme.body).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                        Button("Try again") { model.error = nil; Task { await model.load() } }.buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 60)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 80)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .screenBackground()
        .navigationTitle("Trip wardrobe")
        .navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .top) { if model.data != nil { ErrorBanner(message: $model.error) } }
    }

    private var planButton: some View {
        Button { model.path.append(.plan(nil)) } label: { Label("Plan outfits", systemImage: "calendar").frame(maxWidth: .infinity) }
            .buttonStyle(.glassProminent).tint(Theme.blue).controlSize(.large)
            .accessibilityIdentifier("planOutfits")
    }

    private func planRow(_ plan: OutfitPlan) -> some View {
        Button { model.path.append(.result(plan.id)) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(plan.traveller)'s outfits").font(Theme.title).foregroundStyle(Theme.ink)
                    if plan.stale == true {
                        Text("The trip's dates changed since. Make the outfits again to match.").font(Theme.small).foregroundStyle(Theme.muted)
                    } else {
                        Text(verbatim: Fmt.range(plan.days.first?.date, plan.days.last?.date)).font(Theme.small).foregroundStyle(Theme.muted)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            }
            .card()
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("outfits-\(plan.travellerId)")
    }

    @ViewBuilder private func clothes(_ data: Wardrobe) -> some View {
        SectionTitle(title: "Your wardrobe")
        VStack(alignment: .leading, spacing: 16) {
            if data.items.isEmpty {
                VStack(spacing: 8) {
                    ClothesIcon(kind: .top, size: 32).foregroundStyle(Theme.blue)
                    Text("No clothes added yet").font(Theme.title).foregroundStyle(Theme.ink)
                    Text("Photos of your clothes make the outfits yours. You can also get ideas without photos.")
                        .font(Theme.small).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 12)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 12, alignment: .top)], spacing: 16) {
                    ForEach(data.items) { piece($0) }
                }
            }
            ClothesPhotoButtons { model.path.append(.form(nil, $0)) }
            Button { model.path.append(.form(nil, nil)) } label: { Text("Add without a photo").frame(maxWidth: .infinity, minHeight: 36) }
                .accessibilityIdentifier("addWithoutPhoto")
            Text("One piece at a time, in daylight, on a plain background. Keep faces and documents out of the photo.")
                .font(.system(size: 13)).foregroundStyle(Theme.muted)
        }
        .card()
        VStack(alignment: .leading, spacing: 4) {
            Label("Only you can see your wardrobe, not the others on this trip.", systemImage: "lock.fill")
                .font(.system(size: 13)).foregroundStyle(Theme.muted)
            Button { model.path.append(.how) } label: { Text("How photos are used").frame(minHeight: 44) }
                .accessibilityIdentifier("howPhotosAreUsed")
            if !data.items.isEmpty || !data.plans.isEmpty {
                Button(role: .destructive) { confirmAll = true } label: { Text("Remove all clothes and photos").frame(minHeight: 44) }
                    .disabled(clearing)
                    .accessibilityIdentifier("removeAllClothes")
                    .confirmationDialog("Remove all your clothes, photos and outfits, from every trip?", isPresented: $confirmAll, titleVisibility: .visible) {
                        Button("Remove", role: .destructive) { clear() }
                    }
            }
        }
        .font(Theme.small.weight(.medium))
    }

    private func piece(_ item: WardrobeItem) -> some View {
        Button { model.path.append(item.needsReading ? .read(item.id) : .form(item, nil)) } label: {
            VStack(alignment: .leading, spacing: 5) {
                ClothesThumb(model: model, kind: item.kind, photo: item.photo)
                    .overlay(alignment: .topTrailing) {
                        if item.aiState == "failed" || item.aiState == "private" {
                            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 20)).foregroundStyle(.white, Theme.red).padding(6)
                        }
                    }
                Text(item.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(2)
                whose(item).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            .multilineTextAlignment(.leading)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("clothes-\(item.id)")
    }

    private func whose(_ item: WardrobeItem) -> Text {
        if let p = item.person, !p.isEmpty { Text(verbatim: p) } else { Text("Anyone") }
    }

    private func clear() {
        clearing = true
        Task {
            do {
                try await model.service.clearWardrobe()
                withAnimation(Theme.spring) { model.data?.items = []; model.data?.plans = [] }
            } catch { withAnimation { model.error = WardrobeModel.say(error) } }
            clearing = false
        }
    }
}

/// Without a plan that makes outfits: what it looks like, and the plans.
private struct WardrobePreview: View {
    var seePlans: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Match outfits to the weather and your plans").font(Theme.title).foregroundStyle(Theme.ink)
            VStack(alignment: .leading, spacing: 8) {
                Badge(text: "Example", color: Theme.muted)
                Text(verbatim: String(localized: "Park day") + " · 24–30°").font(Theme.body.weight(.semibold)).foregroundStyle(Theme.ink)
                Label("Sunny morning, afternoon showers", systemImage: "cloud.sun.rain.fill").font(Theme.small).foregroundStyle(Theme.muted)
                HStack(spacing: 18) {
                    ForEach([ClothesKind.top, .bottom, .accessory, .layer], id: \.self) { ClothesIcon(kind: $0, size: 26).foregroundStyle(Theme.blue) }
                }
                .padding(.vertical, 4)
                .accessibilityHidden(true)
                Text("T-shirt, shorts, sun hat and a light rain jacket").font(Theme.small).foregroundStyle(Theme.ink)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.soft, in: .rect(cornerRadius: Theme.rSm, style: .continuous))
            Button(action: seePlans) { Text("See plans").frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent).tint(Theme.blue).controlSize(.large)
                .accessibilityIdentifier("wardrobePlans")
            Text("Adding clothes and packing by hand stays free.").font(.system(size: 13)).foregroundStyle(Theme.muted)
        }
        .card()
    }
}

private struct WardrobeHow: View {
    var keepDays: Int
    var body: some View {
        List {
            row("sparkles", "A photo goes to our AI provider only when you turn that on for it, once, to describe the garment. Outfits are then made from the words, not the picture.")
            row("eye.slash", "A photo that shows a face isn't sent from your phone. If a face or a document is still found, the photo is deleted and you're asked for another one.")
            row("mappin.slash", "The place and time are removed before a photo is stored.")
            row("calendar.badge.clock", "Photos are deleted \(keepDays) days after the trip unless you choose to keep them. You can remove any or all of them here at any time.")
        }
        .navigationTitle("How photos are used")
        .navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label { Text(text).font(Theme.body).foregroundStyle(Theme.ink) } icon: { Image(systemName: symbol).foregroundStyle(Theme.blue) }
            .padding(.vertical, 6)
    }
}

// MARK: - A piece

private struct ClothesForm: View {
    var model: WardrobeModel
    var item: WardrobeItem?
    @State private var jpeg: Data?
    @State private var name: String
    @State private var person: String
    @State private var kind: ClothesKind
    @State private var keep: Bool
    @State private var ai: Bool
    @State private var busy = false
    @State private var error: String?
    @State private var confirm = false
    /// Save was tapped without a name.
    @State private var unnamed = false

    init(model: WardrobeModel, item: WardrobeItem?, jpeg: Data?) {
        self.model = model
        self.item = item
        _jpeg = State(initialValue: jpeg)
        _name = State(initialValue: item?.name ?? "")
        _person = State(initialValue: item?.person ?? "")
        _kind = State(initialValue: item?.kind ?? .top)
        _keep = State(initialValue: item?.keep ?? false)
        _ai = State(initialValue: item?.useAi ?? false)
    }

    private var hasPhoto: Bool { jpeg != nil || item?.photo != nil }
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// The trip's people, and whoever the piece belongs to already.
    private var people: [String] {
        var out: [String] = []
        for n in model.travellers.map(\.name) + [item?.person ?? ""] where !n.isEmpty && !out.contains(n) { out.append(n) }
        return out
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 14) {
                    if hasPhoto { photo.frame(width: 180, height: 180).clipShape(.rect(cornerRadius: Theme.rMd, style: .continuous)) }
                    ClothesPhotoButtons(replacing: hasPhoto) { new in withAnimation { jpeg = new } }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            Section("Name") {
                TextField("Name", text: $name, prompt: Text("Blue T-shirt"))
                    .submitLabel(.done)
                    .onChange(of: name) { _, new in if new.count > Wardrobe.nameLimit { name = String(new.prefix(Wardrobe.nameLimit)) } }
                    .accessibilityIdentifier("clothesName")
                if unnamed && trimmed.isEmpty { Text("Add a name.").font(Theme.small).foregroundStyle(Theme.overage).accessibilityIdentifier("clothesNoName") }
            }
            Section {
                Picker("Belongs to", selection: $person) {
                    Text("Anyone").tag("")
                    ForEach(people, id: \.self) { Text(verbatim: $0).tag($0) }
                }
                Picker("Kind", selection: $kind) {
                    ForEach(ClothesKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
            if hasPhoto {
                Section {
                    Toggle("Let the AI look at this photo", isOn: $ai).accessibilityIdentifier("clothesAi")
                } footer: { Text("Once, to note its colour and warmth. Off: only the name and kind are used.") }
            }
            Section {
                Toggle("Keep after this trip", isOn: $keep).accessibilityIdentifier("clothesKeep")
            } footer: { Text("For your next trips. Otherwise it's deleted \(model.data?.keepDays ?? 30) days after this one.") }
            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").font(Theme.small).foregroundStyle(Theme.red) }
            }
            if let item {
                Section {
                    Button("Remove", role: .destructive) { confirm = true }
                        .accessibilityIdentifier("removeClothes")
                        .confirmationDialog("Remove “\(item.name)” and its photo?", isPresented: $confirm, titleVisibility: .visible) {
                            Button("Remove", role: .destructive) { remove(item) }
                        }
                }
            }
        }
        .disabled(busy)
        .tint(Theme.blue)
        .navigationTitle(item == nil ? "Add a piece" : "Edit piece")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if busy { ProgressView() } else {
                    Button("Save") { if trimmed.isEmpty { withAnimation { unnamed = true } } else { save() } }.accessibilityIdentifier("saveClothes")
                }
            }
        }
    }

    @ViewBuilder private var photo: some View {
        if let jpeg, let image = UIImage(data: jpeg) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            ClothesThumb(model: model, kind: kind, photo: item?.photo)
        }
    }

    private func save() {
        var body: Fields = ["name": .string(trimmed), "person": .string(person), "category": .string(kind.rawValue), "keep": .bool(keep), "use_ai": .bool(hasPhoto && ai)]
        if let jpeg { body["image"] = .string("data:image/jpeg;base64," + jpeg.base64EncodedString()) }
        let send = body
        run {
            let saved: WardrobeItem
            if let item { saved = try await model.service.updateClothes(item.id, send) } else { saved = try await model.service.addClothes(trip: model.trip.id, send) }
            model.put(saved)
            model.path = saved.aiState == "waiting" ? [.read(saved.id)] : []
        }
    }

    private func remove(_ item: WardrobeItem) {
        run {
            try await model.service.removeClothes(item.id)
            model.data?.items.removeAll { $0.id == item.id }
            model.path = []
        }
    }

    private func run(_ op: @escaping @MainActor () async throws -> Void) {
        busy = true; error = nil
        Task {
            do { try await op() } catch { withAnimation { self.error = WardrobeModel.say(error) } }
            busy = false
        }
    }
}

/// The AI looking at one photo, and what to do when it couldn't.
private struct ClothesReading: View {
    var model: WardrobeModel
    var id: Int
    @State private var reading = false
    @State private var error: String?

    private var item: WardrobeItem? { model.data?.items.first { $0.id == id } }

    var body: some View {
        ScrollView {
            if let item {
                VStack(spacing: 18) {
                    ClothesThumb(model: model, kind: item.kind, photo: item.photo).frame(width: 180, height: 180)
                    if item.aiState == "private" {
                        words("That photo was deleted", Text("It seemed to show a face or a document. Take another one of the garment alone."))
                        if let error { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) }
                        choices(item)
                    } else if reading || (item.aiState != "failed" && error == nil) {
                        ProgressView().controlSize(.large)
                        words("Looking at your photo", Text("Noting the colour and how warm it is. This takes a few seconds."))
                            .accessibilityIdentifier("wardrobeWaiting")
                    } else {
                        words("The photo couldn't be read", error.map { Text(verbatim: $0) } ?? Text("The piece is saved, and so is the rest of your wardrobe. A photo in better light may help."))
                        Button { read() } label: { Text("Try again").frame(maxWidth: .infinity) }
                            .buttonStyle(.glassProminent).tint(Theme.blue).controlSize(.large)
                        choices(item)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24).padding(.vertical, 28)
            }
        }
        .screenBackground()
        .navigationTitle(item?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if item?.aiState == "waiting", error == nil { read() } }
    }

    private func words(_ title: LocalizedStringKey, _ text: Text) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
            text.font(Theme.body).foregroundStyle(Theme.muted)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func choices(_ item: WardrobeItem) -> some View {
        ClothesPhotoButtons(replacing: true) { model.path = [.form(item, $0)] }
        Button { without() } label: { Text("Continue without this photo").frame(minHeight: 44) }
            .accessibilityIdentifier("withoutPhoto")
    }

    /// Goes on if the person leaves this screen, and moves on only if they're still here.
    private func read() {
        guard !reading else { return }
        reading = true; error = nil
        Task {
            do {
                let new = try await model.service.readClothes(id)
                withAnimation { model.put(new) }
                if new.aiState == "read", model.path.last == .read(id) { model.path = [] }
            } catch { withAnimation { self.error = WardrobeModel.say(error) } }
            reading = false
        }
    }

    private func without() {
        Task {
            do {
                model.put(try await model.service.updateClothes(id, ["use_ai": false]))
                model.path = []
            } catch { withAnimation { self.error = WardrobeModel.say(error) } }
        }
    }
}

// MARK: - Outfits

private struct OutfitForm: View {
    var model: WardrobeModel
    @State private var who: Int?
    @State private var activities: Set<String> = []
    @State private var mine = true
    @State private var laundry = 5
    @State private var making = false
    @State private var failed: String?
    @State private var ageError: String?

    init(model: WardrobeModel, first: Int?) {
        self.model = model
        let people = model.travellers
        let start = people.first { $0.id == first } ?? model.data?.next(people)
        _who = State(initialValue: start?.id)
        if let old = model.data?.plans.first(where: { $0.travellerId == start?.id }) {
            _activities = State(initialValue: Set(old.activities ?? []))
            _laundry = State(initialValue: old.laundryDays ?? 5)
        }
    }

    private var person: Traveller? { model.travellers.first { $0.id == who } }

    var body: some View {
        Group {
            if making { makingView }
            else if let failed { failedView(failed) }
            else if model.travellers.isEmpty { EmptyState(symbol: "person.2.fill", title: "Who is packing?", text: "Add the travellers in Documents first.").frame(maxHeight: .infinity) }
            else if model.trip.trip?.startDate == nil { EmptyState(symbol: "calendar", title: "Plan outfits", text: "Add the trip's dates first, so each day can have an outfit.").frame(maxHeight: .infinity) }
            else { form }
        }
        .screenBackground()
        .navigationTitle("Plan outfits")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var form: some View {
        Form {
            Section {
                Picker("Who is packing?", selection: $who) {
                    ForEach(model.travellers) { Text(verbatim: $0.name).tag(Optional($0.id)) }
                }
                .accessibilityIdentifier("outfitTraveller")
                if model.trip.canEdit, let person {
                    Picker("Age", selection: Binding(get: { person.age.flatMap { $0 < 18 ? $0 : nil } }, set: { setAge(person.id, $0) })) {
                        Text("Adult").tag(Int?.none)
                        Text("Under 1").tag(Optional(0))
                        ForEach(1..<18, id: \.self) { n in Text("\(n) years").tag(Optional(n)) }
                    }
                    .accessibilityIdentifier("travellerAge")
                }
            } footer: { if let ageError { Text(ageError).foregroundStyle(Theme.red) } }
            Section("What you'll do") {
                Flow(spacing: 8) { ForEach(Wardrobe.activities, id: \.self) { chip($0) } }
                    .padding(.vertical, 4)
            }
            if let person, let fitting = model.data?.fitting(person.name).count, fitting > 0 {
                Section {
                    Toggle("Use my wardrobe", isOn: $mine).accessibilityIdentifier("useWardrobe")
                } footer: { Text("\(fitting) pieces fit this person") }
            }
            Section {
                Stepper(value: $laundry, in: Wardrobe.laundry) {
                    LabeledContent("Days between washes") { Text(verbatim: "\(laundry)").monospacedDigit() }
                }
                .accessibilityIdentifier("laundryDays")
            } footer: {
                Text("The AI gets the age, the days with their weather and plans, and what's written about the clothes. No names, no photos.")
            }
        }
        .tint(Theme.blue)
        .onChange(of: who) { _, new in
            ageError = nil
            guard let old = model.data?.plans.first(where: { $0.travellerId == new }) else { return }
            activities = Set(old.activities ?? []); laundry = old.laundryDays ?? 5
        }
        .bottomAction(on: .form) {
            Button { make(ai: true) } label: { Label("Suggest outfits", systemImage: "sparkles") }
                .disabled(person == nil)
                .accessibilityIdentifier("suggestOutfits")
        }
    }

    private func chip(_ a: String) -> some View {
        let on = activities.contains(a)
        return Button { activities.toggle(a) } label: {
            Text(activityLabel(a)).font(.system(size: 15, weight: .medium))
                .foregroundStyle(on ? Color.white : Theme.ink)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(on ? Theme.blue : Theme.soft, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("activity-\(a)")
    }

    private func activityLabel(_ a: String) -> LocalizedStringKey {
        switch a {
        case "walk": "Lots of walking"
        case "park": "Parks"
        case "pool": "Pool or beach"
        case "dinner": "Nice dinners"
        case "hike": "Hiking"
        default: "Snow"
        }
    }

    private var makingView: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text("Putting the outfits together").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
            Text("Checking the weather, your plans and your clothes. Usually under half a minute.").font(Theme.body).foregroundStyle(Theme.muted)
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("makingOutfits")
    }

    private func failedView(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 34)).foregroundStyle(Theme.orange)
            Text("The outfits couldn't be made").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(verbatim: message).font(Theme.body).foregroundStyle(Theme.muted)
            Button { make(ai: true) } label: { Text("Try again").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(Theme.blue)
            Button { make(ai: false) } label: { Text("Make them without AI").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
                .accessibilityIdentifier("withoutAi")
        }
        .controlSize(.large)
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func setAge(_ id: Int, _ age: Int?) {
        ageError = nil
        Task {
            do {
                let new = try await model.service.setTravellerAge(id, age: age)
                withAnimation { model.trip.full?.travellers = new }
            } catch { withAnimation { ageError = WardrobeModel.say(error) } }
        }
    }

    private func make(ai: Bool) {
        guard let person, !making else { return }
        withAnimation { making = true; failed = nil }
        let useMine = mine && !(model.data?.fitting(person.name).isEmpty ?? true)
        let body: Fields = ["traveller_id": .number(Double(person.id)), "activities": .array(Wardrobe.activities.filter { activities.contains($0) }.map { .string($0) }),
                            "use_wardrobe": .bool(useMine), "laundry_days": .number(Double(laundry)), "ai": .bool(ai)]
        Task {
            do {
                let plan = try await model.service.planOutfits(trip: model.trip.id, body)
                model.data?.put(plan)
                if case .some(.plan(_)) = model.path.last { model.path = [.result(plan.id)] }
            } catch { withAnimation { failed = WardrobeModel.say(error) } }
            making = false
        }
    }
}

private struct OutfitResult: View {
    var model: WardrobeModel
    var plan: OutfitPlan
    @State private var date: String?
    /// Pieces the person unticked, by name: another outfit for a day changes the positions.
    @State private var off: Set<String> = []
    @State private var changing = false
    @State private var packing = false
    @State private var error: String?

    private var day: OutfitDay? { plan.days.first { $0.date == date } ?? plan.days.first }
    private var picked: [Int] { plan.toPack.filter { !off.contains(plan.pack[$0].name) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if plan.stale == true {
                    Label("The trip's dates changed since. Make the outfits again to match.", systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.small).foregroundStyle(Theme.ink)
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.orange.opacity(0.12), in: .rect(cornerRadius: Theme.rMd, style: .continuous))
                }
                days
                if let day { outfit(day) }
                packList
                if plan.source == "rules" {
                    Text("Made from the weather and your plans, without AI.").font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
                Button { model.path = [.plan(plan.travellerId)] } label: { Text("Change and make again").frame(maxWidth: .infinity, minHeight: 44) }
                    .accessibilityIdentifier("changeOutfits")
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .screenBackground()
        .navigationTitle("\(plan.traveller)'s outfits")
        .navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .top) { ErrorBanner(message: $error) }
        .bottomAction {
            if !picked.isEmpty {
                Button { pack() } label: {
                    ZStack {
                        Text("Add \(picked.count) items to Packing").opacity(packing ? 0 : 1)
                        if packing { ProgressView() }
                    }
                }
                .disabled(packing || changing)
                .accessibilityIdentifier("packOutfits")
            }
        }
    }

    private var days: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(plan.days) { d in
                    let on = d.date == day?.date
                    Button { withAnimation(Theme.spring) { date = d.date } } label: {
                        Text(verbatim: Fmt.short(d.date)).font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(on ? Color.white : Theme.ink)
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(on ? Theme.blue : Color.white, in: .capsule)
                    }
                    .buttonStyle(.press)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("outfitTab-\(d.date)")
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.horizontal, -20)
    }

    private func outfit(_ day: OutfitDay) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: day.degrees.map { "\(day.title) · \($0)" } ?? day.title).font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.ink)
                    .accessibilityIdentifier("outfitDay")
                Text(verbatim: day.why).font(Theme.small).foregroundStyle(Theme.muted)
                if day.weather == nil { Text("No forecast yet for this day: based on the usual weather.").font(Theme.small).foregroundStyle(Theme.muted) }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 12, alignment: .top)], alignment: .leading, spacing: 14) {
                ForEach(Array(day.items.enumerated()), id: \.offset) { _, x in
                    let own = model.data?.items.first { $0.id == x.id }
                    VStack(alignment: .leading, spacing: 5) {
                        ClothesThumb(model: model, kind: own?.kind ?? ClothesKind(rawValue: x.kind ?? "") ?? .top, photo: own?.photo)
                        Text(verbatim: x.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(2)
                    }
                }
            }
            .opacity(changing ? 0.4 : 1)
            Button { another(day.date) } label: { Label("Try another outfit", systemImage: "arrow.clockwise").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).controlSize(.large).tint(Theme.blue)
                .disabled(changing || packing)
                .overlay { if changing { ProgressView() } }
                .accessibilityIdentifier("anotherOutfit")
        }
        .card()
    }

    private var packList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Add to packing").font(Theme.title).foregroundStyle(Theme.ink)
            Text("Only what you tick goes on the list.").font(Theme.small).foregroundStyle(Theme.muted)
            ForEach(Array(plan.pack.enumerated()), id: \.offset) { i, x in
                if i > 0 { Divider() }
                packRow(i, x)
            }
        }
        .card()
    }

    private func packRow(_ i: Int, _ x: OutfitPack) -> some View {
        let on = x.onList || !off.contains(x.name)
        return Button { off.toggle(x.name) } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(x.onList ? Theme.muted : on ? Theme.blue : Theme.line)
                Text(verbatim: x.name).font(Theme.body).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if x.onList { Badge(text: x.packed ? "Packed" : "On the list", color: x.packed ? Theme.green : Theme.muted) }
                Text(verbatim: "×\(x.qty)").font(Theme.small).monospacedDigit().foregroundStyle(Theme.muted)
            }
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(x.onList)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("pack-\(i)")
    }

    private func another(_ day: String) {
        changing = true
        Task {
            do {
                let new = try await model.service.anotherOutfit(trip: model.trip.id, plan: plan.id, date: day)
                withAnimation(Theme.spring) { model.data?.put(new) }
            } catch { withAnimation { self.error = WardrobeModel.say(error) } }
            changing = false
        }
    }

    private func pack() {
        packing = true
        let items = picked
        Task {
            do {
                let r = try await model.service.packOutfits(trip: model.trip.id, plan: plan.id, items: items)
                model.packed(r)
                if model.path.last == .result(plan.id) { model.path = [.done(plan: plan.id, added: r.added ?? items.count)] }
            } catch { withAnimation { self.error = WardrobeModel.say(error) } }
            packing = false
        }
    }
}

private struct OutfitDone: View {
    var model: WardrobeModel
    var plan: OutfitPlan
    var added: Int
    var close: () -> Void
    @State private var undone = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 54)).foregroundStyle(Theme.green)
            Text("Packing updated").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
            Group {
                if undone { Text("Taken off the list again.") } else { Text("\(added) items added for \(plan.traveller). Your existing list was kept.") }
            }
            .font(Theme.body).foregroundStyle(Theme.muted)
            .accessibilityIdentifier("packedCount")
            if let error { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) }
            VStack(spacing: 10) {
                Button(action: close) { Text("Open packing list").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).tint(Theme.blue)
                    .accessibilityIdentifier("openPacking")
                if !undone {
                    Button { undo() } label: { Label("Undo these additions", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered).tint(Theme.blue).disabled(busy)
                        .accessibilityIdentifier("undoPack")
                }
                if model.travellers.count > 1 {
                    Button { model.path = [.plan(nil)] } label: { Text("Plan for another traveller").frame(minHeight: 44) }
                        .accessibilityIdentifier("nextTraveller")
                }
            }
            .controlSize(.large)
            .padding(.top, 12)
        }
        .multilineTextAlignment(.center)
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
    }

    private func undo() {
        busy = true; error = nil
        Task {
            do {
                model.packed(try await model.service.unpackOutfits(trip: model.trip.id, plan: plan.id))
                withAnimation { undone = true }
            } catch { withAnimation { self.error = WardrobeModel.say(error) } }
            busy = false
        }
    }
}

// MARK: - Pictures of clothes

private extension Set {
    mutating func toggle(_ e: Element) { if contains(e) { remove(e) } else { insert(e) } }
}

extension ClothesKind {
    var label: LocalizedStringKey {
        switch self {
        case .top: "Tops"
        case .bottom: "Bottoms"
        case .layer: "Layers"
        case .dress: "Dresses"
        case .shoes: "Shoes"
        case .swim: "Swimwear"
        case .accessory: "Accessories"
        }
    }
}

/// The person's photo of a piece, or its kind drawn.
private struct ClothesThumb: View {
    var model: WardrobeModel
    var kind: ClothesKind
    var photo: String?
    @State private var image: UIImage?

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.rMd, style: .continuous).fill(Theme.soft)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() } else { ClothesIcon(kind: kind).foregroundStyle(Theme.blue) }
            }
            .clipShape(.rect(cornerRadius: Theme.rMd, style: .continuous))
            .task(id: photo) { image = await model.photo(photo) }
            .accessibilityHidden(true)
    }
}

/// SF Symbols where there's one; trousers and a dress are drawn, as the system has none.
struct ClothesIcon: View {
    var kind: ClothesKind
    var size: CGFloat = 30

    var body: some View {
        switch kind {
        case .bottom: drawn(TrousersShape())
        case .dress: drawn(DressShape())
        case .top: symbol("tshirt.fill")
        case .layer: symbol("jacket.fill")
        case .shoes: symbol("shoe.fill")
        case .swim: symbol("water.waves")
        case .accessory: symbol("sunglasses.fill")
        }
    }
    private func symbol(_ name: String) -> some View {
        Image(systemName: UIImage(systemName: name) == nil ? "tshirt.fill" : name).font(.system(size: size))
    }
    private func drawn(_ s: some Shape) -> some View {
        ZStack { s.fill(); s.stroke(style: StrokeStyle(lineWidth: size * 0.08, lineCap: .round, lineJoin: .round)) }.frame(width: size, height: size)
    }
}

private struct TrousersShape: Shape {
    func path(in r: CGRect) -> Path { polygon([(0.27, 0.08), (0.73, 0.08), (0.84, 0.92), (0.6, 0.92), (0.5, 0.4), (0.4, 0.92), (0.16, 0.92)], in: r) }
}
private struct DressShape: Shape {
    func path(in r: CGRect) -> Path { polygon([(0.32, 0.06), (0.4, 0.06), (0.5, 0.2), (0.6, 0.06), (0.68, 0.06), (0.63, 0.44), (0.86, 0.92), (0.14, 0.92), (0.37, 0.44)], in: r) }
}
private func polygon(_ points: [(CGFloat, CGFloat)], in r: CGRect) -> Path {
    Path { p in
        p.addLines(points.map { CGPoint(x: r.minX + $0.0 * r.width, y: r.minY + $0.1 * r.height) })
        p.closeSubpath()
    }
}
