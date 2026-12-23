import StoreKit
import SwiftUI
import TravelKit

/// A step after the list of plans.
private enum PlanStep: Hashable {
    /// Which trip a Trip Pass is for.
    case pick
    /// Everything about one purchase, before Apple asks for the payment. A pass brings its trip along: read from the
    /// sheet's state, the page could open before the choice arrived there, with no trip and no way to buy.
    case review(String, trip: Int?)
}

/// Choose a plan, then the trip a pass is for, then a review of exactly what is about to be paid. Opens by itself when
/// something needs a plan, or from See plans. The same steps and sentences as the website (travel PlansHost.tsx).
struct PlansSheet: View {
    var need: PlanNeed
    var service: any TravelService
    var scene: UIScene
    var done: (Bool) -> Void
    @State private var store = PlanStore.shared
    @State private var path: [PlanStep] = []
    @State private var trips: [TripSummary] = []
    @State private var tripId: Int?
    @State private var loaded = false
    @State private var restoring = false
    @State private var error: String?
    @State private var note: String?
    /// The plan that was just bought or put on a trip.
    @State private var bought: String?

    /// Trips a pass can still be bought for.
    private var open: [TripSummary] { trips.filter { ($0.endDate ?? "9") >= Fmt.today() } }
    private var trip: TripSummary? { trips.first { $0.id == tripId } }
    /// The trip's own plan ran out of requests: another pass wouldn't help it.
    private var coveredHere: Bool { need.tripId != nil && need.isPaidAllowance }

    var body: some View {
        NavigationStack(path: $path) {
            page(bought == nil ? String(localized: "Choose a plan") : "") {
                if let bought { allSet(bought) } else { choose }
            }
            .navigationDestination(for: PlanStep.self) { step in
                switch step {
                case .pick: page(String(localized: "Which trip is it for?")) { pick }
                case .review(let id, let trip): page(PlanWords.name(id)) { review(id, tripId: trip) }
                }
            }
        }
        .task { await load() }
        .sensoryFeedback(.success, trigger: bought) { _, now in now != nil }
    }

