import SwiftUI
import TravelKit

// Holidays and closed venues on planned days (#106): what may be closed, how we know, and another day for a plan that
// isn't booked. Same words as the web's (web/src/trip/Closures.tsx). Nothing moves until someone presses "Move this plan";
// a booking never does.

private let holidayColor = Color(hex: 0x5E5CE6)

/// "Fri 23 Apr · 10:00–12:00"
private func at(_ p: PlanTime) -> String {
    let clock = p.from.map { a in p.to.map { "\(Fmt.time(a))–\(Fmt.time($0))" } ?? Fmt.time(a) }
    return [Fmt.weekdayDate(p.date), clock].compactMap { $0 }.joined(separator: " · ")
}
private func openHours(_ h: [[String]]?) -> String? {
    guard let h, !h.isEmpty else { return nil }
    return String(localized: "Open \(h.filter { $0.count == 2 }.map { "\(Fmt.time($0[0]))–\(Fmt.time($0[1]))" }.joined(separator: ", ")) that day")
}
/// A short date may end in a point ("23. Dez."): not two at the end of a sentence.
private func tidy(_ s: String) -> String { s.replacingOccurrences(of: #"\.\.(?=\s|$)"#, with: ".", options: .regularExpression) }

private extension ClosureWarning {
    var says: String {
        let day = Fmt.weekdayDate(date)
        return switch reason {
        case "closed": String(localized: "Closed on \(day)")
        case "hours": String(localized: "Not open at that time on \(day)")
        default: String(localized: "Check the hours for \(day)")
        }
    }
    var color: Color { maybe ? Theme.orange : Theme.red }
}

/// On the trip's first page: plans to check, or the holidays of the trip.
struct ClosuresNow: View {
    var closures: Closures
    var body: some View {
        let todo = closures.open
        HStack(spacing: 14) {
            Image(systemName: todo.isEmpty ? "party.popper.fill" : "calendar.badge.exclamationmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40).background(todo.isEmpty ? holidayColor : (todo.first { !$0.maybe } ?? todo[0]).color, in: .rect(cornerRadius: 12)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Group {
                    if todo.count > 1 { Text("\(todo.count) plans to check") } else if let w = todo.first { Text(verbatim: w.title) } else { Text("Holidays and closures") }
                }
                .font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                Group {
                    if todo.count > 1 { Text(verbatim: todo.map(\.title).joined(separator: ", ")) } else if let w = todo.first { Text(verbatim: w.says) } else { Text("No known conflicts") }
                }
                .font(Theme.small).foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .card(radius: Theme.rLg, padding: 12)
        .contentShape(.rect)
    }
}

struct ClosuresView: View {
    enum Step: Hashable {
        case warning(ClosureWarning)
        case preview(ClosureWarning, PlanTime)
        case clash(ClosureWarning, PlanTime, ClosureMoved)
        case moved(ClosureWarning, PlanTime, ClosureMove?)
    }

    var model: TripModel
    /// Closes this and opens the plan on this day.
    var openDay: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var path: [Step]
    @State private var busy = false
    @State private var error: String?

    init(model: TripModel, openDay: @escaping (String) -> Void) {
        self.model = model; self.openDay = openDay
        // Only one plan to check: it opens on it.
        let todo = model.closures?.open ?? []
        _path = State(initialValue: todo.count == 1 ? [.warning(todo[0])] : [])
    }

    private var v: Closures { model.closures ?? Closures(state: "ok") }

    var body: some View {
        NavigationStack(path: $path) {
            home
                .toolbar { close }
                .navigationDestination(for: Step.self) { step in
                    Group {
                        switch step {
                        case .warning(let w): warning(w)
                        case .preview(let w, let to): ClosurePreview(model: model, closures: v, warning: w, to: to, busy: busy, error: error, clear: { error = nil }) { move(w, $0) }
                        case .clash(let w, let to, let no): clash(w, to, no)
                        case .moved(let w, let to, let undo): moved(w, to, undo)
                        }
                    }
                    .toolbar { close }
                }
        }
        .tint(Theme.blue)
        .onChange(of: path) { error = nil }
    }

    private var close: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close").accessibilityIdentifier("closeClosures") }
    }

    // MARK: The trip

    private var home: some View {
        Form {
            if v.open.isEmpty {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("No known conflicts").font(Theme.title).foregroundStyle(Theme.ink)
                            Text("There's nothing to change.").font(Theme.small).foregroundStyle(Theme.muted)
                        }
                    }
                    .accessibilityElement(children: .combine).accessibilityIdentifier("closuresClear")
                }
            } else {
                Section { ForEach(v.open) { row($0) } } header: { Text("\(v.open.count) plans to check") }
            }
            if v.checking == true { Section { note("We're still checking. Come back in a moment.", "hourglass", Theme.muted) } }
            else if let n = v.unknownDays, n > 0 { Section { note("We couldn't check the holidays of \(n) days.", "exclamationmark.triangle.fill", Theme.orange) } }
            if let no = v.noList, !no.isEmpty {
                Section { note("We have no holiday list for \(no.map { Fmt.locale.localizedString(forRegionCode: $0) ?? $0 }.joined(separator: ", ")).", "exclamationmark.triangle.fill", Theme.orange) }
            }
            if let days = v.holidays, !days.isEmpty {
                Section("Public holidays during the trip") {
                    ForEach(days) { h in LabeledContent { Text(verbatim: Fmt.weekdayDate(h.date)) } label: { Text(verbatim: h.name).foregroundStyle(Theme.ink) } }
                }
            }
            if !v.hidden.isEmpty { Section("Hidden by you") { ForEach(v.hidden) { row($0) } } }
            Section {} footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("We look at national and regional holidays and at opening hours on OpenStreetMap. City holidays, parades and road closures aren't in these lists.")
                    if let d = v.checkedAt { Text(verbatim: tidy(String(localized: "Checked \(Fmt.weekdayDate(d))."))) }
                }
            }
        }
        .navigationTitle("Holidays and closures")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func note(_ words: LocalizedStringKey, _ icon: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).foregroundStyle(color).accessibilityHidden(true)
            Text(words).font(Theme.small).foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ w: ClosureWarning) -> some View {
        NavigationLink(value: Step.warning(w)) {
            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.exclamationmark").foregroundStyle(w.dismissed ? Theme.muted : w.color).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: w.title).foregroundStyle(Theme.ink)
                    Text(verbatim: w.says).font(Theme.small).foregroundStyle(Theme.muted)
                }
            }
        }
        .accessibilityIdentifier("closure-\(w.itemId)")
    }

    // MARK: One plan

    private func warning(_ w: ClosureWarning) -> some View {
        let can = model.canEdit && !w.booked, best = can ? w.suggestions.first : nil
        let more = [w.holiday, w.reason == "hours" ? openHours(w.hours) : nil, w.maybe ? String(localized: "It may be closed or have other hours.") : nil].compactMap { $0 }
        let checked = Fmt.weekdayDate(w.checkedAt)
        return Form {
            Section {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(w.color).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: w.says).font(Theme.title).foregroundStyle(Theme.ink)
                        if !more.isEmpty { Text(verbatim: more.joined(separator: " · ")).font(Theme.small).foregroundStyle(Theme.muted) }
                    }
                }
                .accessibilityElement(children: .combine).accessibilityIdentifier("closureReason")
                if let u = w.website.flatMap(URL.init(string:)) {
                    Button { openURL(u) } label: { Label("Open the website", systemImage: "safari") }.accessibilityIdentifier("closureSite")
                }
            } footer: {
                Text(verbatim: tidy(w.maybe ? String(localized: "From the public holiday list, checked \(checked). We don't know this place's holiday hours.") : String(localized: "Opening hours from OpenStreetMap, checked \(checked). Confirm with the venue.")))
            }
            Section {
                time("Now", w.time)
                if let best { time("Suggested", best, strong: true).accessibilityIdentifier("closureBest") }
            } footer: {
                if w.booked { Text("This is booked, so it stays where it is. Ask the venue whether it will be open.") }
                else if can, best == nil { Text("There's no free time on the trip's other days.") }
            }
            Section {
                Button { hide(w) } label: {
                    if w.dismissed { Label("Show this warning again", systemImage: "eye") } else { Label("Hide this warning", systemImage: "eye.slash") }
                }
                .disabled(busy).accessibilityIdentifier("closureHide")
            }
            failure
        }
        .bottomAction(on: .form) {
            if let best { Button { path.append(.preview(w, best)) } label: { Text("Preview \(Fmt.weekdayDate(best.date))") }.accessibilityIdentifier("closurePreview") }
            else { Button { dismiss() } label: { Text("Done") }.accessibilityIdentifier("closureDone") }
        }
        .navigationTitle(Text(verbatim: w.title))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func time(_ label: LocalizedStringKey, _ p: PlanTime, strong: Bool = false) -> some View {
        LabeledContent { Text(verbatim: at(p)).fontWeight(strong ? .semibold : .regular).foregroundStyle(strong ? Theme.ink : Theme.muted) } label: { Text(label) }
            .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var failure: some View {
        if let error { Section { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) } }
    }

    // MARK: It doesn't fit

    private func clash(_ w: ClosureWarning, _ to: PlanTime, _ no: ClosureMoved) -> some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    why(to, no).font(Theme.title).foregroundStyle(Theme.ink)
                    Text("Nothing was moved.").font(Theme.small).foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine).accessibilityIdentifier("closureClash")
            } header: { Text(verbatim: at(to)) }
            Section {
                ForEach(no.options ?? [], id: \.self) { o in
                    Button { path.append(.preview(w, o)) } label: {
                        Label { if let t = o.from { Text("Try \(Fmt.weekdayDate(o.date)) at \(Fmt.time(t))") } else { Text("Try \(Fmt.weekdayDate(o.date))") } } icon: { Image(systemName: "calendar") }
                    }
                    .accessibilityIdentifier("closureTry")
                }
                Button { dismiss() } label: { Label("Keep the original plan", systemImage: "xmark") }.accessibilityIdentifier("closureKeep")
            }
        }
        // Back to the day and time just tried, still filled in.
        .bottomAction(on: .form) { Button { path.removeLast() } label: { Text("Choose another day") }.accessibilityIdentifier("closureOther") }
        .navigationTitle(no.reason == "clash" ? Text("That time is taken") : no.reason == "closed" ? Text("Closed that day too") : Text("Not open at that time"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func why(_ to: PlanTime, _ no: ClosureMoved) -> Text {
        if let c = no.clash {
            let t = Fmt.time(c.from ?? "")
            return c.booked ? Text("\(c.title) is booked for \(t).") : Text("\(c.title) starts at \(t).")
        }
        return Text(verbatim: openHours(no.hours) ?? tidy(String(localized: "It's closed on \(Fmt.weekdayDate(to.date)).")))
    }

    // MARK: Moved

    private func moved(_ w: ClosureWarning, _ to: PlanTime, _ undo: ClosureMove?) -> some View {
        Form {
            Section {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: w.title).font(Theme.title).foregroundStyle(Theme.ink)
                        Text(verbatim: at(to)).font(Theme.small).foregroundStyle(Theme.muted)
                    }
                }
                .accessibilityElement(children: .combine).accessibilityIdentifier("closureMoved")
            }
            ClosureDay(items: model.full?.items ?? [], warning: w, to: to)
            if let undo {
                Section { Button { back(undo) } label: { Label("Undo this move", systemImage: "arrow.uturn.backward") }.disabled(busy).accessibilityIdentifier("closureUndo") }
            }
            failure
        }
        .bottomAction(on: .form) { Button { dismiss(); openDay(to.date) } label: { Text("View this day") }.disabled(busy).accessibilityIdentifier("closureDay") }
        .navigationTitle("Plan moved")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .sensoryFeedback(.success, trigger: to)
    }

    // MARK: Doing

    private func act(_ work: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true; error = nil
        Task {
            do { try await work() } catch {
                let code = (error as? APIError)?.reason
                if code == "changed" { await refresh() }
                withAnimation { self.error = words(error, code) }
            }
            busy = false
        }
    }

    private func words(_ e: any Error, _ code: String?) -> String {
        switch code {
        case "changed": String(localized: "Someone changed this plan meanwhile. Look at it again.")
        case "booking_fixed": String(localized: "This plan is booked, so it keeps its time.")
        case "ends_before": String(localized: "It ends before it starts.")
        case "outside": String(localized: "Choose a day of the trip that's still to come.")
        default: e.localizedDescription
        }
    }

    private func refresh() async { await model.load(); await model.loadClosures() }

    private func hide(_ w: ClosureWarning) {
        act { try await model.service.hideClosure(trip: model.id, w, !w.dismissed); await model.loadClosures(); path = [] }
    }

    private func move(_ w: ClosureWarning, _ to: PlanTime) {
        act {
            let r = try await model.service.moveForClosure(trip: model.id, ClosureMove(itemId: w.itemId, to: to, was: w.time), undo: false)
            guard r.moved else { path.append(.clash(w, to, r)); return }
            await refresh()
            path = [.moved(w, to, r.undo)]
        }
    }

    private func back(_ m: ClosureMove) {
        act { _ = try await model.service.moveForClosure(trip: model.id, m, undo: true); await refresh(); path = [] }
    }
}

