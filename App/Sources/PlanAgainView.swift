import SwiftUI
import TravelKit

// Plan a similar trip (#117), once a trip has ended: tick what carries over, choose the new dates and ages, and get a
// separate trip. The old one isn't touched and nobody is told. Same words as the web's (web/src/trip/PlanAgain.tsx).

/// The way in, at the end of the trip review.
struct PlanAgainEntry: View {
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "plus.square.on.square").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40).background(Theme.blue, in: .rect(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Plan a similar trip").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                Text("Reuse what worked for you").font(Theme.small).foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
        }
        .card(padding: 14)
        .contentShape(.rect)
    }
}

struct PlanAgainView: View {
    enum Step: Hashable { case new, done(Trip) }

    var tripId: Int
    var title: String
    var service: any TravelService
    /// Opens the new trip on one of its sections, or on Today.
    var open: (Int, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Step] = []
    @State private var draft: AgainDraft?
    @State private var error: String?

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let d = Binding($draft) { AgainKeep(draft: d, title: title) { draft?.carry(); path = [.new] } } else if let error {
                    ContentUnavailableView { Text(verbatim: error) } actions: { Button("Try again") { Task { await load() } } }
                } else { ProgressView() }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .new:
                    if let d = Binding($draft) { AgainNew(tripId: tripId, draft: d, service: service) { path = [.done($0)] } }
                case .done(let trip):
                    AgainDone(trip: trip, old: title, adults: draft?.adults ?? 1, children: draft?.ages.count ?? 0) { open(trip.id, $0) }
                        .navigationBarBackButtonHidden()
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
                }
            }
        }
        .tint(Theme.blue)
        .task { await load() }
    }

    private func load() async {
        guard draft == nil else { return }
        error = nil
        do { draft = AgainDraft(try await service.again(trip: tripId)) } catch { self.error = againWords(error) }
    }
}

/// The refusals the server names, in the phone's language.
private func againWords(_ error: Error) -> String {
    guard let e = error as? APIError else { return error.localizedDescription }
    return switch e.reason {
    case "destination": String(localized: "Say where you want to go.")
    case "dates": String(localized: "Choose the new dates, up to a year apart.")
    case "return_first": String(localized: "The return must follow the departure")
    case "child_ages": String(localized: "Choose each child's age.")
    case "not_ended": String(localized: "You can plan again once this trip has ended.")
    default: e.message
    }
}

private func againPeople(_ adults: Int, _ children: Int) -> String {
    children == 0 ? String(localized: "\(adults) adults") : "\(String(localized: "\(adults) adults")) · \(String(localized: "\(children) children"))"
}

// MARK: - What carries over

private struct AgainKeep: View {
    @Binding var draft: AgainDraft
    var title: String
    var next: () -> Void

