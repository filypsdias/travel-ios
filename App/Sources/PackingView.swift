import SwiftUI
import TravelKit

/// Packing for a child, opened from the Packing list: a few details, the quantities to look over, then what was added
/// with an undo. Nothing goes on the list before the person says so.
@MainActor @Observable
final class PackingModel {
    enum Who: Hashable { case person(Int), new, ageOnly }
    enum Step: Hashable { case look, done }

    let trip: TripModel
    private(set) var who: Who
    var name = ""
    var age: Int?
    var kind = PackingKind.beach
    var days: Int
    var wash = 3
    /// Asked, never guessed from the age.
    var nappies = false
    private(set) var preview: PackingPreview?
    var counts: [String: Int] = [:]
    private(set) var added: PackingAdded?
    private(set) var undone: PackingUndone?
    private(set) var busy = false
    /// A child added here who isn't out of the cost split yet.
    private var joining: Int?
    var error: String?
    var path: [Step] = []

    init(trip: TripModel) {
        self.trip = trip
        let first = Self.children(trip).first
        who = first.map { Who.person($0.id) } ?? (trip.canEdit ? Who.new : Who.ageOnly)
        age = first.flatMap { Self.age($0) }
        days = trip.full?.packingDays ?? 7
    }

    var children: [Traveller] {
        let known = Self.children(trip)
        guard let child, child.id == joining, !known.contains(where: { $0.id == child.id }) else { return known }
        return known + [child]
    }
    /// The youngest first; those with no age known yet at the end.
    private static func children(_ trip: TripModel) -> [Traveller] {
        (trip.full?.travellers ?? []).filter { $0.isChild && ($0.age ?? 0) < 18 }.sorted { ($0.age ?? 99, $0.id) < ($1.age ?? 99, $1.id) }
    }
    private static func age(_ t: Traveller) -> Int? { t.age.flatMap { PackingDetails.ages.contains($0) ? $0 : nil } }

    var child: Traveller? { if case .person(let id) = who { trip.full?.travellers.first { $0.id == id } } else { nil } }
    var typedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var ready: Bool { age != nil && (who != .new || !typedName.isEmpty) }
    /// "Beach · Lia"
    var title: String { [kind.label, child?.name].compactMap { $0 }.joined(separator: " · ") }

    func choose(_ new: Who) {
        guard new != who else { return }
        who = new
        age = child.flatMap { Self.age($0) }
    }

    private func details(_ age: Int) -> PackingDetails {
        PackingDetails(kind: kind, travellerId: child?.id, age: age, days: days, laundryDays: wash, nappies: nappies)
    }

    /// Works the quantities out, after saving a child added here or a new age. Each step is kept as soon as it worked, so
    /// trying again after a failure never adds the same child twice.
    func look() async {
        guard ready, let age else { return }
        await run {
            if who == .new {
                let known = Set((trip.full?.travellers ?? []).map(\.id))
                let people = try await trip.service.addTraveller(trip: trip.id, name: typedName, isSelf: false)
                trip.full?.travellers = people
                joining = people.first { !known.contains($0.id) }?.id
                who = joining.map { Who.person($0) } ?? Who.ageOnly
            }
            if let id = joining, who == .person(id) {
                trip.full?.travellers = try await trip.service.setTravellerSplitOut(id, true)
                joining = nil
            }
            if let child, trip.canEdit, child.age != age { trip.full?.travellers = try await trip.service.setTravellerAge(child.id, age: age) }
            try await load(age)
            path = [.look]
        }
    }

    private func load(_ age: Int) async throws {
        let p = try await trip.service.previewPacking(trip: trip.id, details(age))
        counts = Dictionary(p.items.map { ($0.key, $0.start) }, uniquingKeysWith: { a, _ in a })
        withAnimation(Theme.spring) { preview = p }
    }

    func count(_ x: PackingItem) -> Int { counts[x.key] ?? x.start }
    /// How many things the numbers add to the list.
    var chosen: Int { (preview?.items ?? []).filter { $0.adds(count($0)) }.count }

    func add() async {
        guard let preview, let age, chosen > 0 else { return }
        await run {
            let r = try await trip.service.addPacking(trip: trip.id, details(age), items: preview.picks(counts))
            added = r; undone = nil
            await trip.packed(r.tasks)
            path = [.done]
        }
    }

    func undo() async {
        guard let added else { return }
        await run {
            let r = try await trip.service.undoPacking(trip: trip.id, added.undo)
            withAnimation(Theme.spring) { undone = r }
            await trip.packed(r.tasks)
        }
    }

    func seePlans() async {
        guard let age, let ask = PlanGate.shared.ask, await ask(PlanNeed(code: "plan_required", feature: "templates", tripId: trip.id)) else { return }
        await run { try await load(age) }
    }

    private func run(_ op: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        withAnimation { error = nil }
        do { try await op() } catch { withAnimation { self.error = error.localizedDescription } }
        busy = false
    }
}

