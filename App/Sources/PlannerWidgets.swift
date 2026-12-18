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

/// W6: who's coming. Adults, kids and babies, and the age of each kid (the AI picks places for their ages).
struct WhoWidget: View {
    var props: PlanUI.Who
    var send: (String, PlanAnswer) -> Void
    @State private var adults: Int
    @State private var kids: Int
    @State private var babies: Int
    @State private var ages: [Int]

    init(props: PlanUI.Who, send: @escaping (String, PlanAnswer) -> Void) {
        self.props = props; self.send = send
        _adults = State(initialValue: min(20, max(1, props.adults)))
        _kids = State(initialValue: min(10, max(0, props.kids)))
        _babies = State(initialValue: min(10, max(0, props.babies)))
        _ages = State(initialValue: (0..<min(10, max(0, props.kids))).map { i in props.ages.indices.contains(i) ? min(17, max(2, props.ages[i])) : 8 })
    }

    /// "2 adults · 2 kids (4, 9) · 1 baby"
    var line: String {
        var parts = [String(localized: "\(adults) adults")]
        if kids > 0 { parts.append(String(localized: "\(kids) kids") + " (" + ages.prefix(kids).map(String.init).joined(separator: ", ") + ")") }
        if babies > 0 { parts.append(String(localized: "\(babies) babies")) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            row("Adults", "18 or older", value: $adults, in: 1...20, id: "whoAdults")
            Divider()
            row("Kids", "2 to 17", value: $kids, in: 0...10, id: "whoKids")
            ForEach(0..<kids, id: \.self) { i in
                HStack {
                    Text("Age of kid \(i + 1)").font(.system(size: 14)).foregroundStyle(Theme.muted)
                    Spacer()
                    Picker("Age of kid \(i + 1)", selection: age(i)) {
                        ForEach(2...17, id: \.self) { a in Text(verbatim: "\(a)").tag(a) }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("whoAge-\(i + 1)")
                }
                .padding(.leading, 12)
            }
            Divider()
            row("Babies", "Under 2", value: $babies, in: 0...10, id: "whoBabies")
            Confirm(title: line) { send(line, .who(adults: adults, kids: kids, babies: babies, ages: Array(ages.prefix(kids)))) }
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

    func row(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, value: Binding<Int>, in range: ClosedRange<Int>, id: String) -> some View {
        Stepper(value: value, in: range) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(detail).font(.system(size: 12.5)).foregroundStyle(Theme.muted)
                }
                Spacer()
                Text(verbatim: "\(value.wrappedValue)").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.ink)
                    .contentTransition(.numericText())
            }
        }
        .accessibilityIdentifier(id)
    }
}

/// W3: when. Exact dates, a month from the next twelve, or flexible; and how many nights.
struct WhenWidget: View {
    enum Mode: String, CaseIterable { case dates, month, flexible }
    var props: PlanUI.When
    var send: (String, PlanAnswer) -> Void
    @State private var mode: Mode
    @State private var month: String?
    @State private var nights: Int
    @State private var start: Date
    @State private var end: Date

    init(props: PlanUI.When, send: @escaping (String, PlanAnswer) -> Void) {
        self.props = props; self.send = send
        _mode = State(initialValue: Mode(rawValue: props.mode) ?? .month)
        _month = State(initialValue: props.month)
        _nights = State(initialValue: props.nights)
        // Exact dates start in the chosen month (or the first one offered), as long as the chosen nights.
        let first = Fmt.date(String((props.month ?? props.months.first?.value ?? "").prefix(7)) + "-01")
            ?? Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date()
        _start = State(initialValue: first)
        _end = State(initialValue: Calendar.current.date(byAdding: .day, value: props.nights, to: first) ?? first)
    }

    var line: String {
        let n = String(localized: "\(nights) nights")
        switch mode {
        case .month: return [Fmt.monthYear(month), n].filter { !$0.isEmpty }.joined(separator: " · ")
        case .flexible: return String(localized: "Flexible") + " · " + n
        case .dates: return Fmt.range(Fmt.ymd(start), Fmt.ymd(end))
        }
    }

