import Charts
import StoreKit
import SwiftUI
import TravelKit

/// Price Watch: up to 3 flight routes checked once a day, a monthly add-on of its own. Opened from Account, from a trip's
/// bookings and from a price alert. Every price comes from the server; without a price provider there, nothing here shows.
@MainActor @Observable
final class PriceWatchModel {
    let service: any TravelService
    /// Opened from a trip: a new watch starts with its route, dates and travellers.
    let trip: TripFull?
    var list: PriceWatches?
    var error: String?

    init(service: any TravelService, trip: TripFull? = nil) { self.service = service; self.trip = trip }

    func load() async {
        do { list = try await service.priceWatches(); error = nil } catch { if !Task.isCancelled { self.error = say(error) } }
    }

    var canUse: Bool { list?.available == true && list?.subscribed == true }

    func say(_ error: Error) -> String {
        let limit = PlanWords.number(list?.limit ?? 3)
        switch (error as? APIError)?.reason {
        case "watch_limit": return String(localized: "\(limit) routes are already active. Stop one first.")
        case "too_many_watches": return String(localized: "You can keep \(PlanWords.number(20)) routes. Delete one first.")
        case "feature_off": return String(localized: "Price Watch isn't available yet.")
        default: return PlanWords.text(error)
        }
    }
}

/// The routes, or what the add-on is before it's bought.
struct PriceWatchView: View {
    @State private var model: PriceWatchModel
    @State private var plans = PlanStore.shared
    @State private var opened: Int?
    @State private var first: Int?
    @State private var adding = false

    init(service: any TravelService, trip: TripFull? = nil, open: Int? = nil) {
        _model = State(initialValue: PriceWatchModel(service: service, trip: trip))
        _first = State(initialValue: open)
    }

    var body: some View {
        List {
            if let error = model.error { WatchNotice(error, symbol: "exclamationmark.triangle.fill", color: Theme.orange) }
            if let list = model.list {
                content(list)
            } else if model.error == nil {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Price Watch")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load() }
        .navigationDestination(item: $opened) { WatchDetail(model: model, id: $0) }
        .sheet(isPresented: $adding) {
            WatchForm(model: model, watch: nil) { w in Task { await model.load() }; opened = w.id }
        }
        .task(id: plans.version) {
            await model.load()
            if let id = first { first = nil; opened = id }
        }
    }

    @ViewBuilder private func content(_ list: PriceWatches) -> some View {
        if !list.available {
            Section { EmptyState(symbol: "chart.line.downtrend.xyaxis", title: "Price Watch", text: "Price Watch isn't available yet.") }
        } else if list.subscribed {
            Section {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(PlanWords.number(list.active)) of \(PlanWords.number(list.limit)) watches active").font(Theme.title).foregroundStyle(Theme.ink)
                    Text("Each one is checked once a day.").font(Theme.small).foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("watchCount")
                Button { adding = true } label: { Label("New watch", systemImage: "plus") }.accessibilityIdentifier("newWatch")
            }
            if list.watches.isEmpty {
                Section { EmptyState(symbol: "chart.line.downtrend.xyaxis", title: "No watches yet", text: "Add a route before you buy tickets and see how its price moves.") }
            }
        } else {
            WatchOffer(service: model.service, had: !list.watches.isEmpty, limit: list.limit)
        }
        if !list.watches.isEmpty {
            Section {
                ForEach(list.watches) { w in
                    NavigationLink { WatchDetail(model: model, id: w.id) } label: { WatchRow(watch: w) }.accessibilityIdentifier("watch-\(w.id)")
                }
            } header: { Text("Your routes") } footer: {
                if list.subscribed { Text("Stopping a watch doesn't cancel your monthly plan.") }
            }
        }
        Section {
            if list.subscribed {
                NavigationLink { YourPlanView(service: model.service) } label: { Label("Manage the monthly plan", systemImage: "creditcard") }.accessibilityIdentifier("watchPlan")
            }
        } footer: { Text("Alerts about delays, gates and other flight changes are separate and don't need Price Watch.") }
    }
}

/// Price Watch over a trip, with the trip's route and dates ready for a new watch.
struct PriceWatchSheet: View {
    var service: any TravelService
    var trip: TripFull?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            PriceWatchView(service: service, trip: trip)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("closePriceWatch") } }
        }
    }
}