    var body: some View {
        let c = draft.old
        Form {
            if !c.briefed {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No saved preferences").font(Theme.title)
                        Text("This trip was planned by hand. Pick what you'd like this time, or go on without.").font(Theme.small)
                    }
                    .foregroundStyle(Theme.ink)
                }
                .listRowBackground(Theme.soft)
            }
            Section {
                AgainTick(on: draft.group, sub: againPeople(c.adults, c.childAges.count)) { Text("Group of \(c.adults + c.childAges.count)") } set: { draft.group.toggle() }
                    .accessibilityIdentifier("keepGroup")
                ForEach(c.interests, id: \.self) { x in
                    AgainTick(on: draft.liked.contains(x)) { Text(verbatim: x) } set: { draft.toggle(x) }
                }
                if let p = c.pace {
                    AgainTick(on: draft.keepPace) {
                        switch p {
                        case "relaxed": Text("Relaxed pace")
                        case "packed": Text("Packed days")
                        default: Text("Balanced pace")
                        }
                    } set: { draft.keepPace.toggle() }
                    .accessibilityIdentifier("keepPace")
                }
                AgainTick(on: draft.same, sub: c.place) { Text("Same destination") } set: { draft.same.toggle() }
                    .accessibilityIdentifier("keepPlace")
                if let b = c.budget {
                    AgainTick(on: draft.money, sub: Fmt.money(b, c.currency)) { Text("Previous budget target") } set: { draft.money.toggle() }
                        .accessibilityIdentifier("keepBudget")
                }
            } header: { Text(verbatim: title) } footer: { Text("Bookings, money, photos and documents stay with the old trip.") }
            if !draft.others.isEmpty {
                Section {
                    Flow(spacing: 8) {
                        ForEach(draft.others, id: \.self) { x in
                            let on = draft.liked.contains(x)
                            Button { draft.toggle(x) } label: {
                                Text(verbatim: x).font(.system(size: 15, weight: .medium)).foregroundStyle(on ? Color.white : Theme.ink)
                                    .padding(.horizontal, 14).frame(minHeight: 44)
                                    .background(on ? Theme.blue : Theme.soft, in: .capsule)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                            .accessibilityIdentifier("againIdea")
                        }
                    }
                    .padding(.vertical, 6)
                } header: { Text("Anything else this time?") }
            }
        }
        .bottomAction(on: .form) { Button(action: next) { Text("Choose new dates") }.accessibilityIdentifier("againNext") }
        .navigationTitle("What should carry over?")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AgainTick<Words: View>: View {
    var on: Bool
    var sub: String?
    @ViewBuilder var words: Words
    var set: () -> Void

    init(on: Bool, sub: String? = nil, @ViewBuilder words: () -> Words, set: @escaping () -> Void) { self.on = on; self.sub = sub; self.words = words(); self.set = set }

    var body: some View {
        Button(action: set) {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(on ? Theme.blue : Theme.muted)
                VStack(alignment: .leading, spacing: 2) {
                    words.font(Theme.body).foregroundStyle(Theme.ink)
                    if let sub { Text(verbatim: sub).font(Theme.small).foregroundStyle(Theme.muted) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - The new trip

private struct AgainNew: View {
    var tripId: Int
    @Binding var draft: AgainDraft
    var service: any TravelService
    var made: (Trip) -> Void
    @State private var wrong: AgainDraft.Wrong?
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                TextField("City or region", text: $draft.destination).accessibilityLabel(Text("Destination")).accessibilityIdentifier("againPlace")
                if wrong == .destination { problem("Say where you want to go.") }
            } header: { Text("Destination") }
            Section {
                DatePicker(String(localized: "again.start", defaultValue: "Start", comment: "The new trip's first day"), selection: day(\.start), in: today..., displayedComponents: .date).id("start-\(draft.start)")
                    .accessibilityIdentifier("againStart")
                DatePicker("End", selection: day(\.end), in: today..., displayedComponents: .date).id("end-\(draft.end)")
                    .accessibilityIdentifier("againEnd")
                if wrong == .dates { problem("Choose the new dates, up to a year apart.") }
                if draft.returnFirst {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("The return must follow the departure").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.red)
                        Text("Everything else you chose is still here.").font(Theme.small).foregroundStyle(Theme.muted)
                        Button { draft.end = draft.laterReturn } label: { Text("Return on \(Fmt.short(draft.laterReturn))").font(.system(size: 15, weight: .semibold)).frame(minHeight: 36) }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("laterReturn")
                    }
                }
            }
            Section {
                Stepper(value: $draft.adults, in: 1...AgainDraft.maxAdults) { count("Adults", draft.adults) }.accessibilityIdentifier("againAdults")
                Stepper(value: Binding(get: { draft.ages.count }, set: { draft.setChildren($0) }), in: 0...AgainDraft.maxChildren) { count("Children", draft.ages.count) }.accessibilityIdentifier("againChildren")
                ForEach(draft.ages.indices, id: \.self) { age($0) }
                if wrong == .ages { problem("Choose each child's age.") }
            } footer: { if !draft.ages.isEmpty { Text("Check each child's age for the new dates.") } }
            Section {
                TextField(String(localized: "Budget target in \(draft.old.currency) (optional)"), text: $draft.budget).keyboardType(.decimalPad).accessibilityIdentifier("againBudget")
                if wrong == .budget { problem("Enter an amount like 1850.50 or 1,850.50.") }
            } footer: { Text("Nobody is told about the new trip. You can invite people later.") }
            if let error { Section { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) } }
        }
        .scrollDismissesKeyboard(.interactively)
        .disabled(busy)
        .onChange(of: draft) { if wrong != nil { withAnimation { wrong = nil } }; error = nil }
        .bottomAction(on: .form) {
            Button { Task { await create() } } label: { HStack { if busy { ProgressView() }; Text("Create the new trip") } }
                .disabled(busy || draft.returnFirst)
                .accessibilityIdentifier("againCreate")
        }
        .navigationTitle("Your new trip")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var today: Date { Fmt.date(Fmt.today()) ?? .now }

    private func day(_ which: WritableKeyPath<AgainDraft, String>) -> Binding<Date> {
        Binding(get: { Fmt.date(draft[keyPath: which]) ?? .now }, set: { draft[keyPath: which] = Fmt.ymd($0) })
    }

    @ViewBuilder private func age(_ i: Int) -> some View {
        Picker(selection: Binding(get: { draft.ages.indices.contains(i) ? draft.ages[i] : nil }, set: { v in if draft.ages.indices.contains(i) { draft.ages[i] = v } })) {
            Text(verbatim: "–").tag(Int?.none)
            ForEach(0..<18, id: \.self) { Text(verbatim: PlanWords.number($0)).tag(Int?.some($0)) }
        } label: {
            Text("Child \(PlanWords.number(i + 1)), age")
            if let was = draft.ageBefore(i) { if was == 0 { Text("Under 1 last time") } else { Text("\(was) years old last time") } }
        }
        .accessibilityIdentifier("againAge-\(i)")
    }

    private func count(_ label: LocalizedStringKey, _ n: Int) -> some View {
        LabeledContent(label) { Text(verbatim: PlanWords.number(n)).monospacedDigit().foregroundStyle(Theme.ink) }
    }
    private func problem(_ words: LocalizedStringKey) -> some View { Text(words).font(Theme.small).foregroundStyle(Theme.red) }

    private func create() async {
        if let w = draft.wrong() { withAnimation { wrong = w }; return }
        busy = true; defer { busy = false }
        do { made(try await service.planAgain(trip: tripId, draft)) } catch { self.error = againWords(error) }
    }
}

// MARK: - Made

private struct AgainDone: View {
    var trip: Trip
    var old: String
    var adults: Int
    var children: Int
    var open: (String?) -> Void

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "\(trip.title) · \(Fmt.range(trip.startDate, trip.endDate))").font(Theme.title)
                    Text("“\(old)” wasn't changed.").font(Theme.small)
                }
                .foregroundStyle(Theme.ink)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("againDone")
            }
            .listRowBackground(Theme.soft)
            Section {
                LabeledContent("Travellers") { Text(verbatim: againPeople(adults, children)) }
                LabeledContent("Invitations sent") { Text(String(localized: "again.nobody", defaultValue: "None", comment: "Invitations sent: none")) }
            }
            Section {
                way("sparkles", Color(hex: 0x7C3AED), "Plan with AI", "Say what you want and get ideas", "concierge")
                way("calendar", Theme.blue, "Plan by hand", "Open the days and add plans", "days")
            }
        }
        .bottomAction(on: .form) { Button { open(nil) } label: { Text("Open \(trip.title)") }.accessibilityIdentifier("openAgain") }
        .navigationTitle("New trip created")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func way(_ symbol: String, _ color: Color, _ title: LocalizedStringKey, _ sub: LocalizedStringKey, _ section: String) -> some View {
        Button { open(section) } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34).background(color, in: .rect(cornerRadius: 10)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.body).foregroundStyle(Theme.ink)
                    Text(sub).font(Theme.small).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("again-\(section)")
    }
}