    var answer: PlanAnswer {
        switch mode {
        case .month: .month(month ?? "", nights: nights)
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
                DatePicker("Leave", selection: $start, in: Date()..., displayedComponents: .date)
                DatePicker("Return", selection: $end, in: start..., displayedComponents: .date)
            case .month:
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(props.months, id: \.value) { m in
                        let on = month == m.value
                        Button { withAnimation(Theme.spring) { month = m.value } } label: {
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
            case .flexible:
                Text("Any time works. The AI suggests a good season.").font(.system(size: 14)).foregroundStyle(Theme.muted)
            }

            if mode != .dates {
                Stepper(value: $nights, in: props.min...props.max) {
                    HStack {
                        Text("Length").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                        Spacer()
                        Text("\(nights) nights").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).contentTransition(.numericText())
                    }
                }
                .accessibilityIdentifier("whenNights")
            }
            Confirm(title: line, disabled: mode == .month && month == nil) { send(line, answer) }
            DontKnow { send(String(localized: "I don't know"), .dontKnow("when")) }
        }
        .onChange(of: start) { _, s in if end < s { end = Calendar.current.date(byAdding: .day, value: nights, to: s) ?? s } }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("whenWidget")
    }
}

/// W4: the budget, for the whole trip or per person, with three levels and what such a trip usually costs.
/// Amounts are kept for the whole trip and shown in the chosen scope.
struct BudgetWidget: View {
    var props: PlanUI.Budget
    var send: (String, PlanAnswer) -> Void
    @State private var total: Double
    @State private var perPerson: Bool

    init(props: PlanUI.Budget, send: @escaping (String, PlanAnswer) -> Void) {
        self.props = props; self.send = send
        _perPerson = State(initialValue: props.scope == "person")
        _total = State(initialValue: props.amount * (props.scope == "person" ? Double(max(1, props.travellers)) : 1))
    }

    var people: Double { Double(max(1, props.travellers)) }
    /// From the props' scope to whole-trip amounts.
    var factor: Double { props.scope == "person" ? people : 1 }
    /// From whole-trip amounts to the scope shown.
    func shown(_ v: Double) -> Double { perPerson ? v / people : v }
    var amount: Double { shown(total).rounded() }
    var range: ClosedRange<Double> { shown(props.min * factor)...shown(props.max * factor) }
    var step: Double {
        if perPerson == (props.scope == "person") { return props.step }
        return perPerson ? max(1, (props.step / people).rounded()) : props.step * people
    }
    func money(_ v: Double) -> String { Fmt.wholeMoney(v, props.currency) }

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

            Text(verbatim: money(amount)).font(.system(size: 32, weight: .semibold)).foregroundStyle(Theme.ink)
                .contentTransition(.numericText())
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("budgetAmount")
            Slider(value: Binding(get: { min(range.upperBound, max(range.lowerBound, shown(total))) },
                                  set: { v in total = perPerson ? v * people : v }),
                   in: range, step: step)
                .accessibilityIdentifier("budgetSlider")
            if !perPerson && props.travellers > 1 {
                Text("About \(money(total / people)) per person").font(.system(size: 13)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity)
            }
            if let l = props.levels {
                HStack(spacing: 8) {
                    level("Budget level", l.budget)
                    level("Comfortable", l.comfortable)
                    level("Premium", l.premium)
                }
            }
            // Only when the AI gave one: an estimate, never presented as a price.
            if let t = props.typical {
                let nights = String(localized: "\(props.nights) nights")
                let travellers = String(localized: "\(props.travellers) travellers")
                let span = money(shown(t.low * factor)) + " – " + money(shown(t.high * factor))
                Text("Typical for \(nights), \(travellers), flights included: \(span) (AI estimate)")
                    .font(.system(size: 13)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("budgetTypical")
            }
            Confirm(title: String(localized: "Use \(money(amount))")) { send(line, .budget(amount: amount, perPerson: perPerson)) }
                .padding(.top, 2)
            DontKnow(title: "Skip, suggest one") { send(String(localized: "I don't know"), .dontKnow("budget")) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("budgetWidget")
    }

    /// One of the three levels; tapping it jumps the slider there.
    func level(_ title: LocalizedStringKey, _ v: Double) -> some View {
        let whole = v * factor
        let on = abs(whole - total) < max(1, props.step * factor) / 2
        return Button { withAnimation(Theme.spring) { total = whole } } label: {
            VStack(spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(verbatim: money(shown(whole))).font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.7)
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