    private func page(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content() }.padding(16)
        }
        .screenBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { done(bought != nil) }.accessibilityIdentifier("closePlans")
            }
        }
    }

    // MARK: The plans

    @ViewBuilder private var choose: some View {
        Text("A plan works for everyone on the trip, on the web and on the iPhone.").font(Theme.body).foregroundStyle(Theme.muted)
        if let why = PlanWords.needed(need) { PlanNotice(why, symbol: "info.circle.fill", color: Theme.blue).accessibilityIdentifier("planWhy") }
        if let note { PlanNotice(note, symbol: "checkmark.circle.fill", color: Theme.green).accessibilityIdentifier("planNote") }
        if let error { PlanNotice(error, symbol: "exclamationmark.triangle.fill", color: Theme.orange).accessibilityIdentifier("planError") }
        if !loaded {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
        } else if let b = store.billing, b.enabled {
            PlanShopNotice(store: store)
            VStack(spacing: 0) {
                row(symbol: "checkmark", name: PlanWords.name(nil), text: String(localized: "Planning by hand, shared lists and expenses"), current: b.annual == nil && !coveredHere)
                if let p = b.onSale(PlanID.tripPass), !coveredHere { Divider(); planRow(p, "ticket", String(localized: "One trip · Everyone on it"), current: false) }
                if let p = b.onSale(PlanID.annual) { Divider(); planRow(p, "calendar", String(localized: "Every trip you own · Renews yearly"), current: b.annual != nil) }
            }
            .card(padding: 0)
            if let p = b.onSale(PlanID.priceWatch) {
                Text("Separate subscription").font(Theme.small.weight(.semibold)).foregroundStyle(Theme.muted).padding(.horizontal, 4)
                planRow(p, "bell", String(localized: "Flight price alerts · Renews monthly"), current: b.purchases?.contains { $0.product == p.id && $0.isActive } == true)
                    .card(padding: 0)
            }
            includes(b)
        }
        footer
    }

    private func planRow(_ p: PlanProduct, _ symbol: String, _ text: String, current: Bool) -> some View {
        Button {
            path.append(p.id == PlanID.tripPass && tripId == nil ? .pick : .review(p.id, trip: tripId))
        } label: {
            row(symbol: symbol, name: PlanWords.name(p.id), price: store.products[p.id].map { PlanWords.each($0.displayPrice, p) }, text: text, current: current, opens: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("plan-\(p.id)")
    }

    private func row(symbol: String, name: String, price: String? = nil, text: String, current: Bool, opens: Bool = false) -> some View {
        HStack(spacing: 12) {
            PlanTile(symbol: symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(Theme.body.weight(.semibold)).foregroundStyle(Theme.ink)
                if let price { Text(price).font(Theme.small.weight(.semibold)).foregroundStyle(Theme.ink) }
                Text(text).font(Theme.small).foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if current { Badge(text: "Current", color: Theme.green) }
            if opens { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true) }
        }
        .padding(16)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func includes(_ b: Billing) -> some View {
        let pass = b.onSale(PlanID.tripPass), annual = b.onSale(PlanID.annual)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Both plans include").font(Theme.title)
            line("sparkles", String(localized: "AI requests: \(PlanWords.number(pass?.ai ?? 0)) for a trip with the Trip Pass, \(PlanWords.number(annual?.ai ?? 0)) a month with the annual plan"))
            line("doc.text.viewfinder", String(localized: "Bookings read from PDFs and screenshots"))
            line("airplane", String(localized: "Live flights and boarding passes"))
            line("arrow.down.circle", String(localized: "Trips saved for use without internet"))
            line("bell", String(localized: "Smart reminders"))
            line("checklist", String(localized: "Suggested checklists for weather, packing and toddlers"))
            line("star", String(localized: "AI trip review"))
            line("photo.on.rectangle", String(localized: "\(PlanWords.space((pass ?? annual)?.photoBytes ?? 0)) of photos per trip"))
        }
        .foregroundStyle(Theme.ink)
        .card()
    }

    private func line(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Theme.blue).frame(width: 22).accessibilityHidden(true)
            Text(text).font(Theme.body)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Free, always: trips, itinerary, map, notes, bookings added by hand, invites and expense splitting.")
            if store.billing?.ownAi != true { Text("With your own AI key, AI requests have no limit on any plan.") }
            Button { Task { await restore() } } label: {
                HStack(spacing: 8) { Text("Restore purchases"); if restoring { ProgressView() } }
            }
            .disabled(restoring)
            .accessibilityIdentifier("restorePurchases")
            PlanLinks()
        }
        .font(Theme.small).foregroundStyle(Theme.muted)
        .padding(.horizontal, 4)
    }

    // MARK: The trip, and the review

    @ViewBuilder private var pick: some View {
        if open.isEmpty {
            PlanNotice(String(localized: "Create a trip first, then buy its pass."), symbol: "info.circle.fill", color: Theme.blue)
        } else {
            VStack(spacing: 0) {
                ForEach(open) { t in
                    if t.id != open.first?.id { Divider() }
                    Button {
                        tripId = t.id
                        path.append(.review(PlanID.tripPass, trip: t.id))
                    } label: {
                        row(symbol: "suitcase", name: t.title, text: t.startDate == nil ? String(localized: "No dates yet") : Fmt.range(t.startDate, t.endDate), current: false, opens: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pickTrip-\(t.id)")
                }
            }
            .card(padding: 0)
        }
    }

    private func review(_ id: String, tripId: Int?) -> some View {
        let trip = trips.first { $0.id == tripId }
        // Asked for one trip: the pass is for that one.
        let another: (() -> Void)? = id == PlanID.tripPass && need.tripId == nil && open.count > 1 ? { path = [.pick] } : nil
        return PlanReview(id: id, trip: id == PlanID.tripPass ? trip : nil,
                   notYours: id == PlanID.annual && need.tripId != nil && trip != nil && trip?.role != .owner,
                   service: service, scene: scene,
                   another: another) {
            PlansPrompt.bought()
            withAnimation(Theme.spring) { bought = id; path = [] }
        }
        .id("\(id)-\(tripId ?? 0)")
    }

    // MARK: Bought

    private func allSet(_ id: String) -> some View {
        let p = store.billing?.purchases?.first { $0.product == id && $0.isActive && (id != PlanID.tripPass || $0.tripId == tripId) }
        return VStack(spacing: 24) {
            VStack(spacing: 14) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(Theme.green)
                Text("\(PlanWords.name(id)) is on").font(Theme.display(26)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                Text(id == PlanID.priceWatch ? String(localized: "You can add your first route now.") : String(localized: "Everything in your plan is unlocked, here and on the web."))
                    .font(Theme.body).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("planBought")
            if let p, let date = PlanWords.date(p.until) {
                VStack(spacing: 0) {
                    if let title = p.tripTitle { PlanFact(String(localized: "Trip"), title); Divider() }
                    PlanFact(p.renews == true ? String(localized: "Next renewal") : String(localized: "Works until"), date)
                }
                .card(padding: 0)
            }
        }
        .padding(.vertical, 40)
    }

    private func load() async {
        tripId = tripId ?? need.tripId
        do {
            async let list = service.trips()
            try await store.load(service)
            trips = try await list
        } catch { self.error = PlanWords.text(error) }
        withAnimation { loaded = true }
    }

    private func restore() async {
        restoring = true; error = nil; note = nil
        defer { restoring = false }
        do {
            let n = try await store.restore(service)
            withAnimation { note = n > 0 ? String(localized: "Your purchases are restored.") : String(localized: "There's nothing to restore on this Apple Account.") }
        } catch StoreKitError.userCancelled {
        } catch { withAnimation { self.error = PlanWords.buying(error) } }
    }
}

/// One purchase before it's paid: the price, who it covers, when it ends or renews, how to cancel and get the money back.
/// Or why there's nothing to pay: someone's plan already covers the trip, or the person has the plan.
private struct PlanReview: View {
    var id: String
    var trip: TripSummary?
    var notYours: Bool
    var service: any TravelService
    var scene: UIScene
    var another: (() -> Void)?
    var finish: () -> Void
    @State private var store = PlanStore.shared
    @State private var quote: PlanQuote?
    @State private var loaded = false
    @State private var failed = false
    @State private var busy = false
    @State private var error: String?
    @State private var note: String?

    private var product: PlanProduct? { store.billing?.onSale(id) }
    private var price: String? { store.products[id]?.displayPrice }
    private var spare: Purchase? { id == PlanID.tripPass ? store.billing?.unusedPass : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let trip { Text(verbatim: trip.title).font(Theme.body).foregroundStyle(Theme.muted) }
            if let error { PlanNotice(error, symbol: "exclamationmark.triangle.fill", color: Theme.orange).accessibilityIdentifier("planError") }
            if let note { PlanNotice(note, symbol: "clock.fill", color: Theme.blue).accessibilityIdentifier("planNote") }
            if failed {
                Button("Try again") { Task { await load() } }.font(Theme.body).padding(.horizontal, 4)
            } else if !loaded {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
            } else if let x = quote?.blocked {
                blocked(x)
            } else if let product {
                offer(product)
            }
        }
        .task { await load() }
    }

    @ViewBuilder private func offer(_ p: PlanProduct) -> some View {
        PlanShopNotice(store: store)
        if notYours {
            PlanNotice(String(localized: "This trip belongs to someone else, so only a Trip Pass unlocks it. The annual plan covers the trips you own."), symbol: "info.circle.fill", color: Theme.blue)
        }
        if spare != nil {
            PlanNotice(String(localized: "You already have a pass that isn't on a trip. Use it here and pay nothing."), symbol: "ticket", color: Theme.green)
        } else if let price {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.interval == nil ? String(localized: "One-time payment") : String(localized: "Charged today")).font(Theme.small).foregroundStyle(Theme.muted)
                Text(price).font(Theme.display(28)).foregroundStyle(Theme.ink).accessibilityIdentifier("planPrice")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
        facts(p)
        VStack(alignment: .leading, spacing: 8) {
            Text("Cancellation and refunds").font(Theme.body.weight(.semibold)).foregroundStyle(Theme.ink)
            if p.interval == "year" { Text("Renews every year until you cancel. Cancel at least a day before it renews, in the iPhone's Settings: your name, then Subscriptions.") }
            if p.interval == "month" { Text("Renews every month until you cancel. Cancel at least a day before it renews, in the iPhone's Settings: your name, then Subscriptions.") }
            Text("Changed your mind? You can ask for all your money back within 7 days of buying, or 14 days in the European Union and the United Kingdom. Apple handles refunds for iPhone purchases.")
            Link("Ask Apple for a refund", destination: URL(string: "https://reportaproblem.apple.com")!)
        }
        .font(Theme.small).foregroundStyle(Theme.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        otherTrip
        if id == PlanID.tripPass, trip == nil {
            Text("Choose the trip this pass is for.").font(Theme.small).foregroundStyle(Theme.muted)
        } else if let spare, let trip {
            big(String(localized: "Use the pass you already have"), id: "useSparePass") {
                try await store.use(pass: spare.id, trip: trip.id, service: service)
                finish()
            }
        } else if store.canBuy, let price {
            big(String(localized: "Buy for \(price)"), id: "buy-\(id)") {
                switch try await store.buy(id, trip: trip?.id, service: service, scene: scene) {
                case .bought: finish()
                case .waiting: withAnimation { note = String(localized: "Waiting for approval. The plan starts as soon as the purchase is approved.") }
                case .cancelled: break
                }
            }
        }
        PlanLinks().font(Theme.small).padding(.horizontal, 4)
    }

    private func facts(_ p: PlanProduct) -> some View {
        let who = switch p.id {
        case PlanID.tripPass: String(localized: "Everyone on the trip")
        case PlanID.annual: String(localized: "Everyone on the trips you own")
        default: String(localized: "Only you")
        }
        var all: [(String, String)] = []
        if let d = PlanWords.date(quote?.until) { all.append((String(localized: "Works until"), d)) }
        all.append((String(localized: "Who it covers"), who))
        if p.interval == nil {
            all.append((String(localized: "Renewal"), String(localized: "Doesn't renew")))
        } else {
            if let d = PlanWords.date(quote?.renewsAt) { all.append((String(localized: "Next renewal"), d)) }
            if let price { all.append((p.interval == "year" ? String(localized: "Then every year") : String(localized: "Then every month"), price)) }
        }
        if let ai = p.ai { all.append((String(localized: "AI requests"), p.interval == nil ? PlanWords.number(ai) : String(localized: "\(PlanWords.number(ai)) a month"))) }
        if let bytes = p.photoBytes { all.append((String(localized: "Photos"), String(localized: "\(PlanWords.space(bytes)) per trip"))) }
        if p.id != PlanID.priceWatch { all.append((PlanWords.name(PlanID.priceWatch), String(localized: "Not included"))) }
        return VStack(spacing: 0) {
            ForEach(Array(all.enumerated()), id: \.offset) { i, f in
                if i > 0 { Divider() }
                PlanFact(f.0, f.1)
            }
        }
        .card(padding: 0)
    }

    @ViewBuilder private func blocked(_ x: PlanQuote.Blocked) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(headline(x)).font(Theme.body.weight(.semibold)).foregroundStyle(Theme.ink)
            if x.code == "already_covered" { Text("Everyone on it has access, so there's nothing to pay.") }
            if let d = PlanWords.date(x.until) { Text(x.renews == true ? String(localized: "Renews on \(d)") : String(localized: "Until \(d)")) }
        }
        .font(Theme.small).foregroundStyle(Theme.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("planBlocked")
        otherTrip
    }

    private func headline(_ x: PlanQuote.Blocked) -> String {
        guard x.code == "already_covered" else { return PlanWords.text(APIError(status: 409, message: String(localized: "This plan isn't available yet."), reason: x.code)) }
        if x.mine == true { return String(localized: "Your plan already covers this trip") }
        return x.by.map { String(localized: "\($0) already has a plan that covers this trip") } ?? String(localized: "This trip already has a plan.")
    }

    @ViewBuilder private var otherTrip: some View {
        if let another { Button("Choose another trip", action: another).font(Theme.body).padding(.horizontal, 4).accessibilityIdentifier("anotherTrip") }
    }

    private func big(_ title: String, id: String, _ action: @escaping () async throws -> Void) -> some View {
        Button { Task { await run(action) } } label: {
            ZStack {
                Text(title).opacity(busy ? 0 : 1)
                if busy { ProgressView() }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
        .disabled(busy)
        .accessibilityIdentifier(id)
    }

    private func load() async {
        failed = false; error = nil
        do { quote = try await service.billingQuote(product: id, trip: trip?.id); loaded = true }
        catch is CancellationError {}
        catch { self.error = PlanWords.text(error); failed = true }
    }

    private func run(_ action: () async throws -> Void) async {
        busy = true; error = nil; note = nil
        defer { busy = false }
        do { try await action() }
        catch StoreKitError.userCancelled {}
        catch {
            withAnimation { self.error = PlanWords.buying(error) }
            // Someone else may have just paid for this trip.
            if let q = try? await service.billingQuote(product: id, trip: trip?.id) { quote = q }
        }
    }
}

/// Why nothing can be bought here, or that the money isn't real.
private struct PlanShopNotice: View {
    var store: PlanStore
    var body: some View {
        if !store.canBuy || store.products.isEmpty {
            PlanNotice(String(localized: "Plans can't be bought here right now."), symbol: "info.circle.fill", color: Theme.muted).accessibilityIdentifier("planUnavailable")
        } else if store.billing?.live != true {
            PlanNotice(String(localized: "Test mode: no real money is charged."), symbol: "info.circle.fill", color: Theme.orange)
        }
    }
}

private struct PlanNotice: View {
    var text: String
    var symbol: String
    var color: Color
    init(_ text: String, symbol: String, color: Color) { self.text = text; self.symbol = symbol; self.color = color }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            Text(text).font(Theme.small).foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(color.opacity(0.10), in: .rect(cornerRadius: Theme.rMd))
    }
}

private struct PlanTile: View {
    var symbol: String
    var body: some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.blue)
            .frame(width: 36, height: 36)
            .background(Theme.blue.opacity(0.10), in: .rect(cornerRadius: 11))
            .accessibilityHidden(true)
    }
}

