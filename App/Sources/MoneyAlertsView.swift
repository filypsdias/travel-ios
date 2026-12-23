import SwiftUI
import UserNotifications
import TravelKit

// Money alerts (#109): today's spending against the day's target, the dollar, and balances still open after the trip.
// Same words as the web's (web/src/trip/MoneyAlerts.tsx). The server works it out and sends the notifications.

private func percent(_ n: Double) -> String { (abs(n) / 100).formatted(.percent.precision(.fractionLength(1)).locale(Fmt.locale)) }
/// Four decimals, as Banco Central gives it.
private func quote(_ n: Double) -> String { n.formatted(.currency(code: "BRL").precision(.fractionLength(4)).locale(Fmt.locale)) }

private extension MoneyAlerts.Kind {
    var name: String { switch self { case .pace: String(localized: "Spending"); case .rate: String(localized: "Dollar"); case .settle: String(localized: "Balances") } }
    var look: (String, Color) {
        switch self {
        case .pace: ("chart.line.uptrend.xyaxis", Theme.red)
        case .rate: ("dollarsign", Theme.green)
        case .settle: ("scalemass.fill", Color(hex: 0x5E5CE6))
        }
    }
}

/// On the trip's first page: only what needs a look.
struct MoneyNow: View {
    var money: MoneyAlerts
    var rate: MoneyRate?
    var open: (MoneyAlerts.Kind) -> Void
    var body: some View {
        let kinds = money.now(rate)
        if !kinds.isEmpty {
            VStack(spacing: 0) {
                ForEach(kinds) { k in
                    Button { open(k) } label: { row(k) }.buttonStyle(.press).accessibilityIdentifier("moneyNow-\(k.rawValue)")
                    if k != kinds.last { Divider() }
                }
            }
            .card(radius: Theme.rLg, padding: 12)
        }
    }
    private func row(_ k: MoneyAlerts.Kind) -> some View {
        HStack(spacing: 14) {
            Image(systemName: k.look.0).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 40, height: 40).background(k.look.1, in: .rect(cornerRadius: 12)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                title(k).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                sub(k).font(Theme.small).foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true)
        }
        .padding(.vertical, 8).contentShape(.rect)
    }
    private func title(_ k: MoneyAlerts.Kind) -> Text {
        switch k {
        case .pace: money.usedUp ? Text("Over the trip's budget") : Text("Over today's target")
        case .rate: moveText(rate?.change ?? 0)
        case .settle: Text("Open balances")
        }
    }
    private func sub(_ k: MoneyAlerts.Kind) -> Text {
        switch k {
        case .pace: money.usedUp ? Text("\(Fmt.money(money.over, money.currency)) over the budget") : Text("\(Fmt.money(money.over, money.currency)) over today")
        case .rate: Text("Quote of \(Fmt.short(rate?.quoted))")
        case .settle: Text(verbatim: money.debts.mine.map { d in
            let a = Fmt.money(d.amount, money.currency)
            return d.owe ? String(localized: "You owe \(d.name) \(a)") : String(localized: "\(d.name) owes you \(a)")
        }.joined(separator: " · "))
        }
    }
}

private func moveText(_ change: Double) -> Text { change > 0 ? Text("Dollar up \(percent(change))") : Text("Dollar down \(percent(change))") }

/// The way in on the Money tab.
struct MoneyAlertsEntry: View {
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "bell.badge.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40).background(Theme.orange, in: .rect(cornerRadius: 12)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Money alerts").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                Text("Spending, the dollar and balances").font(Theme.small).foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true)
        }
        .card(padding: 14)
        .contentShape(.rect)
    }
}

struct MoneyAlertsView: View {
    enum Step: Hashable { case settings, afford }

    var model: TripModel
    /// Closes this and opens the budget, on its balances when true.
    var openMoney: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var kind: MoneyAlerts.Kind
    @State private var path: [Step] = []
    @State private var v: MoneyAlerts?
    @State private var rate: MoneyRate?
    @State private var asking = false
    @State private var rateError: String?
    @State private var busy = false
    @State private var saved = false
    @State private var error: String?
    /// Nil until iOS answered.
    @State private var allowed: UNAuthorizationStatus?