private struct WatchRow: View {
    var watch: PriceWatch
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { route; Spacer(minLength: 8); VStack(alignment: .trailing, spacing: 5) { price; badge } }
            VStack(alignment: .leading, spacing: 6) { route; HStack { price; badge } }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
    private var route: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: watch.route).font(Theme.title).foregroundStyle(Theme.ink)
            Text(verbatim: "\(Fmt.range(watch.depart, watch.return)) · \(String(localized: "\(watch.people) travellers"))").font(Theme.small).foregroundStyle(Theme.muted)
        }
    }
    @ViewBuilder private var price: some View {
        if let last = watch.last { Text(verbatim: Fmt.money(last.total, watch.currency)).font(.system(size: 16, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.ink).lineLimit(1) }
    }
    private var badge: some View { Badge(text: look.0, color: look.1).lineLimit(1) }
    private var look: (LocalizedStringKey, Color) {
        switch watch.state {
        case "ok": watch.hit ? ("At your target", Theme.green) : ("Active", Theme.blue)
        case "pending": ("First check", Theme.blue)
        case "draft": ("Draft", Theme.orange)
        case "stopped": ("Stopped", Theme.muted)
        case "past": ("Flight left", Theme.muted)
        case "paused": ("Not active", Theme.muted)
        case "empty": ("No flights found", Theme.orange)
        case "stale": ("Old price", Theme.orange)
        default: ("No price yet", Theme.orange)
        }
    }
}

/// A tinted box: symbol, one bold line and the rest under it.
private struct WatchNotice: View {
    var title: String
    var lines: [String]
    var symbol: String
    var color: Color
    init(_ title: String, _ lines: [String] = [], symbol: String, color: Color) { self.title = title; self.lines = lines; self.symbol = symbol; self.color = color }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title).font(lines.isEmpty ? Theme.small : .system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                ForEach(lines, id: \.self) { Text(verbatim: $0).font(Theme.small).foregroundStyle(Theme.muted) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(color.opacity(0.10), in: .rect(cornerRadius: Theme.rMd))
        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Before it's bought

/// What it is and what it costs: the App Store's own price, never one written here. No other plan includes it.
private struct WatchOffer: View {
    var service: any TravelService
    var had: Bool
    var limit: Int
    @State private var store = PlanStore.shared
    @State private var loaded = false
    @State private var busy = false
    @State private var error: String?
    @State private var note: String?

    private var product: Product? { store.canBuy ? store.products[PlanID.priceWatch] : nil }

    var body: some View {
        if had { WatchNotice(String(localized: "Your Price Watch month has ended. Your routes are kept and start again when you subscribe."), symbol: "info.circle.fill", color: Theme.blue) }
        Section {
            VStack(alignment: .leading, spacing: 14) {
                Text("Know when a fare drops").font(Theme.display(24)).foregroundStyle(Theme.ink)
                Text("Choose a route and the total you'd like to pay. We look at the price once a day and tell you when it moves.").font(Theme.body).foregroundStyle(Theme.muted)
                if let product { Text("\(product.displayPrice) a month").font(Theme.title).foregroundStyle(Theme.ink).accessibilityIdentifier("watchPrice") }
                line(String(localized: "Up to \(PlanWords.number(limit)) active routes at a time"))
                line(String(localized: "Prices checked once a day, with their history"))
                line(String(localized: "Alerts by notification and email"))
                line(String(localized: "Sold separately: the Trip Pass and the Annual plan don't include it"))
                if let error { WatchNotice(error, symbol: "exclamationmark.triangle.fill", color: Theme.orange).accessibilityIdentifier("watchBuyError") }
                if let note { WatchNotice(note, symbol: "clock.fill", color: Theme.blue) }
                if !loaded {
                    ProgressView().frame(maxWidth: .infinity)
                } else if let product {
                    if store.billing?.live != true { WatchNotice(String(localized: "Test mode: no real money is charged."), symbol: "info.circle.fill", color: Theme.orange) }
                    Button { Task { await buy() } } label: {
                        ZStack { Text("Buy for \(product.displayPrice)").opacity(busy ? 0 : 1); if busy { ProgressView() } }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent).tint(Theme.blue).controlSize(.large)
                    .disabled(busy)
                    .accessibilityIdentifier("buy-price_watch")
                } else {
                    WatchNotice(String(localized: "Plans can't be bought here right now."), symbol: "info.circle.fill", color: Theme.muted).accessibilityIdentifier("planUnavailable")
                }
            }
            .padding(.vertical, 6)
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Renews every month until you cancel. Cancel at least a day before it renews, in the iPhone's Settings: your name, then Subscriptions.")
                HStack(spacing: 20) {
                    Link("Terms of Use", destination: Legal.url("terms"))
                    Link("Privacy policy", destination: Legal.url("privacy"))
                }
            }
            .font(Theme.small)
        }
        .task {
            do { try await store.load(service) } catch { self.error = PlanWords.text(error) }
            loaded = true
        }
    }

    private func line(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.blue).accessibilityHidden(true)
            Text(verbatim: text).font(Theme.body).foregroundStyle(Theme.ink)
        }
    }

    private func buy() async {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) else { return }
        busy = true; error = nil; note = nil
        defer { busy = false }
        do {
            // Bought: the store's version goes up and the screen behind loads again.
            if try await store.buy(PlanID.priceWatch, trip: nil, service: service, scene: scene) == .waiting {
                note = String(localized: "Waiting for approval. The plan starts as soon as the purchase is approved.")
            }
        } catch StoreKitError.userCancelled {
        } catch is StoreKitError {
            error = String(localized: "The App Store isn't answering right now. Try again in a few minutes.")
        } catch { self.error = PlanWords.text(error) }
    }
}