/// "Works until   31 January 2027"
private struct PlanFact: View {
    var name: String
    var value: String
    init(_ name: String, _ value: String) { self.name = name; self.value = value }
    var body: some View {
        HStack(spacing: 16) {
            Text(name).foregroundStyle(Theme.muted)
            Spacer(minLength: 0)
            Text(verbatim: value).fontWeight(.semibold).foregroundStyle(Theme.ink).multilineTextAlignment(.trailing)
        }
        .font(Theme.body)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

private struct PlanLinks: View {
    var body: some View {
        HStack(spacing: 20) {
            Link("Terms of Use", destination: Legal.url("terms"))
            Link("Privacy policy", destination: Legal.url("privacy"))
        }
    }
}

private extension PlanWords {
    /// "R$ 29,90 once", "R$ 89,90 a year", from the App Store's own price.
    static func each(_ price: String, _ p: PlanProduct) -> String {
        switch p.interval {
        case "year": String(localized: "\(price) a year")
        case "month": String(localized: "\(price) a month")
        default: String(localized: "\(price) once")
        }
    }

    /// Why a purchase didn't go through, the App Store's own trouble included.
    static func buying(_ error: Error) -> String {
        error is StoreKitError ? String(localized: "The App Store isn't answering right now. Try again in a few minutes.") : text(error)
    }
}

/// One allowance: "AI requests  12 of 500" with a bar.
struct UsageRow: View {
    var label: LocalizedStringKey
    var used: Int
    var limit: Int
    /// The numbers, when they aren't plain counts ("48 MB of 200 MB").
    var text: String?
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).foregroundStyle(Theme.muted)
                Spacer(minLength: 12)
                Text(text ?? String(localized: "\(PlanWords.number(used)) of \(PlanWords.number(limit))")).foregroundStyle(Theme.ink).fontWeight(.semibold)
            }
            ProgressView(value: Double(min(used, limit)), total: Double(max(limit, 1)))
                .tint(used >= limit ? Theme.red : Double(used) >= Double(limit) * 0.8 ? Theme.orange : Theme.blue)
            if let note { Text(note).font(.system(size: 13)).foregroundStyle(Theme.muted) }
        }
        .font(Theme.small)
        .accessibilityElement(children: .combine)
    }
}

