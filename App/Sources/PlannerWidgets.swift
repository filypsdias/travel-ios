import SwiftUI
import TravelKit

// The planner's answer widgets (travel #83): drawn under the AI's last question instead of its chips.
// Each sends a readable line as the user's message ("2 adults · 1 baby") with the value the server reads.

/// "I don't know" under a widget: an answer with no value, the AI picks or asks later.
private struct DontKnow: View {
    var title: LocalizedStringKey = "I don't know"
    var tap: () -> Void
    var body: some View {
        Button(title, action: tap)
            .font(.system(size: 14, weight: .medium))
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("widgetDontKnow")
    }
}

private struct Confirm: View {
    var title: String
    var disabled = false
    var tap: () -> Void
    var body: some View {
        Button(action: tap) {
            Text(verbatim: title).font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).padding(.vertical, 4)
        }
        .buttonStyle(.glassProminent)
        .disabled(disabled)
        .accessibilityIdentifier("widgetConfirm")
    }
}

/// W6: who's coming. Adults, kids and babies, and the age of each kid (the AI picks places for their ages);
/// then what to plan around (a stroller, naps…). Every number sits in one column, right-aligned, digits lined up.
struct WhoWidget: View {
    var props: PlanUI.Who
    var send: (String, PlanAnswer) -> Void
    @State private var adults: Int
    @State private var kids: Int
    @State private var babies: Int
    @State private var ages: [Int]
    @State private var needs: [String]

    init(props: PlanUI.Who, send: @escaping (String, PlanAnswer) -> Void) {
        self.props = props; self.send = send
        _adults = State(initialValue: min(20, max(1, props.adults)))
        _kids = State(initialValue: min(10, max(0, props.kids)))
        _babies = State(initialValue: min(10, max(0, props.babies)))
        _ages = State(initialValue: (0..<min(10, max(0, props.kids))).map { i in props.ages.indices.contains(i) ? min(17, max(2, props.ages[i])) : 8 })
        _needs = State(initialValue: props.needs.filter { id in props.needOptions.contains { $0.id == id } })
    }