extension PackingKind {
    var label: String {
        switch self {
        case .beach: String(localized: "Beach")
        case .cold: String(localized: "Cold weather")
        case .flight: String(localized: "Long flight")
        case .road: String(localized: "Road trip")
        }
    }
    var symbol: String {
        switch self {
        case .beach: "beach.umbrella.fill"
        case .cold: "snowflake"
        case .flight: "airplane"
        case .road: "car.fill"
        }
    }
}

struct PackingView: View {
    @State private var model: PackingModel
    @Environment(\.dismiss) private var dismiss

    init(trip: TripModel) { _model = State(initialValue: PackingModel(trip: trip)) }

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            PackingForm(model: model)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("closePackingFor")
                    }
                }
                .navigationDestination(for: PackingModel.Step.self) { step in
                    switch step {
                    case .look: PackingLook(model: model)
                    case .done: PackingDone(model: model) { dismiss() }
                    }
                }
        }
        .tint(Theme.blue)
    }
}

// MARK: - Details

private struct PackingForm: View {
    @Bindable var model: PackingModel

    var body: some View {
        Form {
            Section("Who is it for?") {
                Flow(spacing: 8) {
                    ForEach(model.children) { c in
                        PackingChip(on: model.who == .person(c.id)) { model.choose(.person(c.id)) } label: { Text(verbatim: c.name) }
                            .accessibilityIdentifier("packingChild-\(c.id)")
                    }
                    if model.trip.canEdit {
                        PackingChip(on: model.who == .new) { model.choose(.new) } label: { Text("Add a child") }
                            .accessibilityIdentifier("packingNewChild")
                    }
                    PackingChip(on: model.who == .ageOnly) { model.choose(.ageOnly) } label: { Text("Age only") }
                        .accessibilityIdentifier("packingAgeOnly")
                }
                .padding(.vertical, 6)
            }
            if model.who == .new {
                Section {
                    TextField("Name or nickname", text: $model.name)
                        .textContentType(.nickname)
                        .submitLabel(.done)
                        .onChange(of: model.name) { _, new in if new.count > 60 { model.name = String(new.prefix(60)) } }
                        .accessibilityIdentifier("packingName")
                } footer: { Text("Joins the trip's travellers, left out of the cost split.") }
            }
            Section {
                Picker("Age", selection: $model.age) {
                    if model.age == nil { Text("Choose an age").tag(Int?.none) }
                    Text("Under 1").tag(Optional(0))
                    ForEach(1..<18, id: \.self) { n in Text("\(n) years").tag(Optional(n)) }
                }
                .accessibilityIdentifier("packingAge")
            } footer: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("No date of birth is needed.")
                    if model.who != .ageOnly && model.trip.canEdit { Text("The people on the trip can see the age.") }
                }
            }
            Section("What kind of trip?") {
                Flow(spacing: 8) {
                    ForEach(PackingKind.allCases) { k in
                        PackingChip(on: model.kind == k) { withAnimation(Theme.spring) { model.kind = k } } label: {
                            // Not a Label: inside a form row it keeps the icon and drops the words.
                            HStack(spacing: 6) { Image(systemName: k.symbol).accessibilityHidden(true); Text(verbatim: k.label) }
                        }
                            .accessibilityIdentifier("packing-\(k.rawValue)")
                    }
                }
                .padding(.vertical, 6)
            }
            Section {
                if model.kind.isStay {
                    number("Trip length in days", $model.days, PackingDetails.dayRange).accessibilityIdentifier("packingDays")
                    number("Days between washes", $model.wash, PackingDetails.laundryRange).accessibilityIdentifier("packingWash")
                }
                Toggle("Include nappies", isOn: $model.nappies).accessibilityIdentifier("packingNappies")
            }
        }
        .disabled(model.busy)
        .overlay(alignment: .top) { if model.path.isEmpty { ErrorBanner(message: $model.error) } }
        .navigationTitle("Packing for a child")
        .navigationBarTitleDisplayMode(.inline)
        .bottomAction(on: .form) {
            PackingButton(busy: model.busy) { Task { await model.look() } } label: { Text("Preview quantities") }
                .disabled(!model.ready || model.busy)
                .accessibilityIdentifier("packingPreview")
        }
    }

    private func number(_ title: LocalizedStringKey, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        Stepper(value: value, in: range) {
            LabeledContent(title) { Text(verbatim: "\(value.wrappedValue)").monospacedDigit() }
        }
    }
}

private struct PackingChip<Label: View>: View {
    var on: Bool
    var action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            label.font(.system(size: 15, weight: .medium))
                .foregroundStyle(on ? Color.white : Theme.ink)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(on ? Theme.blue : Theme.soft, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The step's main button, at the bottom of the screen.
private struct PackingButton<Label: View>: View {
    var busy: Bool
    var action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            ZStack {
                label.opacity(busy ? 0 : 1)
                if busy { ProgressView() }
            }
        }
    }
}

// MARK: - Quantities

private struct PackingLook: View {
    @Bindable var model: PackingModel

