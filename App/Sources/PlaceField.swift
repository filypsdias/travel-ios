import SwiftUI
import TravelKit

enum PlaceKind { case airport, place }

/// Airports already named in this session, so a form that is shown again has the city at once, also offline.
@MainActor private enum NamedAirports { static var byCode: [String: AirportHit] = [:] }

/// A place chosen by name instead of typed blind: the same search in every form that needs an airport or a city.
/// An airport field holds its code ("BSB") and shows its city; words left in it that name one airport become its code.
struct PlaceField<Label: View>: View {
    var kind: PlaceKind
    @Binding var value: String
    var service: any TravelService
    var title: LocalizedStringKey
    var id: String
    /// Offered as a choice when the field may stay empty: "Anywhere", "Not set".
    var none: LocalizedStringKey?
    /// Draws the field from what it holds; nil when it's empty.
    @ViewBuilder var label: (String?) -> Label
    @State private var known: AirportHit?
    @State private var open = false

    @MainActor private var shown: String? {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.isEmpty { return nil }
        // Only an airport field holds a code: a hotel called MIA isn't Miami.
        guard kind == .airport else { return v }
        return (known?.code == v ? known : NamedAirports.byCode[v])?.label ?? v
    }

    var body: some View {
        Button { open = true } label: { label(shown).contentShape(.rect) }
            .accessibilityIdentifier(id)
            .sheet(isPresented: $open) {
                PlacePicker(kind: kind, service: service, title: title, none: none) { text, airport in
                    if let airport { NamedAirports.byCode[airport.code] = airport }
                    known = airport
                    value = text
                }
            }
            .task(id: value) {
                let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard kind == .airport, !v.isEmpty, known?.code != v, NamedAirports.byCode[v] == nil else { return }
                guard let match = try? await service.airports(v).match, !Task.isCancelled else { return }
                NamedAirports.byCode[match.code] = match
                known = match
                if value != match.code { value = match.code }
            }
    }
}

private struct PlacePicker: View {
    var kind: PlaceKind
    var service: any TravelService
    var title: LocalizedStringKey
    var none: LocalizedStringKey?
    var pick: (String, AirportHit?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var airports: [AirportHit] = []
    @State private var places: [PlaceHit] = []
    /// The words the lists answer; nil while they're being looked up.
    @State private var answered: String?
    @State private var problem: String?
    @State private var tries = 0
    @FocusState private var focused: Bool

    private struct Search: Hashable { var text: String; var tries: Int }
    private var typed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField(kind == .airport ? "City or airport" : "A city, an area or a sight", text: $text)
                        .focused($focused)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(finish)
                        .accessibilityIdentifier("placeSearch")
                }
                if typed.isEmpty, let none {
                    Section {
                        Button { choose("", nil) } label: { Text(none).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading).contentShape(.rect) }
                            .accessibilityIdentifier("placeNone")
                    }
                }
                Section { results }
            }
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(400))
            focused = true
        }
        .task(id: Search(text: typed, tries: tries)) { await look() }
    }

    @ViewBuilder private var results: some View {
        ForEach(airports) { a in
            row(a.city, a.detail(), code: a.code) { choose(a.code, a) }.accessibilityIdentifier("airport-\(a.code)")
        }
        ForEach(places) { p in
            row(p.name, p.region ?? "", code: nil) { choose(p.value, nil) }.accessibilityIdentifier("place-\(p.name)")
        }
        if let problem {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: problem).font(Theme.small).foregroundStyle(Theme.red)
                Button("Try again") { tries += 1 }.buttonStyle(.borderless).fontWeight(.semibold).frame(minHeight: 44)
            }
        } else if typed.count >= 2, answered == nil {
            ProgressView().frame(maxWidth: .infinity)
        } else if typed.count >= 2, airports.isEmpty, places.isEmpty {
            Text(kind == .airport ? "No airport by that name. Try a nearby city." : "No place by that name.")
                .font(Theme.small).foregroundStyle(Theme.muted).accessibilityIdentifier("placeNoneFound")
        }
        // A travel site knows more areas than our list does, so a place may be the words as typed.
        if kind == .place, typed.count >= 2 {
            Button { choose(typed, nil) } label: { Text("Use \(typed)").frame(maxWidth: .infinity, minHeight: 32, alignment: .leading).contentShape(.rect) }
                .accessibilityIdentifier("placeTyped")
        }
    }

    private func row(_ name: String, _ detail: String, code: String?, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                    if !detail.isEmpty { Text(verbatim: detail).font(.footnote).foregroundStyle(Theme.muted) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let code { Text(verbatim: code).font(.body.weight(.semibold)).monospaced().foregroundStyle(Theme.blue) }
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
    }

    private func look() async {
        let q = typed
        answered = nil; problem = nil
        guard q.count >= 2 else { airports = []; places = []; return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        do {
            switch kind {
            case .airport:
                let found = try await service.airports(q)
                guard !Task.isCancelled else { return }
                airports = found.airports
            case .place:
                let found = try await service.places(q)
                guard !Task.isCancelled else { return }
                places = found
            }
            answered = q
        } catch {
            guard !Task.isCancelled else { return }
            airports = []; places = []
            // The server says why in English only; being offline is already in the phone's language.
            problem = (error as? APIError) == APIError.offline ? error.localizedDescription : String(localized: "The search didn't work. Try again.")
        }
    }

    /// Return takes the only airport there is, or the place as typed. Anything else still needs a tap.
    private func finish() {
        guard answered == typed else { return }
        switch kind {
        case .airport:
            if airports.count == 1 || airports.first?.code == typed.uppercased(), let a = airports.first { choose(a.code, a) }
        case .place: choose(typed, nil)
        }
    }

    private func choose(_ value: String, _ airport: AirportHit?) {
        pick(value, airport)
        dismiss()
    }
}