// MARK: - One route

private struct WatchDetail: View {
    var model: PriceWatchModel
    var id: Int
    @State private var watch: PriceWatch?
    @State private var error: String?
    @State private var busy = false
    @State private var tries = 0
    @State private var allowed = false
    @State private var sheet: Panel?
    @State private var deleting = false
    @Environment(\.dismiss) private var dismiss

    enum Panel: String, Identifiable { case edit, alerts, stop; var id: String { rawValue } }

    var body: some View {
        List {
            if let error { WatchNotice(error, symbol: "exclamationmark.triangle.fill", color: Theme.orange).accessibilityIdentifier("watchError") }
            if let w = watch { content(w) } else if error == nil { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) }
        }
        .navigationTitle(Text(verbatim: watch?.route ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .sheet(item: $sheet) { panel in
            if let w = watch {
                switch panel {
                case .edit: WatchForm(model: model, watch: w) { show($0) }
                case .alerts: WatchAlerts(model: model, watch: w) { show($0) }
                case .stop: WatchStop(model: model, watch: w) { show($0) }
                }
            }
        }
        .confirmationDialog("Delete \(watch?.route ?? "") and its price history?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete this route", role: .destructive) { Task { await remove() } }.accessibilityIdentifier("confirmDeleteWatch")
        }
        .task { allowed = await PushCenter.allowed(); if watch == nil { await load() } }
        // The first price usually takes a few seconds: look again for half a minute, then leave it.
        .task(id: tries) {
            guard tries > 0, tries <= 8 else { return }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            if let w = try? await model.service.priceWatch(id) { withAnimation { watch = w } }
            if watch?.state == "pending" { tries += 1 } else { await model.load() }
        }
    }

    private var canStart: Bool { model.canUse && model.list?.full == false && watch?.isActive == false && (watch?.depart ?? "") >= Fmt.today() }

    @ViewBuilder private func content(_ w: PriceWatch) -> some View {
        Section {
            status(w).accessibilityIdentifier("watchStatus")
            if let from = w.fromCity, let to = w.toCity { Text(verbatim: "\(from) – \(to)").font(Theme.small).foregroundStyle(Theme.muted).listRowBackground(Color.clear).listRowSeparator(.hidden) }
        }
        if w.history?.isEmpty == false { Section { PriceChart(watch: w) } }
        if let url = w.last?.link, w.state != "past" {
            Section {
                Link(destination: url) { Label("Verify fare with airline", systemImage: "arrow.up.right.square") }.accessibilityIdentifier("verifyFare")
            } footer: { Text("Opens another site. Fares change all the time: only the airline confirms the price and the seats.") }
        }
        if canStart {
            Section {
                Button { Task { await change { try await model.service.startPriceWatch(id) } } } label: { Label(w.status == "draft" ? "Start this watch" : "Restart this watch", systemImage: "arrow.clockwise") }
                    .disabled(busy).accessibilityIdentifier("startWatch")
            }
        }
        facts(w)
        actions(w)
    }

    private func facts(_ w: PriceWatch) -> some View {
        Section {
            fact("calendar", Fmt.range(w.depart, w.return), [w.return == nil ? String(localized: "One way") : String(localized: "\(max(0, Fmt.days(from: w.depart, to: w.return).count - 1)) nights"),
                                                             w.flex > 0 ? String(localized: "Flexible ±3 days") : String(localized: "Exact dates")].joined(separator: " · "))
            if w.otherDates, let last = w.last { fact("calendar.badge.clock", Fmt.range(last.depart, last.return), String(localized: "Dates of the last price")) }
            fact("person.2", String(localized: "\(w.people) travellers"), w.childAges.isEmpty ? nil : group(w))
            fact("suitcase", w.bags > 0 ? String(localized: "\(w.bags) checked bags") : String(localized: "No checked bags"))
            LabeledContent { Text(verbatim: Fmt.money(w.target, w.currency)).foregroundStyle(Theme.ink).monospacedDigit() } label: { Label("Target total", systemImage: "target") }
        } footer: { if w.bagsCostExtra { Text("The last price doesn't include checked bags. Add the airline's bag fee.") } }
    }