/// The AI allowance, or that there's no limit with the person's own key.
struct AIUsageRow: View {
    var ai: AIAllowance
    var own: Bool
    var body: some View {
        if own {
            LabeledContent { Text("No limit (your own AI key)") } label: { Text("AI requests") }.font(Theme.small)
        } else {
            UsageRow(label: "AI requests", used: ai.used, limit: ai.limit, note: PlanWords.date(ai.resetsAt).map { String(localized: "Starts again on \($0)") })
        }
    }
}

/// Account → Your plan: what the person has, what's left of it, and everything they bought on the iPhone or the web.
struct YourPlanView: View {
    var service: any TravelService
    @State private var store = PlanStore.shared
    @State private var trips: [TripSummary] = []
    @State private var error: String?
    @State private var managing = false

    var body: some View {
        List {
            if let error { Text(error).font(Theme.small).foregroundStyle(Theme.red) }
            if let b = store.billing, b.enabled {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(PlanWords.name(b.annual != nil ? PlanID.annual : b.ai?.source)).font(Theme.title).foregroundStyle(Theme.ink)
                        if let a = b.annual { Text(when(a)).font(Theme.small).foregroundStyle(Theme.muted) }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("planName")
                    if let ai = b.ai { AIUsageRow(ai: ai, own: b.ownAi == true) }
                    if b.annual == nil {
                        Button("See plans") { Task { await PlansPrompt.show(PlanNeed()) } }.accessibilityIdentifier("seePlans")
                    }
                }
                ForEach((b.purchases ?? []).filter { $0.unused == true }) { p in
                    Section {
                        let open = trips.filter { ($0.endDate ?? "9") >= Fmt.today() }
                        if open.isEmpty { Text("Create a trip first, then buy its pass.").foregroundStyle(Theme.muted) } else {
                            Menu("Use this pass on") {
                                ForEach(open) { t in Button { Task { await use(p, on: t.id) } } label: { Text(verbatim: t.title) } }
                            }
                            .accessibilityIdentifier("sparePass")
                        }
                    } header: { Text(verbatim: "\(PlanWords.name(p.product)) · \(String(localized: "Not used yet"))") }
                }
                if let bought = b.purchases, !bought.isEmpty {
                    Section {
                        ForEach(bought) { row($0) }
                        if bought.contains(where: \.renewsWithApple) {
                            Button("Manage subscription") { managing = true }.accessibilityIdentifier("manageSubscription")
                        }
                    } header: { Text("Your purchases") } footer: {
                        if bought.contains(where: { $0.provider == "stripe" && $0.renews == true }) {
                            Text("The annual plan was bought on the website. You can change or cancel it there.")
                        }
                    }
                }
            } else if error == nil { ProgressView().frame(maxWidth: .infinity) }
        }
        .navigationTitle("Your plan")
        .navigationBarTitleDisplayMode(.inline)
        .manageSubscriptionsSheet(isPresented: $managing)
        .task(id: store.version) {
            do {
                try await store.load(service)
                trips = try await service.trips()
                error = nil
            } catch { self.error = PlanWords.text(error) }
        }
    }

    private func row(_ p: Purchase) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(PlanWords.name(p.product)).foregroundStyle(Theme.ink)
                Text(verbatim: [p.tripTitle ?? (p.unused == true ? String(localized: "Not used yet") : nil), when(p)].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.small).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            if p.provider == "grant" { Badge(text: "Gift") } else if p.test == true { Badge(text: "Test", color: Theme.orange) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("purchase-\(p.product)")
    }

    private func when(_ p: Purchase) -> String {
        switch p.status {
        case "refunded": return String(localized: "Refunded")
        case "active":
            guard let d = PlanWords.date(p.until) else { return "" }
            return p.renews == true ? String(localized: "Renews on \(d)") : String(localized: "Until \(d)")
        default: return String(localized: "Ended")
        }
    }

    private func use(_ p: Purchase, on trip: Int) async {
        do { try await store.use(pass: p.id, trip: trip, service: service); error = nil } catch { self.error = PlanWords.text(error) }
    }
}