    var body: some View {
        Form {
            if let p = model.preview {
                Section {
                    ForEach(p.items) { row($0) }
                } header: {
                    VStack(alignment: .leading, spacing: 6) {
                        if model.kind.isStay { Text("\(min(p.days, p.laundryDays)) days of clothes between washes, plus \(p.spare) spare.") }
                        if model.nappies { Text("Nappies for the first \(p.nappyDays) days; buy more there.") }
                        if p.items.contains(where: { $0.listed != nil }) { Text("What's on your list stays as it is, unless you raise its number.").accessibilityIdentifier("packingKept") }
                    }
                    .font(Theme.small).foregroundStyle(Theme.muted).textCase(nil)
                    .padding(.bottom, 6)
                } footer: {
                    if !p.allowed { Text("Looking is free. Adding the whole list is part of a plan; adding items one by one stays free.") }
                    else if !model.trip.canEdit { Text("What you add here only you can see.") }
                }
            }
        }
        .disabled(model.busy)
        .overlay(alignment: .top) { ErrorBanner(message: $model.error) }
        .navigationTitle(Text(verbatim: model.title))
        .navigationBarTitleDisplayMode(.inline)
        .bottomAction(on: .form) {
            if model.preview?.allowed == false {
                PackingButton(busy: model.busy) { Task { await model.seePlans() } } label: { Text("See plans") }
                    .disabled(model.busy)
                    .accessibilityIdentifier("packingPlans")
            } else {
                PackingButton(busy: model.busy) { Task { await model.add() } } label: {
                    if model.chosen > 0 { Text("Add \(model.chosen) items to Packing") } else { Text("Nothing new to add") }
                }
                .disabled(model.chosen == 0 || model.busy)
                .accessibilityIdentifier("packingAdd")
            }
        }
    }

    @ViewBuilder private func row(_ x: PackingItem) -> some View {
        if let on = x.listed, !on.canChange {
            HStack(spacing: 12) {
                name(x)
                Spacer(minLength: 8)
                Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.blue).accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
        } else {
            Stepper(value: Binding(get: { model.count(x) }, set: { model.counts[x.key] = $0 }), in: x.range) {
                HStack(spacing: 12) {
                    name(x)
                    Spacer(minLength: 8)
                    Text(verbatim: "\(model.count(x))").font(Theme.body).monospacedDigit().foregroundStyle(model.count(x) > 0 ? Theme.ink : Theme.muted)
                }
            }
            .accessibilityIdentifier("packingItem-\(x.key)")
        }
    }

    private func name(_ x: PackingItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: x.name).font(Theme.body).foregroundStyle(model.count(x) > 0 ? Theme.ink : Theme.muted)
            Group {
                if let on = x.listed {
                    if on.done { Text("Already packed: ×\(on.qty)") } else { Text("Already on the list: ×\(on.qty)") }
                } else if x.optional { Text("Optional") }
            }
            .font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
    }
}

// MARK: - Added

private struct PackingDone: View {
    var model: PackingModel
    var close: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: model.undone == nil ? "checkmark.circle.fill" : "arrow.uturn.backward.circle.fill")
                    .font(.system(size: 54)).foregroundStyle(model.undone == nil ? Theme.green : Theme.muted)
                    .accessibilityHidden(true)
                if let added = model.added {
                    if let undone = model.undone {
                        Group {
                            if undone.undone < added.added + added.changed { Text("Undone, except what was packed or changed since.") } else { Text("Your list is back to how it was.") }
                        }
                        .font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
                        .accessibilityIdentifier("packingUndone")
                    } else { summary(added) }
                }
                if let error = model.error { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) }
                VStack(spacing: 10) {
                    Button(action: close) { Text("Open packing list").frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent)
                        .accessibilityIdentifier("openPackingList")
                    if model.undone == nil {
                        Button { Task { await model.undo() } } label: { Label("Undo", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered).disabled(model.busy)
                            .accessibilityIdentifier("packingUndo")
                    }
                }
                .tint(Theme.blue)
                .controlSize(.large)
                .padding(.top, 12)
            }
            .multilineTextAlignment(.center)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .screenBackground()
        .navigationTitle(Text(verbatim: model.title))
        .navigationBarTitleDisplayMode(.inline)
        // The list was changed: from here it's undo, not back to the numbers.
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", action: close) }
        }
    }

    @ViewBuilder private func summary(_ r: PackingAdded) -> some View {
        Group {
            if r.added > 0 { Text("\(r.added) new items added") } else { Text("Packing updated") }
        }
        .font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
        .accessibilityIdentifier("packingAdded")
        VStack(spacing: 2) {
            if r.changed > 0 { Text("\(r.changed) numbers raised.") }
            if r.kept > 0 { Text("\(r.kept) already on the list were kept.") }
        }
        .font(Theme.body).foregroundStyle(Theme.muted)
        let mine = r.tasks.filter { r.taskIds.contains($0.id) }, packed = mine.filter(\.done).count
        ProgressView(value: Double(packed), total: Double(max(1, mine.count))) {
            Text("\(packed) of \(mine.count) packed").font(Theme.small).foregroundStyle(Theme.muted)
        }
        .tint(Theme.green)
        .card(padding: 14)
        .padding(.top, 6)
    }
}
