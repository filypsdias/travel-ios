import SwiftUI
import TravelKit

/// Budget in the trip's currency: the limit with what's spent, still to buy and left, the expenses, and one bar per category.
struct BudgetView: View {
    @Environment(TripModel.self) private var model
    var openShopping: () -> Void = {}
    @State private var adding = false
    @State private var open: Expense?
    @State private var settings = false
    @State private var alerts = false
    @State private var editing = false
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
                    BudgetCard(budget: b, toBuy: model.toBuy, canEdit: model.canEdit, appeared: appeared, openShopping: openShopping) { editing = true }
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
                    let categories = b.categories.filter { ($0.budget ?? 0) > 0 || $0.spent > 0 }
                    if !categories.isEmpty {
                        SectionTitle(title: "By category")
                        VStack(spacing: 14) { ForEach(categories) { c in category(c) } }.card(radius: Theme.rLg)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            } else {
                ProgressView().padding(60)
            }
        }
        .refreshable { await model.refresh(); await model.loadMoney() }
        .screenBackground()
        .navigationTitle("Budget")
        .tripToolbar(when: model.canEdit, id: "addExpense", label: "Add expense") { adding = true }
        .sheet(isPresented: $adding) { ExpenseForm(me: me).environment(model) }
        .sheet(isPresented: $editing) { BudgetSheet(budget: model.budget).environment(model) }
        .sheet(item: $open) { e in ExpenseDetail(id: e.id, me: me).environment(model) }
        .sheet(isPresented: $settings) { SplitSettings().environment(model) }
        .sheet(isPresented: $alerts, onDismiss: { Task { await model.loadMoney() } }) { MoneyAlertsView(model: model) { model.showBalances = $0 } }
        .task { await model.loadMoney() }
        .task { me = try? await model.service.me().user.id }
        .task { await model.loadBudget(); withAnimation(.smooth(duration: 1.1).delay(0.15)) { appeared = true } }
    }

    @ViewBuilder func expenses(_ b: BudgetData) -> some View {
        SectionTitle(title: "Recent expenses")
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

/// The first thing in Money: the limit, what's spent and what the shopping list still needs, and what's left. Without a
/// limit there's nothing to be left of, so it only says the first two.
struct BudgetCard: View {
    var budget: BudgetData
    var toBuy: ToBuy
    var canEdit: Bool
    var appeared: Bool
    var openShopping: () -> Void
    var edit: () -> Void

    var body: some View {
        let pace = BudgetPace(budget, start: nil, end: nil, toBuy: toBuy.total)
        VStack(alignment: .leading, spacing: 12) {
            row { Text("Trip budget").font(.headline).foregroundStyle(Theme.ink) } trailing: {
                if canEdit, pace.isSet {
                    Button(action: edit) {
                        Text("Edit budget").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.action)
                            .padding(.horizontal, 18).padding(.vertical, 8).frame(minHeight: 44)
                            .background(Theme.soft, in: .capsule).contentShape(.capsule)
                    }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("editBudget")
                }
            }
            if pace.isSet {
                Text(Fmt.money(pace.budget)).font(.largeTitle.weight(.bold)).monospacedDigit().foregroundStyle(Theme.ink)
                    .minimumScaleFactor(0.5).contentTransition(.numericText()).accessibilityIdentifier("budgetTotal")
                if budget.categoriesOnly {
                    Text("The sum of your category limits").font(.subheadline).foregroundStyle(Theme.muted)
                }
                SplitBar(spent: appeared ? pace.bar.spent : 0, booked: appeared ? pace.bar.booked : 0, toBuy: appeared ? pace.bar.toBuy : 0)
            } else {
                Text("No budget set").font(.title2.weight(.semibold)).foregroundStyle(Theme.muted).accessibilityIdentifier("noBudget")
                if canEdit {
                    Button(action: edit) {
                        Text("Set budget").font(.headline).foregroundStyle(.white).multilineTextAlignment(.center)
                            .padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 50)
                            .background(Theme.action, in: .capsule).contentShape(.capsule)
                    }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("setBudget")
                }
            }
            row { dot(AITheme.accent, Text("Spent").foregroundStyle(Theme.ink)) } trailing: { sum(pace.spent) }
                .frame(minHeight: 32)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("budgetSpent")
            if let n = budget.offers?.count, n > 0 {
                row { dot(Theme.orange, Text("Booked, not added yet (\(n))").foregroundStyle(Theme.ink)) } trailing: { sum(pace.booked) }
                    .frame(minHeight: 32)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("budgetBooked")
            }
            Button(action: openShopping) {
                row {
                    dot(Theme.ai, Text("Still to buy").foregroundStyle(Theme.action))
                } trailing: {
                    HStack(spacing: 8) {
                        sum(toBuy.total)
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.action).accessibilityHidden(true)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.press)
            .accessibilityHint(Text("Open shopping list"))
            .accessibilityIdentifier("budgetToBuy")
            if toBuy.unpriced > 0 {
                Text("\(toBuy.unpriced) items without a price").font(.subheadline).foregroundStyle(Theme.muted).accessibilityIdentifier("budgetUnpriced")
            }
            NotCounted(sums: uncounted)
            if pace.isSet {
                Divider()
                let left = pace.left()
                row {
                    (pace.over > 0 ? Text("Over budget by") : Text("Left to spend")).font(.headline).foregroundStyle(pace.over > 0 ? Theme.overage : Theme.ink)
                } trailing: {
                    Text(Fmt.money(abs(left))).font(.title2.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(pace.over > 0 ? Theme.overage : Theme.positive).contentTransition(.numericText())
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("budgetLeft")
                if !uncounted.isEmpty {
                    Text("Partial: some amounts aren't counted.").font(.subheadline).foregroundStyle(Theme.muted).accessibilityIdentifier("budgetPartial")
                }
            }
        }
        .card(radius: 24, padding: 18)
    }

    private var uncounted: [CurrencySum] { budget.uncounted(with: toBuy) }

    private func sum(_ v: Double) -> some View {
        Text(Fmt.money(v)).font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText())
    }
    private func dot(_ color: Color, _ text: Text) -> some View {
        HStack(spacing: 10) {
            Circle().fill(color).frame(width: 10, height: 10).accessibilityHidden(true)
            text.font(.body)
        }
    }
    /// The amount beside its name; under it when the text is too big for both, so no amount is ever cut.
    private func row<L: View, T: View>(@ViewBuilder _ leading: () -> L, @ViewBuilder trailing: () -> T) -> some View {
        let l = leading(), t = trailing()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { l.fixedSize(horizontal: true, vertical: false); Spacer(minLength: 0); t.fixedSize(horizontal: true, vertical: false) }
            VStack(alignment: .leading, spacing: 4) { l; t }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Spent, booked and still to buy, as parts of the limit. Only a drawing: the amounts beside it say the same.
private struct SplitBar: View {
    var spent: Double
    var booked: Double
    var toBuy: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Theme.line
                HStack(spacing: 2) {
                    if spent > 0 { AITheme.accent.frame(width: g.size.width * spent) }
                    if booked > 0 { Theme.orange.frame(width: max(0, g.size.width * booked - (spent > 0 ? 2 : 0))) }
                    if toBuy > 0 { Theme.ai.frame(width: max(0, g.size.width * toBuy - (spent > 0 || booked > 0 ? 2 : 0))) }
                }
            }
        }
        .frame(height: 10)
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }
}

