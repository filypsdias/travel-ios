import SwiftUI
import TravelKit

/// Share → Tripola: the post, the places it names, and the trip they go to. The person checks both, then adds.
struct SharePostView: View {
    @State var flow: SharePostFlow
    var close: () -> Void
    @State private var typed = ""
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .screenBackground()
                .navigationTitle("Add to a trip")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if !finished {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel", action: close).disabled(flow.phase == .saving).accessibilityIdentifier("sharePostCancel")
                        }
                    }
                }
        }
        .tint(Theme.blue)
        .preferredColorScheme(.light)
        .selectsNumbers()
        .task { await flow.start() }
        .sensoryFeedback(.success, trigger: finished) { _, now in now }
    }

    var finished: Bool { if case .done = flow.phase { true } else { false } }

    @ViewBuilder var content: some View {
        switch flow.phase {
        case .reading:
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text("Reading the post…").font(Theme.body).foregroundStyle(Theme.muted)
            }
            .accessibilityElement(children: .combine)
        case .signedOut:
            message("person.crop.circle", "Sign in to Tripola first", "Nothing was saved. Open the Tripola app and sign in, then share the post again.") { closeButton }
        case .noLink:
            message("link", "There's no link in this", "Share a post, a video or a web page that has a link.") { closeButton }
        case .notAvailable:
            message("clock", "Not available yet", "Sharing posts to Tripola isn't available yet.") { closeButton }
        case .locked:
            message("lock.fill", "Tripola is locked", "Locked to keep your trips private.") {
                Button { Task { await flow.start() } } label: { Text("Unlock").frame(maxWidth: 280) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .accessibilityIdentifier("sharePostUnlock")
            }
        case .consent:
            AIConsentSheet { yes in Task { if yes { await flow.agreeToAI() } else { await flow.skipAI() } } }
        case .failed(let why):
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 34)).foregroundStyle(Theme.orange)
                Text(why).font(Theme.body).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                Button { Task { await flow.start() } } label: { Text("Try again").frame(maxWidth: 280) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            }
            .padding(24)
        case .choose, .saving:
            choose
        case .done(let saved):
            done(saved).onAppear { ShareTip.usedShareMenu() }
        }
    }

    var closeButton: some View {
        Button(action: close) { Text("Close").frame(maxWidth: 280) }.buttonStyle(.borderedProminent).controlSize(.large)
            .accessibilityIdentifier("sharePostClose")
    }

    func message<B: View>(_ symbol: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey, @ViewBuilder button: () -> B) -> some View {
        VStack(spacing: 4) {
            EmptyState(symbol: symbol, title: title, text: text)
            button()
        }
        .padding(.horizontal, 16)
    }

    // MARK: Checking

    var choose: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let post = flow.post { postCard(post) }
                if flow.canBuy { purpose }
                if flow.purpose == .shopping { buySection } else { placesSection }
                tripSection
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .disabled(flow.phase == .saving)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                if let e = flow.error { Text(e).font(Theme.small).foregroundStyle(Theme.red).multilineTextAlignment(.center) }
                Button { Task { await flow.save() } } label: {
                    // As wide as its words, like the app's other bottom buttons.
                    ZStack {
                        Text(saveTitle).lineLimit(1).minimumScaleFactor(0.7).opacity(flow.phase == .saving ? 0 : 1)
                        if flow.phase == .saving { ProgressView().tint(.white) }
                    }
                    .font(.system(size: 17, weight: .semibold))
                    .frame(minHeight: 34)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(!flow.canSave)
                .accessibilityIdentifier("sharePostSave")
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(Theme.paper)
        }
    }

    var saveTitle: String {
        if let t = flow.trip { return String(localized: "Add to \(t.title)") }
        return String(localized: "Create trip and add")
    }

    func postCard(_ post: SharedPost) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: [post.source, post.author ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            if let t = post.text, !t.isEmpty { Text(verbatim: t).font(Theme.small).foregroundStyle(Theme.ink).lineLimit(3) }
        }
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sharePostCard")
    }

    /// A web page can be a place to go or a thing to buy; a shop's page starts on Shopping.
    var purpose: some View {
        Picker("Add as", selection: Binding { flow.purpose } set: { flow.choose($0) }) {
            Text("Places").tag(SharePostFlow.Purpose.places)
            Text("Shopping").tag(SharePostFlow.Purpose.shopping)
        }
        .pickerStyle(.segmented).labelsHidden()
        .accessibilityIdentifier("sharePostPurpose")
    }

    var buySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            header("Shopping")
            VStack(spacing: 0) {
                field("What to buy", $flow.buyTitle, id: "sharePostBuyTitle")
                Divider().padding(.leading, 16)
                HStack(spacing: 0) {
                    field("Price", $flow.buyPrice, id: "sharePostBuyPrice").keyboardType(.decimalPad)
                    Picker("Currency", selection: $flow.buyCurrency) {
                        ForEach(currencies, id: \.self) { c in Text(verbatim: "\(Fmt.currencySymbol(c)) · \(c)").tag(c) }
                    }
                    .labelsHidden().frame(minHeight: 44).padding(.trailing, 6)
                    .accessibilityIdentifier("sharePostBuyCurrency")
                }
                if flow.badPrice {
                    Text("Enter an amount like 1850.50 or 1,850.50.").font(.footnote).foregroundStyle(Theme.red)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.bottom, 10)
                }
                Divider().padding(.leading, 16)
                Stepper("Quantity: \(flow.buyQuantity)", value: $flow.buyQuantity, in: 1...99)
                    .padding(.horizontal, 16).frame(minHeight: 56)
            }
            .card(padding: 0)
        }
    }

    var currencies: [String] {
        let first = [flow.buyCurrency, Fmt.currency].reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return first + Currencies.codes.filter { !first.contains($0) }
    }

    @ViewBuilder var placesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            header("Places")
            if let hint { Text(hint).font(Theme.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
            if flow.noPlaceYet, !flow.places.isEmpty {
                Text("Or add the post itself and find the place later.").font(Theme.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                ForEach(flow.places) { p in
                    placeRow(p)
                    Divider().padding(.leading, 64)
                }
                if flow.canAddPlace {
                    HStack(spacing: 8) {
                        TextField("Type a place", text: $typed)
                            .focused($typing)
                            .submitLabel(.done)
                            .onSubmit(addTyped)
                            .frame(minHeight: 52)
                            .accessibilityIdentifier("sharePostType")
                        if flow.lookingUp {
                            ProgressView().frame(width: 44, height: 44)
                        } else {
                            Button("Add", action: addTyped)
                                .fontWeight(.semibold)
                                .frame(minWidth: 44, minHeight: 44)
                                .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
                                .accessibilityIdentifier("sharePostAddPlace")
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .card(padding: 0)
        }
    }

    /// Why there are no places yet, when there aren't.
    var hint: LocalizedStringKey? {
        guard flow.noPlaceYet else { return nil }
        switch flow.status {
        // Some shops refuse to be read.
        case .unreadable where flow.canBuy: return "This page can't be read. To buy something, choose Shopping and type its name. Or type a place."
        case .unreadable: return "This post can't be opened. It may be private. Type the place it's about."
        case .noPlaces: return "This post doesn't name a place. Type the place it's about."
        case .aiLimit: return "You've used today's AI help. Type the place it's about."
        case .aiUnavailable, .ok: return "Type the place this post is about."
        }
    }

    func addTyped() {
        let t = typed
        guard !flow.lookingUp, !t.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        typing = false
        Task {
            await flow.add(t)
            // Kept when it couldn't be looked up, to try again.
            if flow.error == nil { typed = "" }
        }
    }

    func placeRow(_ p: PostPlace) -> some View {
        let on = flow.picked.contains(p.id)
        return Button { flow.toggle(p) } label: {
            HStack(spacing: 12) {
                KindIcon(kind: p.kind, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: p.title).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                    if let l = p.location, !l.isEmpty { Text(verbatim: l).font(.system(size: 13)).foregroundStyle(Theme.muted) }
                    if let far = p.otherCountry(than: flow.trip) { Text("This place seems to be in another country (\(far)), and this trip doesn't go there.").font(.system(size: 13)).foregroundStyle(Theme.overage).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("otherCountry") }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                check(on)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("sharePostPlace")
    }

    func check(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 22))
            .foregroundStyle(on ? Theme.blue : Theme.muted.opacity(0.5))
            .accessibilityHidden(true)
    }

    func header(_ title: LocalizedStringKey) -> some View {
        Text(title).font(Theme.title).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
    }

    var tripSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            header("Trip")
            VStack(spacing: 0) {
                NavigationLink { SharePostTrips(flow: flow) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: flow.trip == nil ? "plus" : "suitcase.rolling.fill")
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.blue)
                            .frame(width: 36, height: 36).background(Theme.soft, in: .rect(cornerRadius: 11))
                        VStack(alignment: .leading, spacing: 2) {
                            if let t = flow.trip {
                                Text(verbatim: t.title).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                                Text(verbatim: t.when).font(.system(size: 13)).foregroundStyle(Theme.muted)
                            } else {
                                Text("New trip").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if flow.trip != nil, flow.tripId == flow.suggested { Badge(text: "Suggested") }
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .frame(minHeight: 56)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sharePostTrip")
                if flow.trip == nil {
                    Divider().padding(.leading, 16)
                    field("Trip name", $flow.newTitle, id: "sharePostNewTitle")
                    Divider().padding(.leading, 16)
                    field("Destinations", $flow.newDestinations, id: "sharePostNewDestinations")
                }
            }
            .card(padding: 0)
        }
    }

    func field(_ label: LocalizedStringKey, _ text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted).accessibilityHidden(true)
            TextField(label, text: text).font(Theme.body).submitLabel(.done).accessibilityIdentifier(id)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .frame(minHeight: 56)
    }

    // MARK: Saved

    func done(_ s: PostSaved) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 54)).foregroundStyle(Theme.green)
            Text("Added to \(s.title)").font(Theme.display(24)).foregroundStyle(Theme.ink)
                .accessibilityIdentifier("sharePostDone")
            Group {
                if flow.purpose == .shopping { Text("Find it in Lists › Shopping. Money shows what's still to buy.") }
                else if s.added == 0 { Text("These places were already on this trip. Find them in Plan › Days › Saved ideas.") }
                else { Text("\(s.added) ideas saved. Find them in Plan › Days › Saved ideas, with the link to the post.") }
            }
            .font(Theme.body).foregroundStyle(Theme.muted)
            Button(action: close) { Text("Done").frame(maxWidth: 280) }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .padding(.top, 10)
                .accessibilityIdentifier("sharePostFinish")
        }
        .multilineTextAlignment(.center)
        .padding(24)
    }
}

