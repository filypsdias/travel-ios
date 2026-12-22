import StoreKit
import SwiftUI
import TravelKit

/// Choose a plan: the Trip Pass and the annual plan, what they include, and Apple's purchase. Opens by itself when
/// something needs a plan, or from See plans. Built from the app's own cards and buttons, so its look is easy to change.
struct PlansSheet: View {
    var need: PlanNeed
    var service: any TravelService
    var scene: UIScene
    var done: (Bool) -> Void
    @State private var store = PlanStore.shared
    @State private var trips: [TripSummary] = []
    @State private var tripId: Int?
    @State private var loaded = false
    @State private var busy: String?
    @State private var error: String?
    @State private var note: String?
    @State private var bought = false

    /// Trips a pass can still be bought for.
    private var open: [TripSummary] { trips.filter { ($0.endDate ?? "9") >= Fmt.today() } }
    private var trip: TripSummary? { trips.first { $0.id == tripId } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if bought { allSet } else { choose }
                }
                .padding(16)
            }
            .screenBackground()
            .navigationTitle(bought ? "" : String(localized: "Choose a plan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { done(bought) }.accessibilityIdentifier("closePlans")
                }
            }
        }
        .task { await load() }
        .sensoryFeedback(.success, trigger: bought)
    }

    @ViewBuilder private var choose: some View {
        Text("A plan works for everyone on the trip, on the web and on the iPhone.").font(Theme.body).foregroundStyle(Theme.muted)
        if let why = PlanWords.needed(need) { notice(why, symbol: "info.circle.fill", color: Theme.blue).accessibilityIdentifier("planWhy") }
        if let note { notice(note, symbol: "checkmark.circle.fill", color: Theme.green).accessibilityIdentifier("planNote") }
        if let error { notice(error, symbol: "exclamationmark.triangle.fill", color: Theme.orange).accessibilityIdentifier("planError") }
        if !loaded {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
        } else if let b = store.billing, b.enabled {
            if !store.canBuy || store.products.isEmpty {
                notice(String(localized: "Plans can't be bought here right now."), symbol: "info.circle.fill", color: Theme.muted).accessibilityIdentifier("planUnavailable")
            } else if b.live != true {
                notice(String(localized: "Test mode: no real money is charged."), symbol: "info.circle.fill", color: Theme.orange)
            }
            if let p = b.onSale(PlanID.tripPass), !coveredHere { passCard(p, b) }
            if let p = b.onSale(PlanID.annual) { annualCard(p, b) }
            includes(b)
        }
        footer
    }

    /// The trip's own plan ran out of requests: another pass wouldn't help it.
    private var coveredHere: Bool { need.tripId != nil && need.isPaidAllowance }

    private func passCard(_ p: PlanProduct, _ b: Billing) -> some View {
        card(PlanWords.name(p.id), price: store.products[p.id]?.displayPrice,
             text: String(localized: "One trip, for everyone on it, until \(PlanWords.number(p.graceDays ?? 7)) days after it ends."),
             terms: String(localized: "One payment. It doesn't renew.")) {
            if need.tripId == nil, !open.isEmpty {
                Picker(selection: $tripId) {
                    ForEach(open) { Text(verbatim: $0.title).tag(Optional($0.id)) }
                } label: { Text("Trip") }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("planTrip")
            } else if let trip {
                LabeledContent { Text(verbatim: trip.title) } label: { Text("Trip") }.font(Theme.body)
            }
            if tripId == nil {
                Text("Create a trip first, then buy its pass.").font(Theme.small).foregroundStyle(Theme.muted)
            } else if let spare = b.unusedPass, let tripId {
                big(String(localized: "Use the pass you already have"), id: "useSparePass", plan: "spare") {
                    try await store.use(pass: spare.id, trip: tripId, service: service)
                    finishBuying()
                }
            } else {
                buyButton(p)
            }
        }
    }

    private func annualCard(_ p: PlanProduct, _ b: Billing) -> some View {
        card(PlanWords.name(p.id), price: store.products[p.id].map { String(localized: "\($0.displayPrice) a year") },
             text: String(localized: "Every trip you own, for everyone on them."),
             terms: b.annual == nil ? String(localized: "Renews every year until you cancel. Cancel at least a day before it renews, in the iPhone's Settings: your name, then Subscriptions.") : nil) {
            if b.annual != nil {
                Label("You have this plan.", systemImage: "checkmark.circle.fill").font(Theme.body.weight(.semibold)).foregroundStyle(Theme.green)
            } else {
                if need.tripId != nil, let trip, trip.role != .owner {
                    Text("This trip belongs to someone else, so only a Trip Pass unlocks it. The annual plan covers the trips you own.").font(Theme.small).foregroundStyle(Theme.ink)
                }
                buyButton(p)
            }
        }
    }

    private func card(_ title: String, price: String?, text: String, terms: String?, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { Text(title).lineLimit(1); Spacer(minLength: 12); Text(price ?? "").lineLimit(1) }
                VStack(alignment: .leading, spacing: 2) { Text(title); if let price { Text(price) } }
            }
            .font(Theme.title).foregroundStyle(Theme.ink)
            Text(text).font(Theme.body).foregroundStyle(Theme.muted)
            content()
            if let terms { Text(terms).font(.system(size: 13)).foregroundStyle(Theme.muted) }
        }
        .card()
    }

    @ViewBuilder private func buyButton(_ p: PlanProduct) -> some View {
        if store.canBuy, let product = store.products[p.id] {
            big(String(localized: "Buy for \(product.displayPrice)"), id: "buy-\(p.id)", plan: p.id) {
                switch try await store.buy(p.id, trip: p.id == PlanID.tripPass ? tripId : nil, service: service, scene: scene) {
                case .bought: finishBuying()
                case .waiting: withAnimation { note = String(localized: "Waiting for approval. The plan starts as soon as the purchase is approved.") }
                case .cancelled: break
                }
            }
        }
    }

    private func big(_ title: String, id: String, plan: String, _ action: @escaping () async throws -> Void) -> some View {
        Button { Task { await run(plan, action) } } label: {
            ZStack {
                Text(title).opacity(busy == plan ? 0 : 1)
                if busy == plan { ProgressView() }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
        .disabled(busy != nil)
        .accessibilityIdentifier(id)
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
            Button { Task { await run("restore", restore) } } label: {
                HStack(spacing: 8) { Text("Restore purchases"); if busy == "restore" { ProgressView() } }
            }
            .disabled(busy != nil)
            .accessibilityIdentifier("restorePurchases")
            HStack(spacing: 20) {
                Link("Terms of Use", destination: Legal.url("terms"))
                Link("Privacy policy", destination: Legal.url("privacy"))
            }
        }
        .font(Theme.small).foregroundStyle(Theme.muted)
        .padding(.horizontal, 4)
    }

    private var allSet: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(Theme.green)
            Text("All set").font(Theme.display(26)).foregroundStyle(Theme.ink)
            Text("Everything in your plan is unlocked, here and on the web.").font(Theme.body).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 60)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("planBought")
    }

    private func notice(_ text: String, symbol: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            Text(text).font(Theme.small).foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(color.opacity(0.10), in: .rect(cornerRadius: Theme.rMd))
    }

    private func load() async {
        tripId = tripId ?? need.tripId
        do {
            async let list = service.trips()
            try await store.load(service)
            trips = try await list
            tripId = tripId ?? open.first?.id
        } catch { self.error = PlanWords.text(error) }
        withAnimation { loaded = true }
    }

    private func run(_ what: String, _ action: () async throws -> Void) async {
        busy = what; error = nil; note = nil
        defer { busy = nil }
        do { try await action() }
        catch StoreKitError.userCancelled {}
        catch is StoreKitError { withAnimation { error = String(localized: "The App Store isn't answering right now. Try again in a few minutes.") } }
        catch { withAnimation { self.error = PlanWords.text(error) } }
    }

    private func restore() async throws {
        let n = try await store.restore(service)
        withAnimation { note = n > 0 ? String(localized: "Your purchases are restored.") : String(localized: "There's nothing to restore on this Apple Account.") }
    }

    private func finishBuying() {
        PlansPrompt.bought()
        withAnimation(Theme.spring) { bought = true }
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
