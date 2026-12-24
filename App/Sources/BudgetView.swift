import SwiftUI
import TravelKit

/// Budget in the trip's currency: an animated ring for the whole trip, one bar per category and the expense list.
struct BudgetView: View {
    @Environment(TripModel.self) private var model
    var openShopping: () -> Void = {}
    @State private var adding = false
    @State private var open: Expense?
    @State private var settings = false
    @State private var alerts = false
    @State private var me: Int?
    @State private var appeared = false

    static func label(_ c: String) -> (String, String) {
        switch c {
        case "flights": (String(localized: "Flights"), "airplane")
        case "hotels": (String(localized: "Stays"), "bed.double.fill")
        case "food": (String(localized: "Food"), "fork.knife")
        case "transport": (String(localized: "Transport"), "car.fill")
        case "activities": (String(localized: "Activities"), "ticket.fill")
        case "shopping": (String(localized: "Shopping"), "bag.fill")
        default: (String(localized: "Other"), "ellipsis.circle.fill")
        }
    }

    /// How an expense was paid: the server stores card, cash or other; older free text shows as typed.
    static func payment(_ p: String?) -> String? {
        switch p?.lowercased() {
        case "card": String(localized: "Card")
        case "cash": String(localized: "Cash")
        case "other": String(localized: "Other")
        default: p
        }
    }

    var body: some View {
        ScrollView {
            if let b = model.budget {
                VStack(alignment: .leading, spacing: 20) {
                    ring(b)
                    VStack(spacing: 14) {
                        ForEach(b.categories.filter { ($0.budget ?? 0) > 0 || $0.spent > 0 }) { c in category(c) }
                    }
                    .card(radius: Theme.rLg)
                    toBuy(model.toBuy)
                    if model.money != nil {
                        Button { alerts = true } label: { MoneyAlertsEntry() }.buttonStyle(.press).accessibilityIdentifier("moneyAlerts")
                    }
                    if let split = b.split {
                        if split.on {
                            Picker("Expenses", selection: Binding { model.showBalances } set: { v in withAnimation(Theme.spring) { model.showBalances = v } }) {
                                Text("Expenses").tag(false)
                                Text("Balances").tag(true)
                            }
                            .pickerStyle(.segmented).labelsHidden()
                            .accessibilityIdentifier("moneyTabs")
                        } else if model.isOwner {
                            SplitOffer { settings = true }
                        }
                    }
                    if model.showBalances, let split = b.split, split.on {
                        BalancesView(split: split, me: me, spent: b.totalSpent ?? 0, count: b.expenses.count) { settings = true }
                    } else {
                        expenses(b)
                    }
                }
                .padding(20)
            } else {
                ProgressView().padding(60)
            }
        }
        .refreshable { await model.refresh(); await model.loadMoney() }
        .screenBackground()
        .navigationTitle("Budget")
        .tripToolbar(when: model.canEdit, id: "addExpense") { adding = true }
        .sheet(isPresented: $adding) { ExpenseForm(me: me).environment(model) }
        .sheet(item: $open) { e in ExpenseDetail(id: e.id, me: me).environment(model) }
        .sheet(isPresented: $settings) { SplitSettings().environment(model) }
        .sheet(isPresented: $alerts, onDismiss: { Task { await model.loadMoney() } }) { MoneyAlertsView(model: model) { model.showBalances = $0 } }
        .task { await model.loadMoney() }
        .task { me = try? await model.service.me().user.id }
        .task { await model.loadBudget(); withAnimation(.smooth(duration: 1.1).delay(0.15)) { appeared = true } }
    }