    /// "2 adults · 2 kids (4, 9) · 1 baby · Stroller, Nap time"
    var line: String {
        var parts = [String(localized: "\(adults) adults")]
        if kids > 0 { parts.append(String(localized: "\(kids) kids") + " (" + ages.prefix(kids).map(String.init).joined(separator: ", ") + ")") }
        if babies > 0 { parts.append(String(localized: "\(babies) babies")) }
        let picked = props.needOptions.filter { needs.contains($0.id) }.map(\.label)
        if !picked.isEmpty { parts.append(picked.joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                row("Adults", "18 or older", value: $adults, in: 1...20, id: "whoAdults")
                Divider()
                row("Kids", "2 to 17", value: $kids, in: 0...10, id: "whoKids")
                ForEach(0..<kids, id: \.self) { i in
                    GridRow {
                        Text("Age of kid \(i + 1)").font(.system(size: 14)).foregroundStyle(Theme.muted).padding(.leading, 12)
                        // The age lines up with the counts above; the menu sits where the steppers are.
                        Text(verbatim: "\(age(i).wrappedValue)").font(.system(size: 16, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.ink)
                            .gridColumnAlignment(.trailing)
                        Picker("Age of kid \(i + 1)", selection: age(i)) {
                            ForEach(2...17, id: \.self) { a in Text(verbatim: "\(a)").tag(a) }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .frame(width: 94, alignment: .trailing)
                        .accessibilityIdentifier("whoAge-\(i + 1)")
                    }
                }
                Divider()
                row("Babies", "Under 2", value: $babies, in: 0...10, id: "whoBabies")
            }
            if !props.needOptions.isEmpty {
                Text(verbatim: props.needsTitle ?? String(localized: "Anything we should plan around?"))
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    .padding(.top, 4)
                Flow(spacing: 8) {
                    ForEach(props.needOptions) { n in
                        let on = needs.contains(n.id)
                        Button {
                            withAnimation(Theme.spring) { if on { needs.removeAll { $0 == n.id } } else { needs.append(n.id) } }
                        } label: {
                            HStack(spacing: 5) {
                                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                                Text(verbatim: n.label).font(.system(size: 14, weight: .medium))
                            }
                            .foregroundStyle(on ? .white : Theme.ink)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(on ? Theme.blue : .white.opacity(0.9), in: .capsule)
                            .overlay(Capsule().stroke(on ? .clear : Theme.line, lineWidth: 1))
                        }
                        .buttonStyle(.press)
                        .accessibilityAddTraits(on ? [.isSelected] : [])
                        .accessibilityIdentifier("need-\(n.id)")
                    }
                }
                .sensoryFeedback(.selection, trigger: needs)
            }
            Confirm(title: line) {
                send(line, .who(adults: adults, kids: kids, babies: babies, ages: Array(ages.prefix(kids)), needs: props.needOptions.map(\.id).filter { needs.contains($0) }))
            }
            .padding(.top, 4)
            DontKnow { send(String(localized: "I don't know"), .dontKnow("who")) }
        }
        .onChange(of: kids) { _, n in
            if ages.count < n { ages += Array(repeating: 8, count: n - ages.count) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("whoWidget")
    }

    func age(_ i: Int) -> Binding<Int> {
        Binding(get: { ages.indices.contains(i) ? ages[i] : 8 }, set: { v in if ages.indices.contains(i) { ages[i] = v } })
    }

    /// Label left, the count right-aligned with tabular digits, the stepper right: one row of the grid.
    func row(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, value: Binding<Int>, in range: ClosedRange<Int>, id: String) -> some View {
        GridRow {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: "\(value.wrappedValue)").font(.system(size: 18, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.ink)
                .contentTransition(.numericText())
                .frame(minWidth: 26, alignment: .trailing)
                .gridColumnAlignment(.trailing)
            Stepper(title, value: value, in: range)
                .labelsHidden()
                .frame(width: 94, alignment: .trailing)
                .accessibilityIdentifier(id)
        }
    }
}

/// W3: when. Exact dates, a month from the next twelve (or several to compare, up to six), or flexible; and how many nights.
struct WhenWidget: View {
    enum Mode: String, CaseIterable { case dates, month, flexible }
    var props: PlanUI.When
    var send: (String, PlanAnswer) -> Void
    @State private var mode: Mode
    /// The months picked, in calendar order: one, or several when the server compares them.
    @State private var picked: [String]
    @State private var nights: Int
    @State private var start: Date
    @State private var end: Date

    init(props: PlanUI.When, send: @escaping (String, PlanAnswer) -> Void) {
        self.props = props; self.send = send
        _mode = State(initialValue: Mode(rawValue: props.mode) ?? .month)
        let chosen = props.multi ? props.selected : []
        _picked = State(initialValue: chosen.isEmpty ? props.month.map { [$0] } ?? [] : Array(chosen.prefix(PlanUI.When.maxPicks)))
        _nights = State(initialValue: min(props.max, max(props.min, props.nights)))
        // Exact dates start in the chosen month (or the first one offered), as long as the chosen nights.
        let first = Fmt.date(String((props.month ?? props.months.first?.value ?? "").prefix(7)) + "-01")
            ?? Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date()
        // An answer being edited brings its own dates back.
        let from = Fmt.date(props.start) ?? first
        _start = State(initialValue: from)
        _end = State(initialValue: Fmt.date(props.end).map { max($0, from) } ?? Calendar.current.date(byAdding: .day, value: props.nights, to: from) ?? from)
    }

    var line: String {
        let n = String(localized: "\(nights) nights")
        switch mode {
        case .month: return (picked.sorted().map { Fmt.monthYear($0) } + [n]).filter { !$0.isEmpty }.joined(separator: picked.count > 1 ? ", " : " · ")
        case .flexible: return String(localized: "Flexible") + " · " + n
        case .dates: return Fmt.range(Fmt.ymd(start), Fmt.ymd(end))
        }
    }

    var answer: PlanAnswer {
        switch mode {
        case .month: picked.count > 1 ? .months(picked, nights: nights) : .month(picked.first ?? "", nights: nights)
        case .flexible: .flexible(nights: nights)
        case .dates: .dates(start: Fmt.ymd(start), end: Fmt.ymd(end))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("When", selection: $mode.animation(Theme.spring)) {
                Text("Exact dates").tag(Mode.dates)
                Text("Month").tag(Mode.month)
                Text("Flexible").tag(Mode.flexible)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("whenMode")

            switch mode {
            case .dates:
                // Trip days in the zone Fmt.ymd writes them in (QA B3); a new id closes the popover after a pick (QA F-70).
                DatePicker("Leave", selection: $start, in: Date()..., displayedComponents: .date).id("leave-\(Fmt.ymd(start))").environment(\.timeZone, Fmt.tz)
                DatePicker("Return", selection: $end, in: start..., displayedComponents: .date).id("return-\(Fmt.ymd(end))").environment(\.timeZone, Fmt.tz)
            case .month:
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(props.months, id: \.value) { m in
                        let on = picked.contains(m.value)
                        Button { withAnimation(Theme.spring) { toggle(m.value) } } label: {
                            Text(verbatim: m.label).font(.system(size: 13, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(on ? .white : Theme.ink)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(on ? Theme.blue : .white.opacity(0.9), in: .rect(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? .clear : Theme.line, lineWidth: 1))
                        }
                        .buttonStyle(.press)
                        .accessibilityAddTraits(on ? [.isSelected] : [])
                        .accessibilityIdentifier("month-\(m.value)")
                    }
                }
                .sensoryFeedback(.selection, trigger: picked)
                if props.multi {
                    Text(picked.count >= PlanUI.When.maxPicks ? LocalizedStringKey("That's the most months to compare.") : LocalizedStringKey("Pick one month, or a few to compare."))
                        .font(.system(size: 13)).foregroundStyle(Theme.muted)
                        .accessibilityIdentifier("whenMultiHint")
                }
            case .flexible:
                Text("Any time works. The AI suggests a good season.").font(.system(size: 14)).foregroundStyle(Theme.muted)
            }

            if mode != .dates {
                Stepper(value: $nights, in: props.min...props.max) {
                    HStack {
                        Text("Length").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                        Spacer()
                        Text("\(nights) nights").font(.system(size: 16, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.ink).contentTransition(.numericText())
                    }
                }
                .accessibilityIdentifier("whenNights")
            }
            Confirm(title: line, disabled: mode == .month && picked.isEmpty) { send(line, answer) }
            DontKnow { send(String(localized: "I don't know"), .dontKnow("when")) }
        }
        .onChange(of: start) { _, s in if end < s { end = Calendar.current.date(byAdding: .day, value: nights, to: s) ?? s } }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("whenWidget")
    }

    /// One month replaces the other, unless several may be compared (then a tap adds or removes, at most six).
    func toggle(_ value: String) {
        guard props.multi else { picked = [value]; return }
        if picked.contains(value) { picked.removeAll { $0 == value } }
        else if picked.count < PlanUI.When.maxPicks { picked = (picked + [value]).sorted() }
    }
}

/// W4: the budget, for the whole trip or per person, with three levels and what such a trip usually costs.
/// Amounts are kept for the whole trip and shown in the chosen scope. The currency can be switched (rough rates),
/// the amount typed like money (tap it), and the slider moves in round steps that grow with the amount.
struct BudgetWidget: View {
    var props: PlanUI.Budget
    var send: (String, PlanAnswer) -> Void
    /// `props` in the currency picked here.
    @State private var b: PlanUI.Budget
    @State private var total: Double
    @State private var perPerson: Bool
    @State private var typing = false
    @State private var digits = ""
    @FocusState private var focused: Bool

    init(props: PlanUI.Budget, send: @escaping (String, PlanAnswer) -> Void) {
        self.props = props; self.send = send
        _b = State(initialValue: props)
        _perPerson = State(initialValue: props.scope == "person")
        _total = State(initialValue: props.amount * (props.scope == "person" ? Double(max(1, props.travellers)) : 1))
    }

    var people: Double { Double(max(1, b.travellers)) }
    /// From the props' scope to whole-trip amounts.
    var factor: Double { b.scope == "person" ? people : 1 }
    /// From whole-trip amounts to the scope shown.
    func shown(_ v: Double) -> Double { perPerson ? v / people : v }
    var amount: Double { shown(total).rounded() }
    var low: Double { shown(b.min * factor) }
    var high: Double { shown(b.max * factor) }
    func money(_ v: Double) -> String { Fmt.wholeMoney(v, b.currency) }
    /// The currencies the switcher offers: only ones the rates can convert to.
    var currencies: [String] { props.currencies.filter { props.canConvert(to: $0) } }

    var line: String {
        perPerson ? String(localized: "Around \(money(amount)) per person") : String(localized: "Around \(money(amount))")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Budget for", selection: $perPerson.animation(Theme.spring)) {
                Text("Whole trip").tag(false)
                Text("Per person").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("budgetScope")

            amountView
            BudgetSlider(value: Binding(get: { min(high, max(low, shown(total))) }, set: { v in total = perPerson ? v * people : v }),
                         low: low, high: high, label: money(amount))
                .accessibilityIdentifier("budgetSlider")
            if !perPerson && b.travellers > 1 {
                Text("About \(money(total / people)) per person").font(.system(size: 13)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity)
            }
            if let l = b.levels {
                HStack(spacing: 8) {
                    level("Budget level", l.budget)
                    level("Comfortable", l.comfortable)
                    level("Premium", l.premium)
                }
            }
            // Only when the AI gave one: an estimate, never presented as a price.
            if let t = b.typical {
                let nights = String(localized: "\(b.nights) nights")
                let travellers = String(localized: "\(b.travellers) travellers")
                let span = money(shown(t.low * factor)) + " – " + money(shown(t.high * factor))
                Text("Typical for \(nights), \(travellers), flights included: \(span) (AI estimate)")
                    .font(.system(size: 13)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("budgetTypical")
            }
            Confirm(title: String(localized: "Use \(money(amount))"), disabled: typing && MoneyMask.value(digits) < 1) {
                if typing { commit() }
                send(line, .budget(amount: amount, perPerson: perPerson, currency: b.currency))
            }
            .padding(.top, 2)
            DontKnow(title: "Skip, suggest one") { send(String(localized: "I don't know"), .dontKnow("budget")) }
        }
        .onChange(of: focused) { _, on in if !on && typing { commit() } }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("budgetWidget")
    }

    /// The currency's symbol with a small chevron, right before the amount (Filipe's design, travel #121):
    /// a tap lists the currencies; picking another converts every amount with the rough rates.
    @ViewBuilder var currencyMenu: some View {
        let sign = Text(verbatim: symbol).font(.system(size: 32, weight: .semibold))
        if currencies.count > 1 {
            Menu {
                ForEach(currencies, id: \.self) { code in
                    Button {
                        withAnimation(Theme.spring) { switchTo(code) }
                    } label: {
                        if code == b.currency { Label(name(code), systemImage: "checkmark") } else { Text(verbatim: name(code)) }
                    }
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    sign
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold))
                }
                .foregroundStyle(Theme.blue)
                .contentShape(.rect)
            }
            .accessibilityLabel(Text("Currency"))
            .accessibilityValue(Text(verbatim: name(b.currency)))
            .accessibilityIdentifier("budgetCurrency")
        } else {
            sign.foregroundStyle(Theme.ink)
        }
    }

    /// "USD · US$ · US Dollar", in the app's language.
    func name(_ code: String) -> String {
        [code, Fmt.currencySymbol(code), Fmt.locale.localizedString(forCurrencyCode: code)].compactMap { $0 }
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: " · ")
    }

    func switchTo(_ code: String) {
        if typing { commit() }
        guard code != b.currency, let from = props.rates[b.currency], let to = props.rates[code] else { return }
        total = BudgetScale.nice(total * to / from)
        b = props.converted(to: code)
    }

    /// The big amount line: the currency picker, then the number, the same size on one baseline, centred.
    /// A tap on the number turns it into a field typed like money (digits fill from the right, cents shown).
    var amountView: some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                currencyMenu.fixedSize().layoutPriority(1)
                if typing {
                    // The field holds only the digits and is all but invisible; the amount drawn over it is the money mask
                    // ("7.800,00"). So Delete always takes off the last digit, never a separator the mask puts back.
                    Text(verbatim: MoneyMask.format(digits))
                        .font(.system(size: 32, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1).minimumScaleFactor(0.4)
                        .accessibilityIdentifier("budgetAmountTyped")
                        .overlay(alignment: .trailing) {
                            Rectangle().fill(Theme.blue).frame(width: 2, height: 30).offset(x: 4).opacity(focused ? 1 : 0)
                        }
                        .overlay {
                            TextField("0", text: $digits)
                                .keyboardType(.numberPad)
                                .focused($focused)
                                .onAppear { focused = true }
                                .onChange(of: digits) { _, d in
                                    let clean = MoneyMask.digits(d)
                                    if clean != d { digits = clean }
                                }
                                .opacity(0.02)
                                .accessibilityLabel(Text("Budget"))
                                .accessibilityIdentifier("budgetAmountField")
                        }
                    Button { commit() } label: {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 26)).foregroundStyle(Theme.blue)
                    }
                    .accessibilityLabel(Text("Done"))
                    .accessibilityIdentifier("budgetAmountDone")
                } else {
                    Button {
                        digits = MoneyMask.digits(for: amount)
                        typing = true
                        focused = true
                    } label: {
                        Text(verbatim: Fmt.wholeNumber(amount)).font(.system(size: 32, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.ink)
                            .contentTransition(.numericText())
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel(Text(verbatim: money(amount)))
                    .accessibilityHint(Text("Tap to type"))
                    .accessibilityIdentifier("budgetAmount")
                }
            }
            if !typing { Text("Tap to type").font(.system(size: 12)).foregroundStyle(Theme.muted) }
        }
        .frame(maxWidth: .infinity)
    }

    /// The currency's symbol, as every amount here writes it (R$, $ or US$, €).
    var symbol: String { Fmt.currencySymbol(b.currency) }

    /// The typed amount becomes the budget (any amount, also past the slider's ends).
    func commit() {
        let v = MoneyMask.value(digits).rounded()
        if v >= 1 { withAnimation(Theme.spring) { total = perPerson ? v * people : v } }
        typing = false
        focused = false
    }

    /// One of the three levels; tapping it jumps the slider there.
    func level(_ title: LocalizedStringKey, _ v: Double) -> some View {
        let whole = v * factor
        let on = abs(whole - total) < BudgetScale.step(for: whole) / 2
        return Button { withAnimation(Theme.spring) { total = whole } } label: {
            VStack(spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(verbatim: money(shown(whole))).font(.system(size: 12).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(on ? .white : Theme.ink)
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .background(on ? Theme.blue : .white.opacity(0.9), in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? .clear : Theme.line, lineWidth: 1))
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(on ? [.isSelected] : [])
    }
}

/// The budget's slider: a big thumb on a 44-point-tall track you can grab anywhere, on a log scale so small budgets
/// move in fine steps and big ones in coarse ones; every stop is a round number and gives a tick of haptics.
struct BudgetSlider: View {
    @Binding var value: Double
    var low: Double
    var high: Double
    var label: String
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let thumb: CGFloat = 30
            let width = max(1, geo.size.width - thumb)
            let t = BudgetScale.position(of: value, min: low, max: high)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.line).frame(height: 6).padding(.horizontal, thumb / 2)
                Capsule().fill(Theme.blue).frame(width: thumb / 2 + width * t, height: 6).padding(.leading, thumb / 2)
                Circle().fill(.white)
                    .frame(width: thumb, height: thumb)
                    .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                    .overlay(Circle().stroke(Theme.line, lineWidth: 0.5))
                    .scaleEffect(dragging ? 1.12 : 1)
                    .offset(x: width * t)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    dragging = true
                    let v = BudgetScale.value(at: (g.location.x - thumb / 2) / width, min: low, max: high)
                    if v != value { value = v }
                }
                .onEnded { _ in withAnimation(Theme.spring) { dragging = false } })
        }
        .frame(height: 44)
        .sensoryFeedback(.selection, trigger: value)
        .animation(Theme.spring, value: dragging)
        .accessibilityElement()
        .accessibilityLabel(Text("Budget"))
        .accessibilityValue(Text(verbatim: label))
        .accessibilityAdjustableAction { dir in
            let s = BudgetScale.step(for: value) * 4
            switch dir {
            case .increment: value = min(high, BudgetScale.nice(value + s))
            case .decrement: value = max(low, BudgetScale.nice(value - s))
            @unknown default: break
            }
        }
    }
}