    init(model: TripModel, first: MoneyAlerts.Kind = .pace, openMoney: @escaping (Bool) -> Void) {
        self.model = model; self.openMoney = openMoney
        _kind = State(initialValue: first)
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let v { main(v) }
                else if let error { ContentUnavailableView { Label("Money alerts", systemImage: "bell") } description: { Text(verbatim: error) } }
                else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .navigationTitle("Money alerts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .settings: if let v { MoneyAlertSettings(prefs: v.prefs, note: note, busy: busy, error: error, clear: { error = nil }) { p in save(p) { path = []; saved = true } } }
                case .afford: AffordView(openMoney: { leave(false) }).environment(model)
                }
            }
        }
        .tint(Theme.blue)
        .task {
            allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            guard v == nil else { return }
            do {
                let m = try await model.service.moneyAlerts(trip: model.id)
                v = m
                if m.dollars { await askRate() }
            } catch { self.error = error.localizedDescription }
        }
    }

    // MARK: Main

    private func main(_ v: MoneyAlerts) -> some View {
        Form {
            if saved {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Alerts saved").fontWeight(.semibold).foregroundStyle(Theme.ink)
                            Text("They come from \(v.prefs.clock), where the trip is.").font(Theme.small).foregroundStyle(Theme.muted)
                        }
                    }
                    .accessibilityElement(children: .combine).accessibilityIdentifier("moneySaved")
                }
            }
            Section {
                Picker("Money alerts", selection: $kind) { ForEach(MoneyAlerts.Kind.allCases) { Text(verbatim: $0.name).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden()
                    .accessibilityIdentifier("moneyKinds")
            }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            switch kind {
            case .pace: pace(v)
            case .rate: dollar(v)
            case .settle: debts(v)
            }
            Section {
                // Turning one kind off leaves the other two as they are.
                Button { var p = v.prefs; p[kind].toggle(); save(p) } label: {
                    if v.prefs[kind] { Label("Mute alerts: \(kind.name)", systemImage: "bell.slash") } else { Label("Turn on alerts: \(kind.name)", systemImage: "bell") }
                }
                .disabled(busy)
                .accessibilityIdentifier("moneyMute")
            }
            if let error { Section { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) } }
        }
        .onChange(of: kind) { saved = false; error = nil }
        .bottomAction(on: .form) {
            Button { saved = false; error = nil; path = [.settings] } label: { Text("Alert settings") }.accessibilityIdentifier("moneySettings")
        }
    }

    private func big(_ label: Text, _ value: Text, _ color: Color = Theme.ink) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                label.font(Theme.small).foregroundStyle(Theme.muted)
                value.font(Theme.display(28)).foregroundStyle(color).minimumScaleFactor(0.6).lineLimit(1)
            }
            .accessibilityElement(children: .combine).accessibilityIdentifier("moneyHead")
        }
    }
    private func says(_ title: Text, _ sub: Text? = nil) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                title.fontWeight(sub == nil ? .regular : .semibold).foregroundStyle(Theme.ink)
                if let sub { sub.font(Theme.small).foregroundStyle(Theme.muted) }
            }
        }
    }
    private func amount(_ label: Text, _ n: Double, _ v: MoneyAlerts, strong: Bool = false) -> some View {
        LabeledContent { Text(verbatim: Fmt.money(n, v.currency)).fontWeight(strong ? .semibold : .regular).foregroundStyle(strong ? Theme.ink : Theme.muted) } label: { label }
    }
    private func toMoney(_ label: LocalizedStringKey, balances: Bool = false) -> some View {
        Button { leave(balances) } label: { Label(label, systemImage: balances ? "scalemass" : "creditcard") }.accessibilityIdentifier("moneyToBudget")
    }

    @ViewBuilder private func pace(_ v: MoneyAlerts) -> some View {
        switch v.state {
        case "no_budget":
            says(Text("Your trip has no budget yet"), Text("Set one to see how much each day can take."))
            Section { toMoney("Open budget") }
        case "no_dates":
            says(Text("Add the trip's dates to see a target for each day."))
            Section { amount(Text("Trip budget"), v.budget, v); toMoney("Open budget") }
        default:
            if v.usedUp { big(Text("Over the trip's budget"), Text(verbatim: Fmt.money(v.over, v.currency)), Theme.red) }
            else if v.state == "ended" { says(Text("The trip is over"), Text("There's no daily target any more. What's left is settling the balances.")) }
            else if v.state == "before" { big(Text("Target for each day of the trip"), Text(verbatim: Fmt.money(v.target ?? 0, v.currency))) }
            else if v.over > 0 { big(Text("Over today's target"), Text(verbatim: Fmt.money(v.over, v.currency)), Theme.red) }
            else { big(Text("Left for today"), Text(verbatim: Fmt.money(v.leftToday, v.currency)), Theme.blue) }
            if v.state == "during" {
                Section {
                    ForEach(v.byCategory) { c in amount(Text(verbatim: BudgetView.label(c.id).0), c.spent, v) }
                    amount(Text("Spent today"), v.spentToday, v, strong: true)
                    amount(Text("Today's target"), v.target ?? 0, v)
                } footer: { Text("The target is what was left of the budget this morning, shared by the days still to come. Booked plans you haven't added as expenses don't count.") }
            }
            Section {
                amount(Text("Trip budget"), v.budget, v)
                amount(Text("Spent so far"), v.spent, v)
                toMoney(v.expensesToday > 0 ? "Review today's expenses" : "Open budget")
            } footer: { if v.state != "during" { Text("Booked plans you haven't added as expenses don't count.") } }
        }
    }

    @ViewBuilder private func dollar(_ v: MoneyAlerts) -> some View {
        if !v.dollars { says(Text("Nothing on this trip is priced in dollars, so there's no rate to follow.")) }
        else if let r = rate {
            if !r.fresh {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.orange).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Group { if r.state == "stale" { Text("This quote is out of date") } else { Text("No quote right now") } }.fontWeight(.semibold).foregroundStyle(Theme.ink)
                            Text("Dollar alerts are paused until a new quote comes. Amounts already recorded don't change.").font(Theme.small).foregroundStyle(Theme.muted)
                        }
                    }
                }
            } else if let c = r.change, c != 0 { big(Text("Since \(Fmt.short(r.previousQuoted))"), moveText(c)) }
            else { big(Text("Dollar"), Text(verbatim: quote(r.rate ?? 0))) }
            if let n = r.rate, let day = r.quoted {
                Section {
                    if let p = r.previous, let d = r.previousQuoted { LabeledContent { Text(verbatim: quote(p)) } label: { Text("US$1 on \(Fmt.short(d))") } }
                    LabeledContent { Text(verbatim: quote(n)).fontWeight(.semibold).foregroundStyle(Theme.ink) } label: { if r.fresh { Text("US$1 on \(Fmt.short(day))") } else { Text("Last quote, \(Fmt.short(day))") } }
                } footer: { Text("Banco Central do Brasil's reference rate. Your bank's rate will differ.") }
            }
            Section {
                if !r.fresh { Button { Task { await askRate() } } label: { Label("Try again", systemImage: "arrow.clockwise") }.disabled(asking) }
                Button { path = [.afford] } label: { Label("Test a purchase", systemImage: "slider.horizontal.3") }.accessibilityIdentifier("moneyTest")
            } footer: { if let rateError { Text(verbatim: rateError).foregroundStyle(Theme.red) } }
        } else if let rateError {
            says(Text(verbatim: rateError))
            Section { Button { Task { await askRate() } } label: { Label("Try again", systemImage: "arrow.clockwise") }.disabled(asking) }
        } else { Section { ProgressView().frame(maxWidth: .infinity) } }
    }

    @ViewBuilder private func debts(_ v: MoneyAlerts) -> some View {
        if !v.debts.on {
            says(Text("Expenses aren't shared on this trip, so there's nothing to settle."))
            Section { toMoney("Open budget") }
        } else {
            if v.debts.transfers.isEmpty { says(Text("Everyone is settled up.")) } else {
                Section {
                    ForEach(v.debts.transfers, id: \.self) { t in amount(Text("\(t.from) pays \(t.to)"), t.amount, v) }
                } header: { Text("Open balances") } footer: { Text("Balances are separate from the spending figures: one never changes the other.") }
            }
            Section { toMoney("Open balances in the budget", balances: true) }
        }
    }

    /// These come as notifications: say so when this iPhone can't show them.
    private var note: AnyView? {
        guard !model.service.isDemo, let allowed, ![.authorized, .provisional, .ephemeral].contains(allowed) else { return nil }
        return AnyView(Section {
            if allowed == .denied {
                Button("Open iPhone Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }
            } else {
                Button("Turn on notifications") {
                    Task {
                        await PushCenter.shared.turnOn()
                        self.allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                    }
                }
            }
        } footer: { Text("Notifications are off on this iPhone, so these reminders can't show here.").foregroundStyle(Theme.orange) })
    }

    // MARK: Doing

    private func leave(_ balances: Bool) { dismiss(); openMoney(balances) }

    private func askRate() async {
        guard !asking else { return }
        asking = true; rateError = nil
        do { let r = try await model.service.moneyRate(trip: model.id); withAnimation(Theme.spring) { rate = r } } catch { rateError = error.localizedDescription }
        asking = false
    }

    private func save(_ p: MoneyAlerts.Prefs, then: @escaping () -> Void = {}) {
        guard !busy else { return }
        busy = true; error = nil; saved = false
        Task {
            do { let new = try await model.service.saveMoneyAlerts(p.body); withAnimation(Theme.spring) { v?.prefs = new; then() } } catch { withAnimation { self.error = error.localizedDescription } }
            busy = false
        }
    }
}