    /// The money the shopping list still needs, as on the web. It isn't spent yet, so it's apart from the ring's share,
    /// but it's taken off what's left.
    @ViewBuilder func toBuy(_ t: ToBuy) -> some View {
        if t.count > 0 {
            Button(action: openShopping) {
                HStack(spacing: 12) {
                    Image(systemName: "bag.fill").foregroundStyle(Theme.blue).frame(width: 40, height: 40).background(Theme.soft, in: .circle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Shopping list").font(Theme.title).foregroundStyle(Theme.ink)
                        Text("\(t.count) still to buy").font(Theme.small).foregroundStyle(Theme.muted)
                        NotCounted(sums: t.unconverted)
                    }
                    Spacer(minLength: 8)
                    if t.total > 0 { Text(Fmt.money(t.total)).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink) }
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
                }
                .contentShape(.rect)
                .card(radius: Theme.rLg)
            }
            .buttonStyle(.press)
            .accessibilityIdentifier("budgetToBuy")
        }
    }

    @ViewBuilder func expenses(_ b: BudgetData) -> some View {
        SectionTitle(title: "Expenses")
        if b.expenses.isEmpty {
            EmptyState(symbol: "creditcard", title: "No expenses yet", text: "Add what you spend; other currencies convert to the trip's.")
        } else {
            VStack(spacing: 0) {
                ForEach(b.expenses) { e in
                    Button { open = e } label: { row(e, b) }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("expense-\(e.id)")
                        .contextMenu {
                            if model.canEdit { Button("Delete", systemImage: "trash", role: .destructive) { Task { await model.deleteExpense(e.id) } } }
                        }
                    if e.id != b.expenses.last?.id { Divider() }
                }
            }
            .card(radius: Theme.rLg, padding: 12)
        }
    }

    func row(_ e: Expense, _ b: BudgetData) -> some View {
        HStack(spacing: 12) {
            Image(systemName: Self.label(e.category).1).foregroundStyle(Theme.blue).frame(width: 34, height: 34).background(Theme.soft, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: e.title).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                Text(verbatim: [Fmt.short(e.date), who(e, b.split) ?? Self.payment(e.payment), who(e, b.split) == nil ? e.createdByName : nil].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(e.inTrip).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                if e.currency != (b.currency ?? Fmt.currency) { Text(Fmt.money(e.amount, e.currency)).font(.system(size: 12)).foregroundStyle(Theme.muted) }
            }
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true)
        }
        .padding(.vertical, 10)
        .contentShape(.rect)
    }

    /// "Paid by Maria", on a trip that splits its expenses.
    func who(_ e: Expense, _ split: SplitInfo?) -> String? {
        guard let split, split.on else { return nil }
        guard let payer = e.shared(in: split).payer else { return String(localized: "Nobody yet") }
        return String(localized: "paid by \(split.name(payer))")
    }

    func ring(_ b: BudgetData) -> some View {
        let total = b.totalBudget ?? 0, spent = b.totalSpent ?? 0, toBuy = model.toBuy.total
        let left = BudgetPace(b, start: nil, end: nil, toBuy: toBuy).left()
        let frac = total > 0 ? min(1.2, spent / total) : 0
        return HStack(spacing: 20) {
            ZStack {
                Circle().stroke(Theme.line, lineWidth: 14)
                Circle().trim(from: 0, to: appeared ? min(1, frac) : 0)
                    .stroke(frac > 1 ? Theme.red : Theme.blue, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(Fmt.percent(frac)).font(.system(size: 22, weight: .semibold)).contentTransition(.numericText())
            }
            .frame(width: 110, height: 110)
            VStack(alignment: .leading, spacing: 6) {
                Text("Spent").font(Theme.small).foregroundStyle(Theme.muted)
                Text(Fmt.money(spent)).font(Theme.display(24)).foregroundStyle(Theme.ink).minimumScaleFactor(0.7).lineLimit(1)
                Text(total > 0 ? "of \(Fmt.money(total))" : "No budget set").font(Theme.small).foregroundStyle(Theme.muted)
                if toBuy > 0 {
                    Text(verbatim: "\(String(localized: "Shopping list")) · \(Fmt.money(toBuy))").font(Theme.small).foregroundStyle(Theme.muted)
                        .accessibilityIdentifier("budgetShopping")
                }
                if total > 0 {
                    Text(left >= 0 ? "\(Fmt.money(left)) left" : "\(Fmt.money(-left)) over").font(.system(size: 14, weight: .semibold)).foregroundStyle(left >= 0 ? Theme.green : Theme.red)
                        .accessibilityIdentifier("budgetLeft")
                }
            }
        }
        .card(radius: Theme.rLg, padding: 20)
    }

    func category(_ c: BudgetCategory) -> some View {
        let (name, symbol) = Self.label(c.id)
        let budget = c.budget ?? 0
        let frac = budget > 0 ? c.spent / budget : (c.spent > 0 ? 1 : 0)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(name, systemImage: symbol).font(.system(size: 15, weight: .medium))
                Spacer()
                Text(verbatim: "\(Fmt.money(c.spent))\(budget > 0 ? " / \(Fmt.money(budget))" : "")").font(.system(size: 13)).foregroundStyle(Theme.muted)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line)
                    Capsule().fill(frac > 1 ? Theme.red : Theme.blue).frame(width: g.size.width * (appeared ? min(1, frac) : 0))
                }
            }
            .frame(height: 8)
        }
    }
}

/// Amounts left out of a total because their currency has no exchange rate right now. Nothing when there are none.
struct NotCounted: View {
    var sums: [CurrencySum]
    var body: some View {
        if !sums.isEmpty {
            Text("Not counted, no exchange rate right now: \(sums.map { Fmt.money($0.amount, $0.currency) }.joined(separator: " + "))")
                .font(Theme.small).foregroundStyle(Theme.red).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("notCounted")
        }
    }
}

extension Expense {
    /// Its amount in the trip's currency; in its own when the server sent no converted one.
    var inTrip: String { brl.map { Fmt.money($0) } ?? Fmt.money(amount, currency) }
}