    private func group(_ w: PriceWatch) -> String {
        let ages = w.childAges.map(PlanWords.number).joined(separator: ", ")
        return "\(String(localized: "\(w.adults) adults")), \(String(localized: "\(w.childAges.count) children (ages \(ages))"))"
    }

    private func fact(_ symbol: String, _ title: String, _ sub: String? = nil) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).foregroundStyle(Theme.ink)
                if let sub { Text(verbatim: sub).font(Theme.small).foregroundStyle(Theme.muted) }
            }
        } icon: { Image(systemName: symbol) }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func actions(_ w: PriceWatch) -> some View {
        let running = w.isActive && w.state != "past"
        Section {
            if model.canUse {
                Button { sheet = .edit } label: { Label("Edit route, dates and target", systemImage: "pencil") }.accessibilityIdentifier("editWatch")
                Button { sheet = .alerts } label: {
                    Label { VStack(alignment: .leading, spacing: 2) { Text("Price alerts"); Text(verbatim: alerts(w)).font(Theme.small).foregroundStyle(Theme.muted) } } icon: { Image(systemName: "bell.badge") }
                }
                .accessibilityIdentifier("watchAlerts")
                if w.push, model.list?.canPush == false, !allowed {
                    Button { Task { allowed = await PushCenter.shared.turnOn(); await model.load() } } label: {
                        Label { VStack(alignment: .leading, spacing: 2) { Text("Turn on notifications"); Text("No phone or browser gets them yet.").font(Theme.small).foregroundStyle(Theme.muted) } } icon: { Image(systemName: "iphone.radiowaves.left.and.right") }
                    }
                    .accessibilityIdentifier("watchPush")
                }
            }
            if running, w.hasAlerts {
                Button { Task { await change { try await model.service.mutePriceWatch(id, on: w.mutedUntil == nil) } } } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.mutedUntil == nil ? "Mute for 24 hours" : "Turn alerts back on")
                            if let until = w.mutedUntil { Text("Muted until \(when(until))").font(Theme.small).foregroundStyle(Theme.muted) }
                        }
                    } icon: { Image(systemName: w.mutedUntil == nil ? "bell.slash" : "bell") }
                }
                .disabled(busy).accessibilityIdentifier("muteWatch")
            }
            if running { Button { sheet = .stop } label: { Label("Stop this watch", systemImage: "stop.circle") }.accessibilityIdentifier("stopWatch") }
        }
        Section {
            Button(role: .destructive) { deleting = true } label: { Label("Delete this route", systemImage: "trash") }.accessibilityIdentifier("deleteWatch")
        }
    }

    private func alerts(_ w: PriceWatch) -> String {
        guard w.hasAlerts else { return String(localized: "No alerts") }
        let what = [w.alertTarget ? String(localized: "Below my target") : nil, w.alertDrop ? String(localized: "Drops of \(Fmt.percent(Double(w.dropPercent) / 100)) or more") : nil]
        let how = [w.push ? String(localized: "Push notification") : nil, w.email ? String(localized: "Email") : nil].compactMap { $0 }.joined(separator: ", ")
        return (what.compactMap { $0 } + [how]).joined(separator: " · ")
    }

    /// How the last check went, in one box: green only when a fresh price is at or under the target.
    private func status(_ w: PriceWatch) -> some View {
        let checked = w.last.map { String(localized: "\(Fmt.money($0.total, w.currency)) in total · Checked \(when($0.at))") }
        let info = "info.circle.fill", warn = "exclamationmark.triangle.fill"
        switch w.state {
        case "draft":
            if let l = model.list, l.full {
                return WatchNotice(String(localized: "\(PlanWords.number(l.active)) of \(PlanWords.number(l.limit)) watches are active"), [String(localized: "This route is saved as a draft. Stop another one to start it.")], symbol: warn, color: Theme.orange)
            }
            return WatchNotice(String(localized: "Saved as a draft"), [String(localized: "Start it to check its price once a day.")], symbol: info, color: Theme.orange)
        case "stopped": return WatchNotice(String(localized: "\(w.route) alerts are off"), [String(localized: "Your monthly plan stays active until you cancel it.")], symbol: "stop.circle.fill", color: Theme.muted)
        case "past": return WatchNotice(String(localized: "This flight has left"), [String(localized: "It no longer counts as active. It's deleted 30 days after the trip.")], symbol: "airplane.departure", color: Theme.muted)
        case "paused":
            return WatchNotice(String(localized: "Prices aren't being checked"), [model.list?.available == false ? String(localized: "Price Watch isn't available yet.") : String(localized: "Your Price Watch month has ended. Your routes and prices are kept.")], symbol: warn, color: Theme.orange)
        case "pending": return WatchNotice(String(localized: "First check pending"), [String(localized: "The first price shows up here soon. After that, once a day.")], symbol: "clock.fill", color: Theme.blue)
        case "empty":
            return WatchNotice(String(localized: "No flight found for these dates"), [String(localized: "We keep looking once a day. Other dates or airports may help."), checked.map { "\(String(localized: "Last price found:")) \($0)" }].compactMap { $0 }, symbol: "magnifyingglass", color: Theme.orange)
        case "stale": return WatchNotice(String(localized: "This price may be out of date"), [checked].compactMap { $0 }, symbol: warn, color: Theme.orange)
        case "ok":
            let gap = w.gap ?? 0, amount = Fmt.money(abs(gap), w.currency)
            let title = gap == 0 ? String(localized: "Exactly your target") : gap < 0 ? String(localized: "\(amount) below your target") : String(localized: "\(amount) above your target")
            let retry = w.lastFailed == true ? String(localized: "The latest check failed. We'll try again in a few hours.") : nil
            return WatchNotice(title, [checked, retry].compactMap { $0 }, symbol: gap <= 0 ? "arrow.down.right.circle.fill" : info, color: gap <= 0 ? Theme.green : Theme.blue)
        default: return WatchNotice(String(localized: "We couldn't get a price yet"), [String(localized: "We'll try again in a few hours. Your route is saved.")], symbol: warn, color: Theme.orange)
        }
    }

    private func load() async {
        if model.list == nil { await model.load() }
        do { show(try await model.service.priceWatch(id), reload: false); error = nil } catch { if !Task.isCancelled { self.error = model.say(error) } }
    }

    private func show(_ w: PriceWatch, reload: Bool = true) {
        withAnimation(Theme.spring) { watch = w }
        if w.state == "pending" { tries = tries == 1 ? 2 : 1 }
        if reload { Task { await model.load() } }
    }

    private func change(_ action: () async throws -> PriceWatch) async {
        busy = true; error = nil
        defer { busy = false }
        do { show(try await action()) } catch { withAnimation { self.error = model.say(error) } }
    }

    private func remove() async {
        do { try await model.service.deletePriceWatch(id); await model.load(); dismiss() } catch { withAnimation { self.error = model.say(error) } }
    }
}

