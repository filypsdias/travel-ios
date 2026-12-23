import SwiftUI
import TravelKit

// The sheets behind the trip's suggestions (#32): one swap, looked at before and after it is applied, and what to be told
// about. Same words as the web's (web/src/trip/Suggestions.tsx). A swap says what goes, what comes and that no booking
// changes; when the day changed meanwhile, nothing moves.

struct SuggestionView: View {
    var model: TripModel
    /// Closes this and opens the plan on this day.
    var openDay: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var card: ProactiveCard
    /// The day changed since the suggestion was made: nothing moved, and it is shown again as it is now.
    @State private var changed = false
    /// The changed day has nothing left to swap.
    @State private var gone = false
    @State private var seen: [Item] = []
    @State private var busy = false
    @State private var error: String?

    init(model: TripModel, card: ProactiveCard, openDay: @escaping (String) -> Void) {
        self.model = model; self.openDay = openDay
        _card = State(initialValue: card)
    }

    private var items: [Item] { model.full?.items ?? [] }
    private var day: [Item] { SuggestionDay.plans(items, on: card.day) }
    private var applied: Bool { card.status == "applied" }

    var body: some View {
        NavigationStack {
            Group { if applied { done } else if gone { nothing } else { look } }
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close").accessibilityIdentifier("closeSuggestion") } }
                .navigationBarTitleDisplayMode(.inline)
        }
        .tint(Theme.blue)
        .sensoryFeedback(.success, trigger: applied) { _, now in now }
    }

    // MARK: Before

    private var look: some View {
        let out = day.filter { card.action?.remove.contains($0.id) == true }
        let booked = day.filter { i in (i.status == .booked || i.status == .done) && !out.contains { $0.id == i.id } }
        let news = changed ? SuggestionDay.news(items, since: seen, on: card.day) : []
        return Form {
            if changed {
                Section {
                    head("exclamationmark.triangle.fill", Theme.orange, Text("Nothing was moved."), Text("Someone changed this day after the suggestion was made. Look at it again before you apply."))
                        .accessibilityIdentifier("suggestionChanged")
                }
                if !news.isEmpty { Section("New or changed") { ForEach(news) { row($0) } } }
            }
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(card.title).font(Theme.title).foregroundStyle(Theme.ink)
                    if !card.body.isEmpty { Text(card.body).foregroundStyle(Theme.ink) }
                    if let w = card.weather { WeatherNumbers(weather: w) }
                }
                if let w = card.weather { WeatherAttribution(attribution: w.attribution ?? .apple) }
            } footer: {
                if let t = Fmt.moment(card.checkedAt) { Text("Updated \(t)") }
            }
            if !out.isEmpty {
                Section { ForEach(out) { row($0) } } header: { Text("Original") } footer: { Text("These move to the trip's ideas, without a time. Nothing is deleted.") }
            }
            if let add = card.action?.add, !add.isEmpty {
                Section { ForEach(Array(add.enumerated()), id: \.offset) { _, a in place(a) } } header: { Text("Suggested") } footer: {
                    Text("Added as ideas for that day. Check opening hours and tickets before you go.")
                }
            }
            if !booked.isEmpty { Section("Stays as it is") { ForEach(booked) { row($0) } } }
            failure
            Section {
                Button { keep() } label: { Label("Keep the original plan", systemImage: "xmark") }.disabled(busy).accessibilityIdentifier("suggestionKeep")
            } footer: {
                if model.canEdit { Text("Applying changes the plan for everyone on the trip. Nothing is booked, bought or cancelled, and you can restore the original.") }
                else { Text("Only people who can edit the trip can apply this.") }
            }
        }
        // The changed day starts at its top.
        .id(changed)
        .bottomAction(on: .form) {
            if model.canEdit { Button { apply() } label: { Text("Update this day") }.disabled(busy).accessibilityIdentifier("suggestionApply") }
            else { Button { dismiss() } label: { Text("Done") }.accessibilityIdentifier("suggestionClose") }
        }
        .navigationTitle(changed ? Text("The day changed") : Text(verbatim: Fmt.weekdayDate(card.day)))
    }

    private func place(_ a: ProactiveCard.Action.Idea) -> some View {
        Button { MapsOpener.place(MapStop(name: a.title, address: model.trip?.destinations), in: .google) } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles").foregroundStyle(Color(hex: 0xAF52DE)).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.title).foregroundStyle(Theme.ink)
                    if let n = a.notes, !n.isEmpty { Text(n).font(Theme.small).foregroundStyle(Theme.muted) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right.square").foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
        }
        .accessibilityHint("Open in Google Maps")
        .accessibilityIdentifier("suggestedPlace")
    }

    // MARK: Nothing left to swap

    private var nothing: some View {
        Form {
            Section { head("checkmark.circle.fill", Theme.green, Text("This suggestion is no longer needed. Nothing was moved."), nil).accessibilityIdentifier("suggestionGone") }
        }
        .bottomAction(on: .form) { toDay }
        .navigationTitle("The day changed")
    }

    // MARK: After

    private var done: some View {
        Form {
            Section { head("checkmark.circle.fill", Theme.green, Text("Applied"), Text("No tickets were bought and no booking changed.")).accessibilityIdentifier("suggestionDone") }
            Section {
                ForEach(day) { row($0) }
                if day.isEmpty { Text("Nothing planned with a day yet.").foregroundStyle(Theme.muted) }
            } header: { Text("The day now") } footer: { Text("The outdoor plans are in the trip's ideas now, without a time.") }
            if model.canEdit, card.canUndo == true {
                Section { Button { undo() } label: { Label("Restore the original plan", systemImage: "arrow.uturn.backward") }.disabled(busy).accessibilityIdentifier("suggestionUndo") }
            }
            failure
        }
        .bottomAction(on: .form) { toDay }
        .navigationTitle("Day updated")
    }

    // MARK: Pieces

    @ViewBuilder private var toDay: some View {
        if let d = card.day { Button { dismiss(); openDay(d) } label: { Text("Open the day") }.disabled(busy).accessibilityIdentifier("suggestionDay") }
        else { Button { dismiss() } label: { Text("Done") } }
    }

    private func head(_ icon: String, _ color: Color, _ title: Text, _ sub: Text?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).foregroundStyle(color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                title.font(Theme.title).foregroundStyle(Theme.ink)
                if let sub { sub.font(Theme.small).foregroundStyle(Theme.muted) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ i: Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: i.title).foregroundStyle(Theme.ink)
                if i.status == .booked { Text("Booked").font(Theme.small).foregroundStyle(Theme.muted) }
            }
            Spacer(minLength: 0)
            Group { if let t = i.startTime { Text(verbatim: Fmt.time(t)).monospacedDigit() } else { Text("No time") } }.foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var failure: some View {
        if let error { Section { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) } }
    }

    // MARK: Doing

    private func act(_ work: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true; error = nil
        Task {
            do { try await work() } catch {
                switch (error as? APIError)?.reason {
                case "plans_changed": await lookAgain()
                case "day_over": withAnimation { self.error = String(localized: "This day is over, so nothing was moved.") }
                default: withAnimation { self.error = error.localizedDescription }
                }
            }
            busy = false
        }
    }

    private func apply() {
        act {
            seen = items
            let c = try await model.apply(card: card)
            await model.load()
            withAnimation { card = c; changed = false }
        }
    }

    private func undo() {
        act {
            let c = try await model.undo(card: card)
            await model.load()
            withAnimation { card = c }
        }
    }

    private func lookAgain() async {
        await model.load(); await model.loadCards()
        let now = model.cards.first { $0.id == card.id }
        withAnimation { if let now { card = now; changed = true } else { gone = true } }
    }

    private func keep() {
        act {
            try await model.service.dismissCard(trip: model.id, card: card.id)
            withAnimation(Theme.spring) { model.cards.removeAll { $0.id == card.id } }
            dismiss()
        }
    }
}