// MARK: - Another day

/// The day as it will look, before anything moves.
private struct ClosurePreview: View {
    var model: TripModel
    var closures: Closures
    var warning: ClosureWarning
    var busy: Bool
    var error: String?
    var clear: () -> Void
    var move: (PlanTime) -> Void
    @State private var day: String
    @State private var timed: Bool
    @State private var from: Date
    @State private var to: Date
    private let ends: Bool

    init(model: TripModel, closures: Closures, warning: ClosureWarning, to p: PlanTime, busy: Bool, error: String?, clear: @escaping () -> Void, move: @escaping (PlanTime) -> Void) {
        self.model = model; self.closures = closures; self.warning = warning; self.busy = busy; self.error = error; self.clear = clear; self.move = move
        ends = p.to != nil
        _day = State(initialValue: p.date)
        _timed = State(initialValue: p.from != nil)
        _from = State(initialValue: Self.date(p.from ?? "10:00"))
        _to = State(initialValue: Self.date(p.to ?? "11:00"))
    }

    // The clock on the wall, whatever the phone's time zone or calendar: only the hour and minute are used.
    private static func date(_ hhmm: String) -> Date {
        let p = hhmm.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 10, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
    }
    private static func hhmm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    private var plan: PlanTime { PlanTime(date: day, from: timed ? Self.hhmm(from) : nil, to: timed && ends ? Self.hhmm(to) : nil) }
    private var good: Bool { plan.to == nil || plan.to! > plan.from! }

