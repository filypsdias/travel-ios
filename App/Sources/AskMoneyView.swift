import SwiftUI
import TravelKit

// Two answers on the Ask screen that need no AI (travel #95, #96): how much is left, and what's left after one more cost.
// Both use the budget Money shows. Neither writes anything. The words are the website's (web/src/trip/AskMoney.tsx).

/// The two questions, and the tests kept in this conversation.
struct AskMoneyCard: View {
    @Environment(TripModel.self) private var model
    var openMoney: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("About the money").font(Theme.title).foregroundStyle(Theme.ink)
            Text("From the trip's own budget and expenses. No AI involved.").font(Theme.small).foregroundStyle(Theme.muted)
            NavigationLink { MoneyLeftView(openMoney: openMoney).environment(model) } label: { row("How much is left?", "scalemass") }
                .buttonStyle(.plain).accessibilityIdentifier("askBalance")
            NavigationLink { AffordView(openMoney: openMoney).environment(model) } label: { row("Can we afford it?", "slider.horizontal.3") }
                .buttonStyle(.plain).accessibilityIdentifier("askAfford")
            ForEach(model.costTests) { k in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "\(k.what.isEmpty ? String(localized: "Extra cost") : k.what) · \(Fmt.money(k.cost))").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                        (k.left < 0 ? Text("\(Fmt.money(-k.left)) over the budget") : Text("\(Fmt.money(k.left)) would be left"))
                            .font(Theme.small).foregroundStyle(k.left < 0 ? Theme.red : Theme.muted)
                    }
                    Spacer(minLength: 0)
                    Button { withAnimation(Theme.spring) { model.costTests.removeAll { $0.id == k.id } } } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                        .accessibilityLabel("Remove this test")
                }
                .accessibilityElement(children: .contain).accessibilityIdentifier("costTest")
            }
        }
        .card(radius: Theme.rLg)
    }
    func row(_ title: LocalizedStringKey, _ symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Theme.blue).frame(width: 26).accessibilityHidden(true)
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true)
        }
        .frame(minHeight: 44).contentShape(.rect)
    }
}

private struct BigAmount: View {
    var label: Text
    var value: Double
    var bad: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            label.font(Theme.small).foregroundStyle(Theme.muted)
            Text(Fmt.money(abs(value))).font(Theme.display(30)).foregroundStyle(bad ? Theme.red : Theme.ink).minimumScaleFactor(0.6).lineLimit(1).contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading).card(radius: Theme.rLg)
        .accessibilityElement(children: .combine)
    }
}

/// Loads the budget again while an answer is open: somebody else may add an expense.
private struct FreshBudget<Content: View>: View {
    @Environment(TripModel.self) private var model
    var openMoney: () -> Void
    @ViewBuilder var content: (BudgetData, BudgetPace) -> Content
    @State private var tried = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let b = model.budget {
                    let pace = BudgetPace(b, start: model.trip?.startDate, end: model.trip?.endDate, toBuy: model.toBuy.total)
                    if !pace.isSet { unset }
                    content(b, pace)
                } else if tried {
                    Button("Try again") { Task { await model.loadBudget() } }.buttonStyle(.bordered).buttonBorderShape(.capsule).padding(40).frame(maxWidth: .infinity)
                } else { ProgressView().frame(maxWidth: .infinity).padding(50) }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await model.loadBudget(); tried = true
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                if Task.isCancelled { return }
                if let b = try? await model.service.budget(trip: model.id) { withAnimation(Theme.spring) { model.budget = b } }
            }
        }
    }
    var unset: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No budget set").font(Theme.title).foregroundStyle(Theme.ink)
            Text("A total is needed to work out what's left and how much that is a day.").font(Theme.small).foregroundStyle(Theme.muted)
            Button("See all expenses", action: openMoney).buttonStyle(.bordered).buttonBorderShape(.capsule)
        }
        .frame(maxWidth: .infinity, alignment: .leading).card(radius: Theme.rLg)
    }
}