/// Several months side by side (estimates): weather, crowds and prices, one suggested; a tap confirms that month.
struct CompareWidget: View {
    var props: PlanUI.Compare
    var send: (String, PlanAnswer) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: props.title.isEmpty ? String(localized: "How these months compare (estimates):") : props.title)
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("compareTitle")
            ForEach(props.rows) { r in
                Button { send(r.label, .month(r.value, nights: props.nights)) } label: { card(r) }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("compare-\(r.value)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("compareWidget")
    }

    func card(_ r: PlanUI.Compare.Row) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(verbatim: r.label).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                if r.suggested {
                    Label("Suggested", systemImage: "star.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Theme.orange, in: .capsule)
                        .accessibilityIdentifier("compareSuggested")
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            }
            fact("sun.max", r.weather)
            fact("person.3", r.crowds)
            fact("tag", r.price)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 18, padding: 14)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(r.suggested ? Theme.orange.opacity(0.7) : .clear, lineWidth: 1.5))
    }

    @ViewBuilder func fact(_ icon: String, _ text: String?) -> some View {
        if let text, !text.isEmpty {
            Label { Text(verbatim: text).foregroundStyle(Theme.ink) } icon: { Image(systemName: icon).foregroundStyle(Theme.blue).frame(width: 20) }
                .font(.system(size: 14))
                .multilineTextAlignment(.leading)
        }
    }
}

