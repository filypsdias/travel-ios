import SwiftUI
import TravelKit

// Must-see places (board 5): after interests and needs, before the draft. Every place is a real Wikipedia article the
// server checked (inside the destination, with a Commons photo whose credit shows); every word comes from the server
// (`labels`) in the person's language.

/// A place's Commons photo, or a soft tile while it loads (or when there is none).
struct MustPhoto: View {
    var place: MustPlace
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.soft, Color(hex: 0xD6E6FF)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: place.wish ? "sparkles" : "building.columns.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.blue.opacity(0.5))
            if let s = place.photo, let url = URL(string: s) {
                AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                }
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

/// W12a: "Anything you already want to see?" A search box returning real places (photo, name, type · area, ⊕);
/// picks become dark 📌 pills with ✕; free text becomes a wish. "Done · show me ideas" or "Nothing in mind yet".
struct MustPickWidget: View {
    var props: PlanUI.MustPick
    var search: (String) async -> [MustPlace]
    var send: (String, PlanAnswer) -> Void
    @State private var query = ""
    @State private var results: [MustPlace] = []
    @State private var searching = false
    @State private var pins: [MustPlace]
    @FocusState private var focused: Bool

    init(props: PlanUI.MustPick, search: @escaping (String) async -> [MustPlace], send: @escaping (String, PlanAnswer) -> Void) {
        self.props = props; self.search = search; self.send = send
        _pins = State(initialValue: props.pins)
    }

    var l: MustLabels { props.labels }
    var typed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !pins.isEmpty {
                Flow(spacing: 6) {
                    ForEach(pins) { p in pill(p) }
                }
                .transition(.opacity)
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                TextField(l["search"], text: $query)
                    .focused($focused)
                    .submitLabel(.done)
                    .autocorrectionDisabled()
                    .onSubmit { if results.isEmpty && typed.count >= 2 { add(.wish(typed)) } }
                    .accessibilityIdentifier("mustSearch")
                if searching { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background(.white, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(focused ? Theme.blue.opacity(0.5) : Theme.line, lineWidth: 1))

            if typed.count >= 2 {
                VStack(spacing: 0) {
                    ForEach(results.filter { r in !pins.contains { $0.key == r.key } }) { r in
                        row(r)
                        Divider().padding(.leading, 64)
                    }
                    if !searching && results.isEmpty {
                        Text(verbatim: l["noResults"]).font(.system(size: 13)).foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.top, 10)
                    }
                    // Not on the list (a show, a kind of place): kept in the person's own words.
                    Button { add(.wish(typed)) } label: {
                        Label { Text(verbatim: l.text("addText", ["text": typed])).lineLimit(1) } icon: { Image(systemName: "plus.circle.fill") }
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.blue)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(12).contentShape(.rect)
                    }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("mustAddText")
                }
                .background(.white, in: .rect(cornerRadius: 14))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Button {
                if pins.isEmpty { send(l["none"], .mustNone) } else { send(pins.map(\.name).joined(separator: ", "), .mustPins(pins)) }
            } label: {
                Text(verbatim: l["done"]).font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(.glassProminent)
            .disabled(pins.isEmpty)
            .accessibilityIdentifier("mustDone")
            Button { send(l["none"], .mustNone) } label: {
                Text(verbatim: l["none"]).font(.system(size: 14, weight: .medium)).frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("mustNone")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
        .animation(Theme.spring, value: pins)
        .animation(Theme.spring, value: typed.count >= 2)
        .sensoryFeedback(.selection, trigger: pins.count)
        // Debounced: asks the server 300 ms after the last key.
        .task(id: typed) {
            guard typed.count >= 2 else { results = []; searching = false; return }
            searching = true
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            let found = await search(typed)
            guard !Task.isCancelled else { return }
            withAnimation(Theme.spring) { results = found; searching = false }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mustPickWidget")
    }

    func add(_ p: MustPlace) {
        guard pins.count < 8, !pins.contains(where: { $0.key == p.key || $0.name.lowercased() == p.name.lowercased() }) else { query = ""; return }
        pins.append(p)
        query = ""; results = []
    }

    func row(_ r: MustPlace) -> some View {
        Button { add(r) } label: {
            HStack(spacing: 12) {
                MustPhoto(place: r).frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: r.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    if let d = r.desc { Text(verbatim: d).font(.system(size: 12.5)).foregroundStyle(Theme.muted).lineLimit(1) }
                }
                Spacer(minLength: 4)
                Image(systemName: "plus.circle.fill").font(.system(size: 22)).foregroundStyle(Theme.blue)
            }
            .padding(.horizontal, 10).padding(.vertical, 8).contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityLabel(Text(verbatim: l.text("add", ["name": r.name])))
        .accessibilityIdentifier("mustResult-\(r.name)")
    }

    func pill(_ p: MustPlace) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: "📌 " + p.name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
            Button { withAnimation(Theme.spring) { pins.removeAll { $0.key == p.key } } } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .heavy)).frame(width: 20, height: 20).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: l.text("remove", ["name": p.name])))
            .accessibilityIdentifier("mustRemove-\(p.name)")
        }
        .foregroundStyle(.white)
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 6)
        .background(Theme.ink, in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mustPin-\(p.name)")
    }
}