/// Sets or changes the whole trip's limit. Nothing is saved until Save budget.
struct BudgetSheet: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    var isNew: Bool
    @State private var draft: BudgetDraft
    @State private var selection: TextSelection?
    @State private var saving = false
    @State private var error: String?
    @FocusState private var typing: Bool

    init(budget: BudgetData?) {
        let d = BudgetDraft(budget)
        isNew = d.text.isEmpty && d.fromCategories == nil
        _draft = State(initialValue: d)
        // The amount there is, picked, so typing replaces it.
        _selection = State(initialValue: d.text.isEmpty ? nil : TextSelection(range: d.text.startIndex..<d.text.endIndex))
    }

    private var currency: String { model.budget?.currency ?? Fmt.currency }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Trip total").font(.headline).foregroundStyle(Theme.ink)
                    HStack(spacing: 14) {
                        Text(verbatim: currency).font(.headline).foregroundStyle(Theme.muted).accessibilityHidden(true)
                        TextField("Trip total", text: $draft.text, selection: $selection, prompt: draft.fromCategories.map { Text(verbatim: Amount.input($0)) })
                            .font(.title2.weight(.semibold)).monospacedDigit()
                            .keyboardType(.decimalPad)
                            .focused($typing)
                            .accessibilityIdentifier("budgetAmount")
                    }
                    .padding(.horizontal, 18).frame(minHeight: 64)
                    .background(.white, in: .rect(cornerRadius: 20))
                    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(draft.invalid ? Theme.overage : Theme.action, lineWidth: 2))
                    Text("Trip currency · \(Fmt.locale.localizedString(forCurrencyCode: currency) ?? currency)").font(.subheadline).foregroundStyle(Theme.muted)
                    if draft.invalid {
                        Text("Enter an amount greater than zero.").font(.subheadline).foregroundStyle(Theme.overage).accessibilityIdentifier("budgetInvalid")
                    }
                    if let sum = draft.fromCategories {
                        Text("Your category limits add up to \(Fmt.money(sum)), and that's the total now. An amount here replaces that total; the category limits stay.")
                            .font(.subheadline).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("budgetFromCategories")
                    }
                    if let total = draft.preview { preview(total) }
                    NotCounted(sums: model.budget?.uncounted(with: model.toBuy) ?? model.toBuy.unconverted)
                    if let error {
                        Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                            .font(.subheadline).foregroundStyle(Theme.overage).accessibilityIdentifier("budgetError")
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .bottomAction {
                Button { save() } label: {
                    Group { if saving { ProgressView() } else { Text("Save budget") } }.font(.headline).frame(maxWidth: .infinity, minHeight: 32)
                }
                .tint(Theme.action)
                .disabled(draft.total == nil || saving)
                .accessibilityIdentifier("saveBudget")
            }
            .screenBackground()
            .navigationTitle(isNew ? Text("Set budget") : Text("Edit budget")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving).accessibilityIdentifier("cancelBudget") } }
        }
        .onAppear { typing = true }
        .interactiveDismissDisabled(saving)
        .presentationDetents(type.isAccessibilitySize ? [.large] : [.medium, .large])
    }

    private func preview(_ total: Double) -> some View {
        let left = total - (model.budget?.totalSpent ?? 0) - (model.budget?.bookedTotal ?? 0) - model.toBuy.total, over = left < 0
        let name = (over ? Text("Over budget by") : Text("After expenses, bookings and shopping")).font(.subheadline.weight(.semibold)).foregroundStyle(over ? Theme.overage : Theme.ink)
        let sum = Text(Fmt.money(abs(left))).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(over ? Theme.overage : Theme.positive)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { name.fixedSize(); Spacer(minLength: 0); sum.fixedSize() }
            VStack(alignment: .leading, spacing: 4) { name; sum }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("budgetPreview")
    }

    private func save() {
        guard let total = draft.total, !saving else { return }
        saving = true; error = nil
        Task {
            let problem = await model.setBudget(total: total)
            saving = false
            if let problem { error = problem; AccessibilityNotification.Announcement(problem).post() } else { dismiss() }
        }
    }
}

/// Amounts left out of a total because their currency has no exchange rate right now. Nothing when there are none.
struct NotCounted: View {
    var sums: [CurrencySum]
    var body: some View {
        if !sums.isEmpty {
            Text("Not counted — exchange rate unavailable: \(sums.map { Fmt.money($0.amount, $0.currency) }.joined(separator: " + "))")
                .font(Theme.small).foregroundStyle(Theme.overage).multilineTextAlignment(.leading)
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