/// The other trips the post can go to: a new one, the coming ones, then past ones.
struct SharePostTrips: View {
    var flow: SharePostFlow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                row(nil) { Label("New trip", systemImage: "plus").foregroundStyle(Theme.ink) }
                    .accessibilityIdentifier("sharePostTrip-new")
            }
            section("Your trips", flow.trips.filter { $0.past != true })
            section("Past trips", flow.trips.filter { $0.past == true })
        }
        .navigationTitle("Choose a trip")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder func section(_ title: LocalizedStringKey, _ trips: [PostTrip]) -> some View {
        if !trips.isEmpty {
            Section(title) {
                ForEach(trips) { t in
                    row(t.id) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(verbatim: t.title).foregroundStyle(Theme.ink)
                                if t.id == flow.suggested { Badge(text: "Suggested") }
                            }
                            Text(verbatim: t.when).font(.system(size: 13)).foregroundStyle(Theme.muted)
                        }
                    }
                    .accessibilityIdentifier("sharePostTrip-\(t.id)")
                }
            }
        }
    }

    func row<L: View>(_ id: Int?, @ViewBuilder label: () -> L) -> some View {
        Button { flow.choose(trip: id); dismiss() } label: {
            HStack {
                label()
                Spacer(minLength: 0)
                if flow.tripId == id { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Theme.blue) }
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityAddTraits(flow.tripId == id ? .isSelected : [])
    }
}