    var body: some View {
        let trip = model.full?.trip
        Form {
            Section {
                Picker("Day", selection: $day) {
                    ForEach(closures.days(start: trip?.startDate, end: trip?.endDate), id: \.self) { d in
                        Text(verbatim: [Fmt.weekdayDate(d), closures.holidays?.first { $0.date == d }?.name].compactMap { $0 }.joined(separator: " · ")).tag(d)
                    }
                }
                .accessibilityIdentifier("closureDate")
                if warning.from == nil { Toggle("Set a time", isOn: $timed.animation()) }
                if timed {
                    DatePicker("Starts", selection: $from, displayedComponents: .hourAndMinute).accessibilityIdentifier("closureFrom")
                    if ends { DatePicker("Ends", selection: $to, displayedComponents: .hourAndMinute).accessibilityIdentifier("closureTo") }
                }
            } header: { Text(verbatim: warning.title) } footer: {
                if !good { Text("It ends before it starts.").foregroundStyle(Theme.red) }
            }
            ClosureDay(items: model.full?.items ?? [], warning: warning, to: plan)
            if let error { Section { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) } }
        }
        // The end moves along, so the plan takes as long as it did.
        .onChange(of: from) { old, new in
            clear()
            let end = PlanTime(date: day, from: Self.hhmm(old), to: Self.hhmm(to))
            if ends, end.to! > end.from!, let t = end.starting(Self.hhmm(new)).to { to = Self.date(t) }
        }
        .onChange(of: day) { clear() }
        .bottomAction(on: .form) {
            Button { move(plan) } label: { Text("Move this plan") }.disabled(busy || !good).accessibilityIdentifier("closureMove")
        }
        .navigationTitle("Preview \(Fmt.weekdayDate(day))")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A day's plans in order, the moved one among them.
private struct ClosureDay: View {
    var items: [Item]
    var warning: ClosureWarning
    var to: PlanTime

    private struct Row: Identifiable { var id: Int; var title: String; var from: String?; var booked: Bool; var mine: Bool }
    private var rows: [Row] {
        let others = items.filter { $0.id != warning.itemId && $0.startDate == to.date && $0.status != .cancelled && $0.kind != .note }
            .map { Row(id: $0.id, title: $0.title, from: $0.startTime, booked: $0.status == .booked || $0.confirmation?.isEmpty == false, mine: false) }
        return (others + [Row(id: warning.itemId, title: warning.title, from: to.from, booked: false, mine: true)]).sorted { ($0.from ?? "99") < ($1.from ?? "99") }
    }

    var body: some View {
        Section {
            ForEach(rows) { r in
                LabeledContent {
                    if let t = r.from { Text(verbatim: Fmt.time(t)) } else { Text("No time") }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: r.title).fontWeight(r.mine ? .semibold : .regular).foregroundStyle(Theme.ink)
                        if r.booked { Text("Booked").font(Theme.small).foregroundStyle(Theme.muted) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        } header: { Text(verbatim: Fmt.weekdayDate(to.date)) } footer: { Text("No booking will change.") }
    }
}
