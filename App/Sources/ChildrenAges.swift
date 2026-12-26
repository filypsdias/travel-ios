import SwiftUI
import TravelKit

/// How many children, then a menu with the age of each: the same control wherever a price or a trip needs them. An age
/// is never guessed, so a new child starts without one and the screen asks for it.
struct ChildrenAges: View {
    @Binding var ages: [Int?]
    var most = ChildAges.most
    /// Starts the identifiers: "explore" gives exploreChildren and exploreAge-0.
    var id: String
    /// Someone tried to go on without every age.
    var wrong = false
    /// Outside a form, which would otherwise lay out the rows and show the menus' labels.
    var stacked = false
    /// The child's age on an earlier trip, when there is one.
    var was: (Int) -> Int? = { _ in nil }

    var body: some View {
        if stacked {
            VStack(alignment: .leading, spacing: 0) {
                stepper.padding(.horizontal, 16).frame(minHeight: 56)
                ForEach(ages.indices, id: \.self) { i in
                    Divider().padding(.leading, 16)
                    HStack {
                        label(i).accessibilityHidden(true)
                        Spacer(minLength: 8)
                        menu(i).labelsHidden().tint(Theme.blue)
                    }
                    .padding(.horizontal, 16).frame(minHeight: 56)
                }
                if ages.contains(nil) { ask.padding(.horizontal, 16).padding(.bottom, 12) }
            }
        } else {
            stepper
            ForEach(ages.indices, id: \.self) { menu($0) }
            if ages.contains(nil) { ask }
        }
    }

    private var stepper: some View {
        Stepper(value: Binding(get: { ages.count }, set: { ages = ChildAges.resized(ages, to: $0) }), in: 0...max(0, most)) {
            LabeledContent("Children") { Text(verbatim: PlanWords.number(ages.count)).monospacedDigit().foregroundStyle(Theme.ink) }
        }
        .accessibilityIdentifier("\(id)Children")
    }

    private func menu(_ i: Int) -> some View {
        // Rows leaving with a smaller number are still asked for their value once.
        Picker(selection: Binding(get: { ages.indices.contains(i) ? ages[i] : nil }, set: { v in if ages.indices.contains(i) { ages[i] = v } })) {
            Text(verbatim: "–").tag(Int?.none)
            ForEach(ChildAges.range, id: \.self) { n in
                (n == 0 ? Text("Under 1") : Text("\(n) years")).tag(Int?.some(n))
            }
        } label: {
            label(i)
            if let before = was(i) { if before == 0 { Text("Under 1 last time") } else { Text("\(before) years old last time") } }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("\(id)Age-\(i)")
    }

    private func label(_ i: Int) -> Text { Text("Child \(PlanWords.number(i + 1)), age") }

    private var ask: some View {
        Text("Choose each child's age.").font(Theme.small).foregroundStyle(wrong ? Theme.red : Theme.muted)
            .accessibilityIdentifier("\(id)AgesNeeded")
    }
}
