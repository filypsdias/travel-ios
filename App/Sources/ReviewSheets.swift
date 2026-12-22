import SwiftUI
import TravelKit

/// What there is to write a review from, before it's made.
struct ReviewAvailable: View {
    var available: TripReview.Available
    var body: some View {
        Flow(spacing: 8) {
            chip(Text("\(available.days) days"), "calendar")
            chip(Text("Photos") + Text(verbatim: " · \(available.photos)"), "photo.on.rectangle")
            chip(Text("Spending") + Text(verbatim: " · \(available.expenses)"), "creditcard")
        }
    }

    private func chip(_ text: Text, _ symbol: String) -> some View {
        Label { text } icon: { Image(systemName: symbol).foregroundStyle(Theme.muted) }
            .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 11).frame(minHeight: 32).background(Theme.soft, in: .capsule)
    }
}

/// What the AI gets, before it writes: plans and the total always, notes and the children only when switched on.
struct ReviewOptions: View {
    var review: TripReview
    var make: (_ notes: Bool, _ family: Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var notes = false
    @State private var family = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    included("Plans and places", "map", detail: review.available.map { String(localized: "\($0.days) days") })
                    included("Spending total", "creditcard")
                    if review.available?.notes != 0 {
                        ReviewToggle(title: "Trip notes", hint: "Off by default, because notes can hold private details.", on: $notes).accessibilityIdentifier("includeNotes")
                    }
                    if review.available?.children != 0 {
                        ReviewToggle(title: "Kids' moments", hint: "The AI never gets their names.", on: $family).accessibilityIdentifier("includeFamily")
                    }
                } header: {
                    Text("The AI writes a short summary for everyone on the trip.").textCase(nil).font(Theme.small)
                } footer: {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Photos, documents, booking codes and children's names aren't sent.", systemImage: "lock")
                        if review.status == "ready" {
                            Text("Write the review again with the trip as it is now? This can be done \(review.regenerationsLeft) more times.")
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button { dismiss(); make(notes, family) } label: {
                    Label(review.status == "none" ? "Make the review" : review.ai == nil ? "Try again" : "Regenerate", systemImage: "sparkles").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).tint(Theme.blue).controlSize(.large)
                .padding(.horizontal, 20).padding(.bottom, 8)
                .accessibilityIdentifier("writeReview")
            }
            .navigationTitle("What the summary uses")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func included(_ title: LocalizedStringKey, _ symbol: String, detail: String? = nil) -> some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer()
            if let detail { Text(detail).font(Theme.small).foregroundStyle(Theme.muted) }
            Image(systemName: "checkmark").foregroundStyle(Theme.muted).accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A plain-text copy to send. Money and the children stay out unless switched on.
struct ReviewCopy: View {
    var review: TripReview
    var title: String
    @Environment(\.dismiss) private var dismiss
    @State private var route = true
    @State private var summary = true
    @State private var money = false
    @State private var kids = false

    private var children: [TripReview.AI.Kid] { review.ai?.kids.filter { !$0.moments.isEmpty } ?? [] }

    var text: String {
        var parts = [review.trip?.title ?? title]
        if route {
            if let t = review.trip { parts[0] += " · " + Fmt.range(t.startDate, t.endDate) }
            if let stops = review.route, !stops.isEmpty { parts[0] += "\n" + stops.map(\.name).joined(separator: " → ") }
        }
        if summary, let s = review.ai?.summary { parts.append(s) }
        if money, let m = review.money { parts.append(String(localized: "Spending") + ": " + Fmt.money(m.total, m.currency)) }
        if kids { parts.append(children.map { "\($0.name): " + $0.moments.joined(separator: " · ") }.joined(separator: "\n")) }
        return parts.joined(separator: "\n\n")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Route and dates", isOn: $route)
                    if review.ai != nil { Toggle("Summary", isOn: $summary) }
                    if review.money != nil { ReviewToggle(title: "Spending", hint: "Private unless you tick it", on: $money).accessibilityIdentifier("copyMoney") }
                    if !children.isEmpty { ReviewToggle(title: "The kids' favourites", hint: "Private unless you tick it", on: $kids).accessibilityIdentifier("copyKids") }
                } header: {
                    Text("Choose what goes in. It's plain text, without booking codes or documents.").textCase(nil).font(Theme.small)
                }
                Section("Preview") {
                    Text(verbatim: text).font(.system(size: 15)).textSelection(.enabled).accessibilityIdentifier("copyPreview")
                }
            }
            .tint(Theme.blue)
            .safeAreaInset(edge: .bottom) {
                ShareLink(item: text) { Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).tint(Theme.blue).controlSize(.large)
                    .padding(.horizontal, 20).padding(.bottom, 8)
                    .accessibilityIdentifier("sendCopy")
            }
            .navigationTitle("Share a copy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}

private struct ReviewToggle: View {
    var title: LocalizedStringKey
    var hint: LocalizedStringKey
    @Binding var on: Bool
    var body: some View {
        Toggle(isOn: $on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(hint).font(Theme.small).foregroundStyle(Theme.muted)
            }
        }
        .tint(Theme.blue)
    }
}