/// A new expense, or an old one being changed. On a trip that splits its expenses: who paid and who shares it, with
/// everyone's part shown before saving (the same choices as on the web).
struct ExpenseForm: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var expense: Expense?
    var me: Int?
    @State private var title: String
    @State private var amount: String
    @State private var currency: String
    @State private var category: String
    @State private var payment: String
    @State private var date: Date
    @State private var split: SplitDraft?
    @State private var saving = false
    /// Sent with a new expense, so tapping Add again after a lost connection doesn't save it twice.
    @State private var once = UUID().uuidString

    init(expense: Expense? = nil, me: Int? = nil) {
        self.expense = expense; self.me = me
        _title = State(initialValue: expense?.title ?? "")
        _amount = State(initialValue: Amount.input(expense?.amount))
        _currency = State(initialValue: expense?.currency ?? Fmt.currency)
        _category = State(initialValue: expense?.category ?? "food")
        _payment = State(initialValue: expense?.payment ?? "card")
        _date = State(initialValue: Fmt.date(expense?.date) ?? Date())
    }
    /// Only currencies with a rate: an older server sends just the dollar's, on a trip in reais.
    var currencies: [String] {
        let known = model.full?.exchange.currencies ?? [Fmt.currency]
        return known.contains(currency) ? known : known + [currency]
    }
    /// On a trip in reais the server adds 3.5% IOF to card and cash purchases in another currency.
    var hasIOF: Bool { payment != "other" }

    /// QA B4: "1,850.50" is 1850.50, not 1.85.
    var value: Double? { Amount.parse(amount) }
    var info: SplitInfo? { model.budget?.split.flatMap { $0.on && !$0.people.isEmpty ? $0 : nil } }
    var ready: Bool {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty, let value, value > 0, !saving else { return false }
        return split?.problem(value, currency) == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What was it?", text: $title).accessibilityIdentifier("expenseTitle")
                    HStack {
                        TextField("Amount", text: $amount).keyboardType(.decimalPad).font(.system(size: 22, weight: .semibold))
                            .accessibilityIdentifier("expenseAmount")
                        CurrencyPicker(selection: $currency, only: currencies)
                    }
                    if !amount.trimmingCharacters(in: .whitespaces).isEmpty && value == nil {
                        Text("Enter an amount like 1850.50 or 1,850.50.").font(.footnote).foregroundStyle(Theme.red).accessibilityIdentifier("amountInvalid")
                    }
                    Picker("Category", selection: $category) {
                        ForEach(["flights", "hotels", "food", "transport", "activities", "shopping", "other"], id: \.self) { c in
                            Label(BudgetView.label(c).0, systemImage: BudgetView.label(c).1).tag(c)
                        }
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date).id("date-\(Fmt.ymd(date))").environment(\.timeZone, Fmt.tz)
                    LabeledContent("Paid with") {
                        Picker("Paid with", selection: $payment) {
                            ForEach(["card", "cash", "other"], id: \.self) { p in Text(BudgetView.payment(p) ?? p).tag(p) }
                        }
                        .pickerStyle(.segmented).frame(width: 200)
                        .accessibilityIdentifier("expensePayment")
                    }
                    if let x = model.full?.exchange, currency != x.to, let a = value, let v = x.convert(a, from: currency, iof: hasIOF) {
                        if hasIOF, x.to == "BRL" {
                            Text("≈ \(Fmt.money(v)) at today's rate, with 3.5% IOF").foregroundStyle(Theme.muted)
                        } else {
                            Text("≈ \(Fmt.money(v)) at today's rate").foregroundStyle(Theme.muted)
                        }
                    }
                }
                if let info, let draft = Binding($split) { SplitEditor(info: info, me: me, draft: draft, amount: value ?? 0, currency: currency) }
            }
            .navigationTitle(expense == nil ? Text("New expense") : Text("Edit expense")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("cancelExpense") }
                ToolbarItem(placement: .confirmationAction) {
                    Button { save() } label: { if saving { ProgressView() } else if expense == nil { Text("Add") } else { Text("Save") } }
                        .disabled(!ready)
                        .accessibilityIdentifier("saveExpense")
                }
            }
            .keyboardDone()
        }
        .onAppear { if split == nil, let info { split = SplitDraft(info, me: me, expense: expense) } }
        .interactiveDismissDisabled(!(title.isEmpty && amount.isEmpty))
        .presentationDetents(info == nil ? [.medium, .large] : [.large])
    }

    func save() {
        guard ready else { return }
        saving = true
        var body: Fields = ["title": .string(title), "amount": .num(value), "currency": .string(currency), "category": .string(category),
                            "date": .string(Fmt.ymd(date)), "payment": .string(payment)]
        if let split { body.merge(split.body) { $1 } }
        Task {
            var ok = false
            if let expense { ok = await model.updateExpense(expense.id, body) } else {
                body["once"] = .string(once)
                ok = await model.addExpense(body)
            }
            saving = false
            if ok { dismiss() }
        }
    }
}