/// "22 Dec, 14:05" in the app's language.
private func when(_ iso: String) -> String {
    Fmt.instant(iso).map { $0.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Fmt.locale)) } ?? ""
}

// MARK: - The price history

/// A line of the prices that were really found, the target as a dashed line, and the same numbers as a list.
private struct PriceChart: View {
    var watch: PriceWatch
    @State private var all = false
    @State private var picked: Date?
    @State private var table = false

    var body: some View {
        if let h = PriceHistory(watch, all: all) {
            let last = h.points[h.points.count - 1], shown = picked.flatMap(h.nearest) ?? last
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: watch.return == nil ? String(localized: "One-way fare · \(watch.currency), \(watch.people) people") : String(localized: "Return fare · \(watch.currency), \(watch.people) people")).font(Theme.small).foregroundStyle(Theme.muted)
                    Text(verbatim: Fmt.money(shown.check.total, watch.currency)).font(Theme.display(26)).monospacedDigit().foregroundStyle(Theme.ink)
                    Text(verbatim: [when(shown.check.at), shown.check.airline].compactMap { $0 }.joined(separator: " · ")).font(Theme.small).foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine)
                if h.hasSpans {
                    Picker("Period", selection: $all) {
                        Text("7 days").tag(false)
                        Text(String(localized: "prices.chart.all", defaultValue: "All", comment: "Price history: every price since the first check, next to 7 days")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("chartSpan")
                }
                chart(h, last: last, shown: shown)
                if h.points.count > 1 {
                    let low = Fmt.money(h.low, watch.currency), high = Fmt.money(h.high, watch.currency)
                    Text(verbatim: h.hasSpans && !all ? String(localized: "Past 7 days: lowest \(low), highest \(high)") : String(localized: "Since the first check: lowest \(low), highest \(high)")).font(Theme.small).foregroundStyle(Theme.muted)
                }
            }
            .padding(.vertical, 4)
            .onChange(of: all) { picked = nil }
            DisclosureGroup("Show all prices", isExpanded: $table) {
                ForEach(h.points.reversed()) { p in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: when(p.check.at)).foregroundStyle(Theme.ink)
                            if let a = p.check.airline { Text(verbatim: a).foregroundStyle(Theme.muted) }
                        }
                        Spacer(minLength: 8)
                        Text(verbatim: Fmt.money(p.check.total, watch.currency)).monospacedDigit().foregroundStyle(Theme.ink)
                    }
                    .font(Theme.small)
                    .accessibilityElement(children: .combine)
                }
            }
            .accessibilityIdentifier("allPrices")
        }
    }

    private func chart(_ h: PriceHistory, last: PriceHistory.Point, shown: PriceHistory.Point) -> some View {
        Chart {
            if h.showsTarget {
                RuleMark(y: .value("Your target", watch.target))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4])).foregroundStyle(Theme.muted)
                    .annotation(position: .bottom, alignment: .leading, spacing: 2) { Text("Your target").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted) }
            }
            if picked != nil {
                RuleMark(x: .value("Checked", shown.date)).lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.muted.opacity(0.5))
            }
            ForEach(h.points) { p in
                LineMark(x: .value("Checked", p.date), y: .value("Total", p.check.total))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)).foregroundStyle(Theme.blue)
            }
            PointMark(x: .value("Checked", last.date), y: .value("Total", last.check.total)).symbolSize(80).foregroundStyle(Theme.blue)
            if shown.id != last.id {
                PointMark(x: .value("Checked", shown.date), y: .value("Total", shown.check.total)).symbolSize(80).foregroundStyle(Theme.blue)
            }
        }
        .chartYScale(domain: h.scale(target: watch.target))
        .chartXSelection(value: $picked)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(verbatim: Fmt.wholeMoney(d, watch.currency)) } }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(Fmt.locale))
            }
        }
        .frame(height: 190)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Price history, \(PlanWords.number(h.points.count)) checks: lowest \(Fmt.money(h.low, watch.currency)), highest \(Fmt.money(h.high, watch.currency)), latest \(Fmt.money(last.check.total, watch.currency))"))
        .accessibilityIdentifier("priceChart")
    }
}