/// Trip settings: this trip's plan and what's left of it. Only while plans are on sale (the server sends no plan otherwise).
struct TripPlanSection: View {
    var plan: TripPlan
    var tripId: Int

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(PlanWords.name(plan.via)).font(Theme.title).foregroundStyle(Theme.ink)
                if let d = PlanWords.date(plan.until) { Text("Until \(d)").font(Theme.small).foregroundStyle(Theme.muted) }
                Text(plan.covered ? String(localized: "Everyone on this trip has everything in the plan.") : String(localized: "A plan adds live flights, boarding passes, offline use and more AI for everyone on this trip."))
                    .font(Theme.small).foregroundStyle(Theme.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("tripPlan")
            AIUsageRow(ai: plan.ai, own: plan.ownAi == true)
            if let i = plan.imports { UsageRow(label: "Bookings read", used: i.used, limit: i.limit) }
            UsageRow(label: "Photos", used: plan.photos.usedBytes, limit: plan.photos.limitBytes,
                     text: String(localized: "\(PlanWords.space(plan.photos.usedBytes)) of \(PlanWords.space(plan.photos.limitBytes))"))
            if !plan.covered {
                Button("See plans") { Task { await PlansPrompt.show(PlanNeed(tripId: tripId)) } }.accessibilityIdentifier("tripSeePlans")
            }
        } header: { Text("What this trip includes") } footer: {
            if plan.features.offline == false { Text("Saving a trip for offline use is part of a plan.") }
        }
    }
}
