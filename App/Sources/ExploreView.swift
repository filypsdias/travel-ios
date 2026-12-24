import SwiftUI
import TravelKit

/// What Explore flights has been told, kept by Home so leaving and coming back restores it.
@MainActor @Observable
final class ExploreModel {
    let service: any TravelService
    var step = 1
    /// Which way the last move went, so the steps slide the matching way.
    var forward = true
    var origin = ""
    var birthday = false
    var pickDay = false
    var day = Date().addingTimeInterval(86400 * 30)
    var interests: Set<String> = []
    var ideas: [ExploreIdea] = []
    var selected: String?
    var loading = false
    var error: String?
    /// What the shown ideas were asked with.
    private(set) var asked: ExploreQuery?

    init(service: any TravelService) { self.service = service }

    static let options: [(id: String, label: String)] = [
        ("theme parks", String(localized: "Theme parks")), ("animals", String(localized: "Animals")),
        ("beaches", String(localized: "Beaches")), ("nature", String(localized: "Nature")),
    ]

    var hasOrigin: Bool { !origin.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var chosen: ExploreIdea? { ideas.first { $0.id == selected } }

    func query(skipping: Bool) -> ExploreQuery {
        if skipping { return ExploreQuery(origin: origin) }
        return ExploreQuery(origin: origin, occasion: birthday ? "birthday" : nil,
                            interests: Self.options.map(\.id).filter(interests.contains),
                            day: birthday && pickDay ? Fmt.ymd(day) : nil)
    }

    /// One request at a time. A failure keeps every input, for Retry.
    func load(_ q: ExploreQuery) async {
        guard !loading else { return }
        asked = q; loading = true; error = nil; ideas = []; selected = nil
        AccessibilityNotification.Announcement(String(localized: "Looking for ideas…")).post()
        defer { loading = false }
        do { ideas = try await service.explore(q) }
        catch { self.error = error.localizedDescription }
    }
}

/// Three sideways steps: where from, an optional occasion, then ideas. Nothing is priced and no trip or alert is made.
struct ExploreView: View {
    @Bindable var model: ExploreModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @AccessibilityFocusState private var headingFocused: Bool
    @FocusState private var typing: Bool
    @State private var dates = false

    private var slide: AnyTransition {
        if reduceMotion { return .opacity }
        // Leading and trailing flip by themselves in right-to-left languages.
        return .asymmetric(insertion: .move(edge: model.forward ? .trailing : .leading),
                           removal: .move(edge: model.forward ? .leading : .trailing))
    }