// MARK: - New watch, or another route, date or group for one

private struct WatchForm: View {
    var model: PriceWatchModel
    var watch: PriceWatch?
    var saved: (PriceWatch) -> Void
    @State private var draft: WatchDraft
    @State private var wrong: WatchDraft.Field?
    @State private var error: String?
    @State private var busy = false
    @Environment(\.dismiss) private var dismiss

    init(model: PriceWatchModel, watch: PriceWatch?, saved: @escaping (PriceWatch) -> Void) {
        self.model = model; self.watch = watch; self.saved = saved
        let currencies = model.list?.currencies ?? ["USD"]
        var d = watch.map { WatchDraft($0) } ?? WatchDraft(currency: currencies.contains(Fmt.currency) ? Fmt.currency : "USD")
        if watch == nil, let trip = model.trip { d.fill(from: trip, currencies: currencies) }
        _draft = State(initialValue: d)
    }

    private var full: Bool { watch == nil && model.list?.full == true }

    var body: some View {
        NavigationStack {
            Form {
                if let error { WatchNotice(error, symbol: "exclamationmark.triangle.fill", color: Theme.orange).accessibilityIdentifier("watchFormError") }
                if full { WatchNotice(String(localized: "\(PlanWords.number(model.list?.limit ?? 3)) routes are already active, so this one is saved as a draft."), symbol: "info.circle.fill", color: Theme.orange) }
                Section {
                    airport("From", hint: "BSB", text: $draft.from, id: "watchFrom")
                    if wrong == .from { problem("Check the airport's 3-letter code.") }
                    airport("To", hint: "LIS", text: $draft.to, id: "watchTo")
                    if wrong == .to { problem(draft.to == draft.from ? "Choose a different airport." : "Check the airport's 3-letter code.") }
                } footer: { Text("Use the airport's 3-letter code.") }
                dates
                people
                Section {
                    LabeledContent("Target total") {
                        TextField(String("0"), text: $draft.target).keyboardType(.decimalPad).multilineTextAlignment(.trailing).accessibilityIdentifier("watchTarget")
                    }
                    if wrong == .target { problem("Enter the total you'd like to pay.") }
                    Picker("Currency", selection: $draft.currency) {
                        ForEach(model.list?.currencies ?? [draft.currency], id: \.self) { c in
                            Text(verbatim: [c, Fmt.locale.localizedString(forCurrencyCode: c)].compactMap { $0 }.joined(separator: " · ")).tag(c)
                        }
                    }
                    .pickerStyle(.navigationLink)
                } footer: { Text("For all \(draft.total) people together") }
                if let watch, watch.last != nil, draft.changesFlights(of: watch) {
                    WatchNotice(String(localized: "These are different flights, so the price history starts again."), symbol: "info.circle.fill", color: Theme.blue)
                }
                Section { EmptyView() } footer: {
                    Text("We send the route, dates, travellers, bags and currency to the price provider, never who you are. Prices are what we find at each check and can change at any moment.")
                }
            }
            .environment(\.timeZone, Fmt.tz)
            .navigationTitle(watch == nil ? "New price watch" : "Edit watch")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: draft) { wrong = nil }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: {
                        if busy { ProgressView() } else { Text(watch != nil ? "Save" : full ? "Save as draft" : "Start watching") }
                    }
                    .disabled(busy).accessibilityIdentifier("saveWatch")
                }
            }
        }
    }

    private func airport(_ label: LocalizedStringKey, hint: String, text: Binding<String>, id: String) -> some View {
        LabeledContent(label) {
            TextField(hint, text: text)
                .textInputAutocapitalization(.characters).autocorrectionDisabled().multilineTextAlignment(.trailing)
                .onChange(of: text.wrappedValue) { _, v in
                    let clean = String(v.uppercased().filter { $0.isASCII && $0.isLetter }.prefix(3))
                    if clean != v { text.wrappedValue = clean }
                }
                .accessibilityIdentifier(id)
        }
    }

    private func problem(_ text: LocalizedStringKey) -> some View {
        Label(text, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red).accessibilityIdentifier("watchProblem")
    }

    @ViewBuilder private var dates: some View {
        let depart = Binding(get: { Fmt.date(draft.depart) ?? Date() }, set: { draft.depart = Fmt.ymd($0); if draft.back < draft.depart { draft.back = draft.depart } })
        let back = Binding(get: { Fmt.date(draft.back) ?? Date() }, set: { draft.back = Fmt.ymd($0) })
        let today = Fmt.date(Fmt.today()) ?? Date()
        Section("Dates") {
            Picker("Trip type", selection: $draft.oneWay) {
                Text(String(localized: "prices.trip.return", defaultValue: "Return", comment: "Kind of ticket: there and back")).tag(false)
                Text("One way").tag(true)
            }
            .pickerStyle(.segmented).accessibilityIdentifier("watchTrip")
            // A new id after each pick closes the calendar popover.
            DatePicker("Depart", selection: depart, in: min(today, depart.wrappedValue)..., displayedComponents: .date).id("depart-\(draft.depart)")
            if wrong == .depart { problem("Choose a date from today up to 11 months ahead.") }
            if !draft.oneWay {
                DatePicker(String(localized: "prices.back", defaultValue: "Return", comment: "The date of the flight back"), selection: back, in: min(depart.wrappedValue, back.wrappedValue)..., displayedComponents: .date).id("back-\(draft.back)")
                if wrong == .back { problem("Choose a return on or after the departure.") }
            }
            Toggle("Flexible ±3 days", isOn: $draft.flexible).accessibilityIdentifier("watchFlexible")
        }
    }

    private var people: some View {
        Section {
            Stepper(value: $draft.adults, in: 1...max(1, WatchDraft.people - draft.ages.count)) { count("Adults", draft.adults) }.accessibilityIdentifier("watchAdults")
            let children = Binding(get: { draft.ages.count }, set: { n in draft.ages = n > draft.ages.count ? draft.ages + [nil] : Array(draft.ages.prefix(n)) })
            Stepper(value: children, in: 0...max(0, WatchDraft.people - draft.adults)) { count("Children", draft.ages.count) }.accessibilityIdentifier("watchChildren")
            ForEach(draft.ages.indices, id: \.self) { i in
                Picker(String(localized: "Child \(PlanWords.number(i + 1)), age"), selection: Binding(get: { draft.ages.indices.contains(i) ? draft.ages[i] : nil }, set: { v in if draft.ages.indices.contains(i) { draft.ages[i] = v } })) {
                    Text(verbatim: "–").tag(Int?.none)
                    ForEach(0..<18, id: \.self) { Text(verbatim: PlanWords.number($0)).tag(Int?.some($0)) }
                }
                .accessibilityIdentifier("watchAge-\(i)")
            }
            if wrong == .ages { problem("Choose each child's age.") }
            if wrong == .adults { problem("Up to 9 travellers in one watch.") }
            Stepper(value: $draft.bags, in: 0...9) { count("Checked bags", draft.bags) }.accessibilityIdentifier("watchBags")
        } header: { Text("Travellers") } footer: { Text("Only the age is used, never a name.") }
    }

    private func count(_ label: LocalizedStringKey, _ n: Int) -> some View {
        LabeledContent(label) { Text(verbatim: PlanWords.number(n)).monospacedDigit().foregroundStyle(Theme.ink) }
    }

    private func save() async {
        if let missing = draft.missing { withAnimation { wrong = missing }; return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let w: PriceWatch
            if let watch { w = try await model.service.savePriceWatch(watch.id, draft.body) } else { w = try await model.service.addPriceWatch(draft.body) }
            saved(w)
            dismiss()
        } catch {
            withAnimation {
                if let e = error as? APIError, e.reason == "bad_watch", let field = e.field.flatMap(WatchDraft.Field.init(rawValue:)) { wrong = field } else { self.error = model.say(error) }
            }
        }
    }
}