struct MoneyLeftView: View {
    @Environment(TripModel.self) private var model
    var openMoney: () -> Void
    var body: some View {
        FreshBudget(openMoney: openMoney) { b, pace in
            let left = pace.left(), bad = left < 0, over = pace.spent > pace.budget
            if pace.isSet {
                BigAmount(label: bad ? Text("Over the budget by") : pace.days.map { Text("Available for \($0) days") } ?? Text("Left in the budget"), value: left, bad: bad)
                    .accessibilityIdentifier("moneyLeft")
                VStack(spacing: 12) {
                    HStack {
                        Text("\(Fmt.money(pace.spent)) spent").fontWeight(.semibold).foregroundStyle(Theme.ink)
                        Spacer()
                        Text(pace.spent / pace.budget, format: .percent.precision(.fractionLength(0)).locale(Fmt.locale)).fontWeight(.semibold).foregroundStyle(over ? Theme.red : Theme.blue)
                    }
                    ProgressView(value: min(1, max(0, pace.spent / pace.budget))).tint(over ? Theme.red : Theme.blue)
                    if !bad, let d = pace.perDay() { LabeledContent("Per day") { Text(Fmt.money(d)).fontWeight(.semibold).foregroundStyle(Theme.ink) } }
                    if let n = b.offers?.count, n > 0 { LabeledContent("Booked, not added yet (\(n))") { Text(Fmt.money(pace.booked)).fontWeight(.semibold).foregroundStyle(Theme.ink) } }
                    if pace.toBuy > 0 { LabeledContent("Still to buy") { Text(Fmt.money(pace.toBuy)).fontWeight(.semibold).foregroundStyle(Theme.ink) } }
                    LabeledContent("Budget") { Text(Fmt.money(pace.budget)).fontWeight(.semibold).foregroundStyle(Theme.ink) }
                }
                .card(radius: Theme.rLg)
                NotCounted(sums: b.uncounted(with: model.toBuy))
            }
            if pace.ended { note(Text("The trip is over, so there's no amount per day.")) }
            if let split = b.split, split.on {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Between you").font(Theme.title).foregroundStyle(Theme.ink)
                    Text("Separate from what's left in the budget.").font(Theme.small).foregroundStyle(Theme.muted)
                    if split.transfers.isEmpty { Text("Everyone is even.").foregroundStyle(Theme.ink) }
                    ForEach(split.transfers) { x in
                        LabeledContent { Text(Fmt.money(x.amount)).fontWeight(.semibold).foregroundStyle(Theme.ink) } label: { Text("\(split.name(x.from)) owes \(split.name(x.to))") }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).card(radius: Theme.rLg)
            }
            if pace.isSet {
                Button(action: openMoney) {
                    Group { if model.canEdit, b.split?.on == true, b.split?.transfers.isEmpty == false { Text("Settle up") } else { Text("See all expenses") } }.frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large).accessibilityIdentifier("moneyOpen")
            }
        }
        .navigationTitle("How much is left?")
    }
    func note(_ t: Text) -> some View {
        Label { t } icon: { Image(systemName: "info.circle") }.font(Theme.small).foregroundStyle(Theme.ink)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Theme.blue.opacity(0.08), in: .rect(cornerRadius: 12))
    }
}

struct AffordView: View {
    var openMoney: () -> Void
    var body: some View {
        FreshBudget(openMoney: openMoney) { _, pace in if pace.isSet { AffordForm(pace: pace) } }
            .navigationTitle("Can we afford it?")
            .keyboardDone()
    }
}