/// Trip vibe or interests: icon tiles, several at once, then Done; or let the AI choose (or inspire).
struct TilesWidget: View {
    var props: PlanUI.Tiles
    var send: (String, PlanAnswer?) -> Void
    @State private var picked: [String]

    init(props: PlanUI.Tiles, send: @escaping (String, PlanAnswer?) -> Void) {
        self.props = props; self.send = send
        _picked = State(initialValue: props.selected.filter { id in props.options.contains { $0.id == id } })
    }

    /// An SF Symbol for each tile the server knows; others get a sparkle.
    static func icon(_ id: String) -> String {
        switch id {
        case "sights": "binoculars.fill"
        case "food": "fork.knife"
        case "shopping": "bag.fill"
        case "theme_parks": "sparkles"
        case "nature": "leaf.fill"
        case "beaches", "beach": "beach.umbrella.fill"
        case "museums": "building.columns.fill"
        case "shows": "theatermasks.fill"
        case "nightlife": "moon.stars.fill"
        case "kids": "figure.and.child.holdinghands"
        case "city": "building.2.fill"
        case "mountains": "mountain.2.fill"
        case "food_culture": "takeoutbag.and.cup.and.straw.fill"
        case "snow": "snowflake"
        default: "star.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(props.options) { o in
                    let on = picked.contains(o.id)
                    Button { withAnimation(Theme.spring) { toggle(o.id) } } label: {
                        VStack(spacing: 6) {
                            Image(systemName: Self.icon(o.id)).font(.system(size: 22, weight: .semibold)).symbolRenderingMode(.hierarchical)
                                .frame(height: 26)
                            Text(verbatim: o.label).font(.system(size: 12.5, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(on ? .white : Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 78)
                        .padding(.horizontal, 4)
                        .background(on ? Theme.blue : .white.opacity(0.9), in: .rect(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(on ? .clear : Theme.line, lineWidth: 1))
                        .overlay(alignment: .topTrailing) {
                            if on { Image(systemName: "checkmark.circle.fill").font(.system(size: 14)).foregroundStyle(.white).padding(6) }
                        }
                    }
                    .buttonStyle(.press)
                    .accessibilityAddTraits(on ? [.isSelected] : [])
                    .accessibilityIdentifier("tile-\(o.id)")
                }
            }
            .sensoryFeedback(.selection, trigger: picked)
            Confirm(title: picked.isEmpty ? String(localized: "Done") : String(localized: "Done (\(picked.count))"), disabled: picked.isEmpty) {
                let labels = props.options.filter { picked.contains($0.id) }.map(\.label)
                send(labels.joined(separator: ", "), .tiles(props.topic, ids: props.options.map(\.id).filter { picked.contains($0) }))
            }
            HStack(spacing: 8) {
                if let c = props.choose, !c.isEmpty {
                    Button { send(c, nil) } label: { Text(verbatim: c).font(.system(size: 14, weight: .medium)).frame(maxWidth: .infinity) }
                        .accessibilityIdentifier("tilesChoose")
                }
                if let i = props.inspire, !i.isEmpty {
                    Button { send(i, nil) } label: {
                        Label { Text(verbatim: i) } icon: { Image(systemName: "wand.and.stars") }
                            .font(.system(size: 14, weight: .medium)).frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("tilesInspire")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tilesWidget")
    }

    func toggle(_ id: String) {
        if picked.contains(id) { picked.removeAll { $0 == id } }
        else if props.multi { picked.append(id) }
        else { picked = [id] }
    }
}

/// "Try again" after a draft that couldn't finish: sends the last message again.
struct TryAgainChip: View {
    var tap: () -> Void
    var body: some View {
        Button(action: tap) {
            Label("Try again", systemImage: "arrow.clockwise")
                .font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 6).padding(.vertical, 2)
        }
        .buttonStyle(.glassProminent)
        .accessibilityIdentifier("plannerTryAgain")
    }
}
