import SwiftUI
import TravelKit

/// Budget in the trip's currency: an animated ring for the whole trip, one bar per category and the expense list.
struct BudgetView: View {
    @Environment(TripModel.self) private var model
    @State private var adding = false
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
                    SectionTitle(title: "Expenses")
                    if b.expenses.isEmpty { EmptyState(symbol: "creditcard", title: "No expenses yet", text: "Add what you spend; other currencies convert to the trip's.") }
                    VStack(spacing: 0) {
                        ForEach(b.expenses) { e in
                            HStack(spacing: 12) {
                                Image(systemName: Self.label(e.category).1).foregroundStyle(Theme.blue).frame(width: 34, height: 34).background(Theme.soft, in: .circle)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(e.title).foregroundStyle(Theme.ink)
                                    Text([Fmt.short(e.date), Self.payment(e.payment), e.createdByName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.system(size: 12)).foregroundStyle(Theme.muted)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(Fmt.money(e.brl ?? e.amount)).font(.system(size: 15, weight: .semibold))
                                    if e.currency != (model.budget?.currency ?? Fmt.currency) { Text(Fmt.money(e.amount, e.currency)).font(.system(size: 12)).foregroundStyle(Theme.muted) }
                                }
                            }
                            .padding(.vertical, 10)
                            .contextMenu {
                                if model.canEdit { Button("Delete", systemImage: "trash", role: .destructive) { Task { await model.deleteExpense(e.id) } } }
                            }
                            Divider()
                        }
                    }
                    .card(radius: Theme.rLg, padding: 12)
                }
                .padding(20)
            } else {
                ProgressView().padding(60)
            }
        }
        .screenBackground()
        .navigationTitle("Budget")
        .toolbar { if model.canEdit { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityIdentifier("addExpense") } }
        .sheet(isPresented: $adding) { ExpenseForm().environment(model) }
        .task { await model.loadBudget(); withAnimation(.smooth(duration: 1.1).delay(0.15)) { appeared = true } }
    }

    func ring(_ b: BudgetData) -> some View {
        let total = b.totalBudget ?? 0, spent = b.totalSpent ?? 0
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
                if total > 0 { Text(spent <= total ? "\(Fmt.money(total - spent)) left" : "\(Fmt.money(spent - total)) over").font(.system(size: 14, weight: .semibold)).foregroundStyle(spent <= total ? Theme.green : Theme.red) }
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

struct ExpenseForm: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var amount = ""
    @State private var currency = Fmt.currency
    @State private var category = "food"
    @State private var payment = "card"
    @State private var date = Date()
    /// Sent with every attempt from this form, so trying again after a lost reply doesn't add the expense twice.
    @State private var once = UUID().uuidString
    @State private var saving = false
    /// The server adds 3.5% IOF to card and cash purchases in dollars.
    var hasIOF: Bool { payment != "other" }
    /// QA B4: "1,850.50" is 1850.50, not 1.85.
    var value: Double? { Amount.parse(amount) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("What was it?", text: $title).accessibilityIdentifier("expenseTitle")
                HStack {
                    TextField("Amount", text: $amount).keyboardType(.decimalPad).font(.system(size: 22, weight: .semibold))
                        .accessibilityIdentifier("expenseAmount")
                    CurrencyPicker(selection: $currency, only: Fmt.currency == "BRL" ? ["BRL", "USD"] : [Fmt.currency])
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
                if currency == "USD", Fmt.currency == "BRL", let r = model.full?.fx?.rate, let a = value {
                    if hasIOF {
                        Text("≈ \(Fmt.money(a * r * 1.035)) at today's rate, with 3.5% IOF").foregroundStyle(Theme.muted)
                    } else {
                        Text("≈ \(Fmt.money(a * r)) at today's rate").foregroundStyle(Theme.muted)
                    }
                }
            }
            .navigationTitle("New expense").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("cancelExpense") }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard !saving else { return }
                        saving = true
                        Task {
                            let ok = await model.addExpense(["title": .string(title), "amount": .num(value), "once": .string(once),
                                                             "currency": .string(currency), "category": .string(category), "date": .string(Fmt.ymd(date)), "payment": .string(payment)])
                            saving = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(saving || title.isEmpty || value == nil)
                    .accessibilityIdentifier("saveExpense")
                }
            }
            .keyboardDone()
        }
        .interactiveDismissDisabled(!(title.isEmpty && amount.isEmpty))
        .presentationDetents([.medium, .large])
    }
}