private struct AffordForm: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var pace: BudgetPace
    @State private var what = ""
    @State private var count = 1
    @State private var each = ""
    @State private var cost = 0.0
    // Set once, so the handle and the comparison don't move when the budget changes behind them.
    @State private var step: Double
    @State private var top: Double
    @State private var first: Double

    init(pace: BudgetPace) {
        self.pace = pace
        _step = State(initialValue: pace.step); _top = State(initialValue: pace.top); _first = State(initialValue: pace.left())
    }
    var typedEach: Binding<String> { Binding { each } set: { each = $0; typed() } }
    var typedCount: Binding<Int> { Binding { count } set: { count = $0; typed() } }
    var slid: Binding<Double> { Binding { min(cost, top) } set: { slide($0) } }

    var body: some View {
        let after = pace.left(after: cost), bad = after < 0
        if abs(pace.left() - first) > 0.004 {
            Label { Text("The budget changed while you were here. \(Fmt.money(pace.left())) is left now.") } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                .font(Theme.small).foregroundStyle(Theme.ink)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color(hex: 0xF5A524).opacity(0.14), in: .rect(cornerRadius: 12))
        }
        VStack(spacing: 12) {
            TextField("What is it?", text: $what).accessibilityIdentifier("affordWhat")
            Divider()
            Stepper(value: typedCount, in: 1...99) { HStack { Text("How many"); Spacer(); Text(count, format: .number).fontWeight(.semibold) } }
            Divider()
            LabeledContent("Price each") {
                TextField(text: typedEach, prompt: Text(verbatim: Fmt.currencySymbol(Fmt.currency))) { Text("Price each") }
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).accessibilityIdentifier("affordEach")
            }
            if !each.trimmingCharacters(in: .whitespaces).isEmpty && Amount.parse(each) == nil {
                Text("Enter an amount like 1850.50 or 1,850.50.").font(.footnote).foregroundStyle(Theme.red)
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("affordInvalid")
            }
        }
        .foregroundStyle(Theme.ink).card(radius: Theme.rLg)
        VStack(spacing: 8) {
            HStack { Text("Extra cost").fontWeight(.semibold).foregroundStyle(Theme.ink); Spacer(); Text(Fmt.money(cost)).fontWeight(.semibold).foregroundStyle(Theme.blue).accessibilityIdentifier("affordCost") }
            HStack(spacing: 10) {
                Button { slide(cost - step) } label: { Image(systemName: "minus").frame(width: 30, height: 30) }
                    .disabled(cost <= 0).accessibilityLabel(Text("\(Fmt.money(step)) less")).accessibilityIdentifier("affordLess")
                Slider(value: slid, in: 0...top, step: step) { Text("Extra cost") }
                    .accessibilityValue(Text(Fmt.money(cost))).accessibilityIdentifier("affordSlider")
                Button { slide(cost + step) } label: { Image(systemName: "plus").frame(width: 30, height: 30) }
                    .accessibilityLabel(Text("\(Fmt.money(step)) more")).accessibilityIdentifier("affordMore")
            }
            .buttonStyle(.bordered).buttonBorderShape(.circle)
        }
        .card(radius: Theme.rLg)
        BigAmount(label: bad ? Text("Over the budget by") : Text("What would be left"), value: after, bad: bad).accessibilityIdentifier("affordLeft")
        if let now = pace.perDay(), let then = pace.perDay(after: cost), pace.left() > 0 {
            LabeledContent("Per day") { Text(verbatim: "\(Fmt.money(now)) → \(Fmt.money(then))").fontWeight(.semibold).foregroundStyle(bad ? Theme.red : Theme.ink) }.card(radius: Theme.rLg)
        }
        if bad { Text("That's over the budget. You can keep trying other amounts.").font(Theme.small).foregroundStyle(Theme.red) }
        Text("Just a test: nothing is recorded and the budget doesn't change.").font(Theme.small).foregroundStyle(Theme.muted)
        Button {
            withAnimation(Theme.spring) { model.costTests.append(CostTest(what: what.trimmingCharacters(in: .whitespaces), cost: cost, left: after)) }
            dismiss()
        } label: { Text("Keep this test").frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).disabled(cost <= 0).accessibilityIdentifier("keepTest")
    }

    func typed() { cost = max(0, (Double(count) * (Amount.parse(each) ?? 0) * 100).rounded() / 100) }
    func slide(_ v: Double) { cost = max(0, (v * 100).rounded() / 100); each = cost > 0 ? Amount.input((cost / Double(count) * 100).rounded() / 100) : "" }
}