    var body: some View {
        ZStack {
            page.id(model.step).transition(slide)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .safeAreaInset(edge: .top, spacing: 0) { progress }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .background(Theme.paper.ignoresSafeArea())
        .navigationTitle("Explore flights")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        // Past the first step Back goes one step, which also turns off the system's swipe out of the whole flow.
        .navigationBarBackButtonHidden(model.step > 1)
        .toolbar {
            if model.step > 1 {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Back", systemImage: "chevron.backward") { go(model.step - 1) }
                        .accessibilityIdentifier("exploreBack")
                }
            }
        }
        // The same swipe from the leading edge, one step at a time.
        .overlay(alignment: .leading) {
            if model.step > 1 {
                Color.clear.frame(width: 16).contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 30).onEnded { v in
                        if abs(v.translation.width) > 60 { go(model.step - 1) }
                    })
                    .accessibilityHidden(true)
            }
        }
        .sheet(isPresented: $dates) { datesSheet.presentationDetents([.medium, .large]) }
    }

    private func go(_ step: Int) {
        typing = false
        model.forward = step > model.step
        // A tick later, so the page leaving already has the transition for this direction.
        Task { @MainActor in
            withAnimation(reduceMotion ? .easeInOut(duration: 0.12) : .easeOut(duration: 0.24)) { model.step = step }
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 150 : 270))
            headingFocused = true
        }
    }

    private var progress: some View {
        HStack(spacing: 8) {
            ForEach(1...3, id: \.self) { n in
                Capsule().fill(n <= model.step ? Theme.blue : Theme.line).frame(height: 4)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(Theme.paper)
        .accessibilityElement()
        .accessibilityLabel(Text("Step \(model.step) of \(3)"))
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Step \(model.step) of \(3)").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.blue)
                    .accessibilityHidden(true)
                switch model.step {
                case 1: from
                case 2: occasion
                default: ideas
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func heading(_ title: LocalizedStringKey, _ sub: LocalizedStringKey?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title.weight(.bold)).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($headingFocused)
            if let sub { Text(sub).font(.subheadline).foregroundStyle(Theme.muted) }
        }
        .padding(.bottom, 12)
    }

    // MARK: Step 1

    private var from: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Where are you leaving from?", "No dates or destination needed.")
            VStack(spacing: 0) {
                field("airplane.departure", "Origin") {
                    TextField("City or airport", text: $model.origin)
                        .font(.body.weight(.semibold))
                        .focused($typing)
                        .submitLabel(.done)
                        .textInputAutocapitalization(.words)
                        .accessibilityIdentifier("exploreOrigin")
                }
                Divider().padding(.leading, 48)
                field("mappin", "Destination") { Text("Anywhere").font(.body.weight(.semibold)).foregroundStyle(Theme.ink) }
                Divider().padding(.leading, 48)
                field("calendar", "When") { Text("Anytime").font(.body.weight(.semibold)).foregroundStyle(Theme.ink) }
            }
            .background(.white, in: .rect(cornerRadius: 22))
        }
    }

    private func field(_ symbol: String, _ label: LocalizedStringKey, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.blue).frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.footnote).foregroundStyle(Theme.muted)
                value()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(minHeight: 64)
    }

    // MARK: Step 2

    private var occasion: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("What would be fun?", "Add a birthday, or skip this step.")
            tile(String(localized: "Birthday"), symbol: "birthday.cake", on: model.birthday, id: "exploreBirthday") { model.birthday.toggle() }
            if model.birthday {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Choose the day to celebrate (optional)", isOn: $model.pickDay).tint(Theme.blue)
                        .accessibilityIdentifier("explorePickDay")
                    if model.pickDay {
                        DatePicker("Day", selection: $model.day, in: Date()..., displayedComponents: .date)
                            .environment(\.timeZone, Fmt.tz)
                    }
                }
                .padding(16)
                .background(.white, in: .rect(cornerRadius: 22))
            }
            Text("Interests").font(.title3.weight(.bold)).foregroundStyle(Theme.ink).padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                ForEach(ExploreModel.options, id: \.id) { o in
                    tile(o.label, symbol: nil, on: model.interests.contains(o.id), id: "interest-\(o.id)") {
                        if model.interests.remove(o.id) == nil { model.interests.insert(o.id) }
                    }
                }
            }
        }
    }

    private func tile(_ label: String, symbol: String?, on: Bool, id: String, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 10) {
                if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
                Text(label).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if on { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .foregroundStyle(on ? Theme.blue : Theme.ink)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(on ? Theme.soft : .white, in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(on ? Theme.blue : Theme.line))
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    // MARK: Step 3

    private var ideas: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Choose a destination", nil)
            if model.service.isDemo {
                Text("Demo: these destinations are made-up examples.").font(.footnote).foregroundStyle(Theme.muted)
                    .accessibilityIdentifier("exploreDemoNote")
            }
            if model.loading {
                HStack(spacing: 10) { ProgressView(); Text("Looking for ideas…").foregroundStyle(Theme.muted) }
                    .frame(maxWidth: .infinity).padding(.top, 24)
            } else if model.error != nil || model.ideas.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(model.error ?? String(localized: "No ideas this time.")).foregroundStyle(model.error == nil ? Theme.ink : Theme.red)
                        .accessibilityIdentifier("exploreProblem")
                    HStack {
                        Button("Try again") { if let q = model.asked { Task { await model.load(q) } } }
                            .buttonStyle(.glassProminent).tint(Theme.blue)
                        Button("Edit filters") { go(2) }.buttonStyle(.glass)
                    }
                }
                .padding(.top, 8)
            } else {
                ForEach(model.ideas) { card($0) }
            }
        }
    }

    private func card(_ idea: ExploreIdea) -> some View {
        let on = model.selected == idea.id
        return Button { model.selected = idea.id } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text([idea.city, idea.country ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
                        .font(.title3.weight(.bold)).foregroundStyle(Theme.ink)
                    Spacer(minLength: 8)
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? Theme.blue : Theme.muted)
                        .accessibilityHidden(true)
                }
                if let why = idea.why { Text(why).font(.subheadline).foregroundStyle(Theme.muted) }
            }
            .multilineTextAlignment(.leading)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: .rect(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(on ? Theme.blue : Theme.line, lineWidth: on ? 2 : 1))
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("idea-\(idea.city)")
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 4) {
            switch model.step {
            case 1:
                cta("Continue", id: "exploreContinue", enabled: model.hasOrigin) { go(2) }
                note("Next, an optional occasion.")
            case 2:
                cta("See ideas", id: "exploreSeeIdeas", enabled: !model.loading) { ask(skipping: false) }
                Button("Skip this step") { ask(skipping: true) }
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    .disabled(model.loading)
                    .accessibilityIdentifier("exploreSkip")
            default:
                cta("See possible dates", id: "exploreDates", enabled: model.chosen != nil) { dates = true }
                note("Prices haven't been checked yet.")
            }
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8)
        .background(Theme.paper)
    }

    private func ask(skipping: Bool) {
        let q = model.query(skipping: skipping)
        go(3)
        // Going back and forth with the same answers keeps the ideas and the pick.
        if q != model.asked || model.ideas.isEmpty { Task { await model.load(q) } }
    }

    private func cta(_ title: LocalizedStringKey, id: String, enabled: Bool, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(title).font(.body.weight(.semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(enabled ? Theme.blue : Theme.muted.opacity(0.5), in: .capsule)
        }
        .buttonStyle(.press)
        .disabled(!enabled)
        .accessibilityIdentifier(id)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center).frame(minHeight: 32)
    }

    private var datesSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let idea = model.chosen {
                        Text(idea.city).font(.title.weight(.bold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                        if let when = idea.when { Text(when).foregroundStyle(Theme.ink).accessibilityIdentifier("exploreWhen") }
                        Text("Tripola hasn't checked any fares. Check passengers and bags on the search site before buying.")
                            .font(.subheadline).foregroundStyle(Theme.muted)
                        if let url = idea.searchURL(from: model.asked?.origin ?? model.origin, language: Bundle.main.preferredLocalizations.first ?? "en") {
                            Button { openURL(url) } label: {
                                Label("Search on Google Flights", systemImage: "arrow.up.right.square").frame(maxWidth: .infinity, minHeight: 36)
                            }
                            .buttonStyle(.glassProminent).tint(Theme.blue)
                            .accessibilityIdentifier("exploreSearchLink")
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .screenBackground()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dates = false } } }
        }
    }
}