// MARK: - When to be told, and how

private struct WatchAlerts: View {
    var model: PriceWatchModel
    @State var watch: PriceWatch
    var saved: (PriceWatch) -> Void
    @State private var error: String?
    @State private var busy = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let error { WatchNotice(error, symbol: "exclamationmark.triangle.fill", color: Theme.orange) }
                Section("Tell me when") {
                    Toggle(isOn: $watch.alertTarget) { two(String(localized: "Below my target"), Fmt.money(watch.target, watch.currency)) }.accessibilityIdentifier("alertTarget")
                    Toggle(isOn: $watch.alertDrop) { two(String(localized: "Big drop"), String(localized: "Compared with the past 7 days")) }.accessibilityIdentifier("alertDrop")
                    if watch.alertDrop {
                        Picker("Minimum drop", selection: $watch.dropPercent) {
                            ForEach(PriceWatch.dropPercents, id: \.self) { Text(verbatim: Fmt.percent(Double($0) / 100)).tag($0) }
                        }
                    }
                }
                Section {
                    Toggle("Push notification", isOn: $watch.push).accessibilityIdentifier("alertPush")
                    Toggle("Email", isOn: $watch.email).accessibilityIdentifier("alertEmail")
                } header: { Text("Send by") } footer: { Text("No alerts between 22:00 and 7:00 where you are.") }
            }
            .navigationTitle("Price alerts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: { if busy { ProgressView() } else { Text("Save") } }.disabled(busy).accessibilityIdentifier("saveAlerts")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func two(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(verbatim: title); Text(verbatim: sub).font(Theme.small).foregroundStyle(Theme.muted) }
    }

    private func save() async {
        busy = true; error = nil
        defer { busy = false }
        let change: [String: JSON] = ["alert_target": .bool(watch.alertTarget), "alert_drop": .bool(watch.alertDrop), "drop_percent": .number(Double(watch.dropPercent)), "push": .bool(watch.push), "email": .bool(watch.email)]
        do { saved(try await model.service.savePriceWatch(watch.id, change)); dismiss() } catch { self.error = model.say(error) }
    }
}