/// What to be told about: this trip on or off, the topics and the quiet hours. All of it is this person's own.
struct SuggestionChoices: View {
    var model: TripModel
    var go: (TripDestination) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var on: Bool
    @State private var error: String?

    init(model: TripModel, go: @escaping (TripDestination) -> Void) {
        self.model = model; self.go = go
        _on = State(initialValue: model.suggestionsOn != false)
    }

    var body: some View {
        NavigationStack {
            Form {
                if model.suggestionsOn != nil {
                    Section {
                        Toggle(isOn: Binding(get: { on }, set: { set($0) })) { words("Suggestions for this trip", "Only for you. The others keep theirs.") }
                            .accessibilityIdentifier("tripSuggestions")
                        if let error { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) }
                    }
                }
                ProactiveSection(service: model.service, title: "On all your trips")
                Section("Other alerts") {
                    link("Flight reminders", "When to leave and check in", "airplane", .bookings)
                    link("Money alerts", "Spending, the dollar and balances", "dollarsign.circle", .budget)
                    NavigationLink { NotificationsView(service: model.service) } label: {
                        Label { words("Notifications", "Which devices get them") } icon: { Image(systemName: "bell.badge") }
                    }
                }
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close").accessibilityIdentifier("closeChoices") } }
            .navigationTitle("Suggestions")
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(Theme.blue)
    }

    private func words(_ title: LocalizedStringKey, _ sub: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).foregroundStyle(Theme.ink)
            Text(sub).font(Theme.small).foregroundStyle(Theme.muted)
        }
        .multilineTextAlignment(.leading)
    }

    private func link(_ title: LocalizedStringKey, _ sub: LocalizedStringKey, _ symbol: String, _ to: TripDestination) -> some View {
        Button { dismiss(); go(to) } label: { Label { words(title, sub) } icon: { Image(systemName: symbol) } }
    }

    private func set(_ new: Bool) {
        on = new; error = nil
        Task {
            do { on = try await model.service.setCards(trip: model.id, on: new); model.suggestionsOn = on }
            catch { on = !new; self.error = error.localizedDescription }
        }
    }
}