/// W12b: about five suggested places, one card at a time: swipe left to skip, right for ♥ (or the two buttons),
/// progress dots and haptics; with Reduce Motion the cards change without moving. Then the recap.
struct MustCardsWidget: View {
    var props: PlanUI.MustCards
    /// The recap opened: the chat scrolls so "Show 5 more spots" is above the message box.
    var onRecap: () -> Void = {}
    var send: (String, PlanAnswer) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 0
    /// Every answer so far, earlier rounds included (keys).
    @State private var liked: [String]
    @State private var skipped: [String]
    @State private var recap: Bool
    @State private var drag: CGSize = .zero
    @State private var tick = 0

    init(props: PlanUI.MustCards, onRecap: @escaping () -> Void = {}, send: @escaping (String, PlanAnswer) -> Void) {
        self.props = props; self.onRecap = onRecap; self.send = send
        _liked = State(initialValue: props.liked.map(\.key))
        _skipped = State(initialValue: props.skipped.map(\.key))
        _recap = State(initialValue: props.cards.isEmpty)
    }

    var l: MustLabels { props.labels }
    var all: [MustPlace] { props.liked + props.skipped + props.cards }
    func place(_ key: String) -> MustPlace? { all.first { $0.key == key } }
    var likedPlaces: [MustPlace] { liked.compactMap(place) }
    var skippedPlaces: [MustPlace] { skipped.compactMap(place) }
    var count: Int { props.pins.count + liked.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if recap { recapView.transition(.opacity) } else { cardsView.transition(.opacity) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? nil : Theme.spring, value: recap)
        .onChange(of: recap) { _, open in if open { onRecap() } }
        .sensoryFeedback(trigger: tick) { _, _ in .impact(weight: .medium) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mustCardsWidget")
    }

    // MARK: Cards

    var cardsView: some View {
        VStack(spacing: 12) {
            if props.cards.indices.contains(index) {
                card(props.cards[index])
                    .id(props.cards[index].key)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .scale(scale: 0.94).combined(with: .opacity), removal: .opacity))
            }
            HStack(spacing: 6) {
                ForEach(props.cards.indices, id: \.self) { i in
                    Capsule().fill(i == index ? Theme.blue : i < index ? Theme.blue.opacity(0.35) : Theme.line)
                        .frame(width: i == index ? 18 : 7, height: 7)
                }
                Spacer()
                Text(verbatim: l.text("ofN", ["i": "\(min(index + 1, props.cards.count))", "n": "\(props.cards.count)"]))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("mustProgress")
            HStack(spacing: 10) {
                Button { decide(false) } label: {
                    Label { Text(verbatim: l["skip"]) } icon: { Image(systemName: "xmark") }
                        .font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(.glass)
                .accessibilityIdentifier("mustSkip")
                Button { decide(true) } label: {
                    Label { Text(verbatim: l["interested"]) } icon: { Image(systemName: "heart.fill") }
                        .font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("mustLike")
            }
            Text(verbatim: l["estimates"]).font(.system(size: 12)).foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            if count > 0 {
                Button { withAnimation(Theme.spring) { recap = true } } label: {
                    Text(verbatim: l.text("draftN", ["n": "\(count)"])).font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("mustToRecap")
            }
        }
    }

    func card(_ p: MustPlace) -> some View {
        let x = reduceMotion ? 0 : drag.width
        return VStack(alignment: .leading, spacing: 0) {
            MustPhoto(place: p)
                .frame(height: 190).frame(maxWidth: .infinity)
                .overlay(alignment: .bottomLeading) {
                    if let c = p.credit {
                        Text(verbatim: l["photo"] + ": " + c).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
                            .foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.black.opacity(0.45), in: .capsule).padding(8)
                            .accessibilityIdentifier("mustCredit")
                    }
                }
                .overlay {
                    // The verdict the swipe would give, growing with it.
                    if !reduceMotion && abs(drag.width) > 20 {
                        Image(systemName: drag.width > 0 ? "heart.fill" : "xmark")
                            .font(.system(size: 44, weight: .bold)).foregroundStyle(.white)
                            .padding(22).background((drag.width > 0 ? Theme.red : Theme.ink).opacity(0.75), in: .circle)
                            .opacity(min(1, abs(drag.width) / 110))
                    }
                }
            VStack(alignment: .leading, spacing: 8) {
                if let t = p.tag {
                    Text(verbatim: "✓ " + t).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color(hex: 0x1A7F37))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color(hex: 0xE8F7EC), in: .capsule)
                        .accessibilityIdentifier("mustTag")
                }
                Text(verbatim: p.name).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("mustCardName")
                ForEach(p.bullets.prefix(3), id: \.self) { b in
                    Text(verbatim: b).font(.system(size: 14.5)).foregroundStyle(Theme.ink.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: .rect(cornerRadius: 24))
        .clipShape(.rect(cornerRadius: 24))
        .shadow(color: Color(hex: 0x14284F).opacity(0.08), radius: 12, y: 4)
        .offset(x: x)
        .rotationEffect(.degrees(Double(x) / 22), anchor: .bottom)
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { v in if abs(v.translation.width) > abs(v.translation.height) { drag = v.translation } }
                .onEnded { v in
                    let w = abs(v.predictedEndTranslation.width) > abs(v.translation.width) ? v.predictedEndTranslation.width : v.translation.width
                    if abs(w) > 110 && abs(v.translation.width) > abs(v.translation.height) { decide(w > 0) }
                    else { withAnimation(Theme.spring) { drag = .zero } }
                }
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mustCard")
        .accessibilityHint(Text(verbatim: l["skip"] + " / " + l["interested"]))
        .accessibilityAction(named: Text(verbatim: l["interested"])) { decide(true) }
        .accessibilityAction(named: Text(verbatim: l["skip"])) { decide(false) }
    }

    /// ♥ or Skip for the card in view; after the last one, the recap.
    func decide(_ like: Bool) {
        guard props.cards.indices.contains(index) else { return }
        let key = props.cards[index].key
        liked.removeAll { $0 == key }; skipped.removeAll { $0 == key }
        if like { liked.append(key) } else { skipped.append(key) }
        tick += 1
        let next = { drag = .zero; index += 1; if index >= props.cards.count { recap = true } }
        if reduceMotion { next() } else {
            // Off the side it was swiped (or tapped) towards, then the next card.
            withAnimation(.easeIn(duration: 0.18)) { drag = CGSize(width: like ? 520 : -520, height: 0) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { withAnimation(Theme.spring) { next() } }
        }
    }

    // MARK: Recap

    var recapView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: l.text("recap", ["n": "\(props.days)"])).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(props.pins) { p in recapRow(p, mark: "📌", label: l["yours"]) }
            ForEach(likedPlaces) { p in recapRow(p, mark: "♥", label: l["liked"]) }
            if !skippedPlaces.isEmpty {
                HStack(spacing: 6) {
                    Text(verbatim: l.text("skippedN", ["n": "\(skippedPlaces.count)"]) + " · " + skippedPlaces.map(\.name).joined(separator: ", "))
                        .font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(2)
                        .accessibilityIdentifier("mustSkipped")
                    Button(l["undo"]) {
                        withAnimation(Theme.spring) { liked += skipped.filter { !liked.contains($0) }; skipped = [] }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityIdentifier("mustUndo")
                }
            }
            Text(verbatim: l["moreIdeas"]).font(.system(size: 13)).foregroundStyle(Theme.muted)
            Button {
                let names = (props.pins + likedPlaces).map(\.name).joined(separator: ", ")
                send([l["draft"], names].filter { !$0.isEmpty }.joined(separator: " · "), .mustCards(liked: liked, skipped: skipped, more: false))
            } label: {
                Label { Text(verbatim: l["draft"]) } icon: { Image(systemName: "sparkles") }
                    .font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(.glassProminent)
            .accessibilityIdentifier("mustDraft")
            Button { send(l["more"], .mustCards(liked: liked, skipped: skipped, more: true)) } label: {
                Text(verbatim: l["more"]).font(.system(size: 14, weight: .medium)).frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("mustMore")
        }
        .card(radius: 22)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mustRecap")
    }

    func recapRow(_ p: MustPlace, mark: String, label: String) -> some View {
        HStack(spacing: 10) {
            MustPhoto(place: p).frame(width: 40, height: 40).clipShape(.rect(cornerRadius: 9))
            Text(verbatim: p.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
            Spacer(minLength: 4)
            Text(verbatim: mark + " " + label).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(mark == "♥" ? Theme.red : .white)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(mark == "♥" ? Theme.red.opacity(0.1) : Theme.ink, in: .capsule)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mustRecap-\(p.name)")
    }
}