// MARK: - Stop

/// Stopping a route isn't cancelling the plan: this says so before and after.
private struct WatchStop: View {
    var model: PriceWatchModel
    var watch: PriceWatch
    var stopped: (PriceWatch) -> Void
    @State private var error: String?
    @State private var busy = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let error { WatchNotice(error, symbol: "exclamationmark.triangle.fill", color: Theme.orange) }
                WatchNotice(String(localized: "Price alerts will stop."), [String(localized: "Your monthly plan stays active and keeps renewing until you cancel it.")], symbol: "info.circle.fill", color: Theme.blue)
                Section {
                    LabeledContent { Text(verbatim: Fmt.range(watch.depart, watch.return)) } label: { Text(verbatim: watch.route) }
                    LabeledContent("After stopping") { Text("\(PlanWords.number(max(0, (model.list?.active ?? 1) - 1))) of \(PlanWords.number(model.list?.limit ?? 3)) active") }
                }
                Section {
                    Button { Task { await stop() } } label: { if busy { ProgressView() } else { Text("Stop \(watch.route) alerts") } }.disabled(busy).accessibilityIdentifier("confirmStop")
                    Button("Keep this watch") { dismiss() }.accessibilityIdentifier("keepWatch")
                }
            }
            .navigationTitle("Stop this watch?")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    private func stop() async {
        busy = true; error = nil
        defer { busy = false }
        do { stopped(try await model.service.stopPriceWatch(watch.id)); dismiss() } catch { self.error = model.say(error) }
    }
}