// MARK: - Settings

private struct MoneyAlertSettings: View {
    var note: AnyView?
    var busy: Bool
    var error: String?
    var clear: () -> Void
    var save: (MoneyAlerts.Prefs) -> Void
    @State private var p: MoneyAlerts.Prefs

    init(prefs: MoneyAlerts.Prefs, note: AnyView?, busy: Bool, error: String?, clear: @escaping () -> Void, save: @escaping (MoneyAlerts.Prefs) -> Void) {
        self.note = note; self.busy = busy; self.error = error; self.clear = clear; self.save = save
        _p = State(initialValue: prefs)
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $p.pace) { Text("Above the daily target"); Text("On trip days with spending above the target") }.accessibilityIdentifier("on-pace")
                Toggle(isOn: $p.rate) { Text("Moves of the dollar"); Text("Only on trips with prices in dollars") }.accessibilityIdentifier("on-rate")
                Toggle(isOn: $p.settle) { Text("Balances after the trip"); Text("A reminder in the week after the trip, if you're part of an open balance") }.accessibilityIdentifier("on-settle")
            } header: { Text("Only for you, on all your trips") }
            Section {
                Picker("Dollar move", selection: $p.threshold) { ForEach(MoneyAlerts.Prefs.thresholds, id: \.self) { n in Text("\(Fmt.percent(Double(n) / 100)) or more").tag(n) } }
                    .disabled(!p.rate).accessibilityIdentifier("moneyThreshold")
                Picker("Time of day", selection: $p.hour) { ForEach(MoneyAlerts.Prefs.hours, id: \.self) { h in Text(verbatim: MoneyAlerts.Prefs(hour: h).clock).tag(h) } }.accessibilityIdentifier("moneyHour")
            } footer: { Text("Each alert comes once at most, from this time on, where the trip is. Turning one off doesn't affect the others.") }
            if let note { note }
            if let error { Section { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) } }
        }
        .tint(Theme.blue)
        .onChange(of: p) { clear() }
        .bottomAction(on: .form) { Button { save(p) } label: { Text("Save") }.disabled(busy).accessibilityIdentifier("moneySave") }
        .navigationTitle("Alert settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}
