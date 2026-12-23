import SwiftUI
import UserNotifications
import TravelKit

// One flight's reminders (#110): when check-in opens, when to leave for the airport, and turning them off.
// Same words as the web's (web/src/trip/FlightReminders.tsx). The phone sets them itself, see FlightNotifications.

/// The way in: on the flight's page, and on Today when it's near.
struct FlightRemindersEntry: View {
    var item: Item
    var named = false
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "bell.badge.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40).background(Theme.orange, in: .rect(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Flight reminders").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                Group {
                    if named { Text(verbatim: "\(item.title) · \(Fmt.short(item.startDate))") } else { Text("Check-in and when to leave") }
                }
                .font(Theme.small).foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
        }
        .card(padding: 14)
        .contentShape(.rect)
    }
}

/// The refusals the server names, in the phone's language.
private func reminderWords(_ error: Error) -> String {
    switch (error as? APIError)?.reason {
    case "travel_time": String(localized: "Enter how long it takes to get to the airport, from 5 to 720 minutes.")
    case "airport_time": String(localized: "Choose from 30 minutes to 6 hours at the airport.")
    case "cancelled": String(localized: "This flight was cancelled, so it has no reminders.")
    case "no_time": String(localized: "Add the take-off time first.")
    case "departed": String(localized: "This flight's time has passed.")
    default: error.localizedDescription
    }
}

private func span(_ minutes: Int) -> String {
    let (h, m) = (minutes / 60, minutes % 60)
    if h == 0 { return String(localized: "\(m) min") }
    return m == 0 ? String(localized: "\(h) h") : "\(String(localized: "\(h) h")) \(String(localized: "\(m) min"))"
}

struct FlightRemindersView: View {
    enum Step: Hashable { case form, done, docs }

    var model: TripModel
    var item: Item
    /// Opens the flight's form, for one without a time.
    var edit: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var path: [Step] = []
    @State private var r: FlightReminders?
    @State private var busy = false
    @State private var error: String?
    /// Nil until iOS answered.
    @State private var allowed: UNAuthorizationStatus?

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let r { overview(r) }
                else if let error { ContentUnavailableView { Label("Flight reminders", systemImage: "bell") } description: { Text(verbatim: error) } }
                else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .navigationTitle("Flight reminders")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .form: if let r { RemindersForm(r: r, busy: busy, error: error, clear: { error = nil }) { d in save(d.body, then: d.checkin || d.leave ? [.done] : []) } }
                case .done: if let r { confirmed(r) }
                case .docs: DocsView().environment(model)
                }
            }
        }
        .tint(Theme.blue)
        .task {
            allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            guard r == nil else { return }
            do { r = try await model.service.flightReminders(item: item.id) } catch { self.error = reminderWords(error) }
        }
    }

    // MARK: Main

    @ViewBuilder private func overview(_ r: FlightReminders) -> some View {
        if let dep = r.takesOff, !r.cancelled, !r.departed {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        flightLine(r)
                        state(r).font(Theme.title).foregroundStyle(Theme.ink).accessibilityIdentifier("checkinState")
                        Text("Takes off \(when(r, dep))").font(Theme.small).foregroundStyle(Theme.muted)
                    }
                }
                Section {
                    if !r.checkedIn, let u = r.airline.url.flatMap(URL.init(string:)), let name = r.airline.name {
                        Button { openURL(u) } label: { Label("Check in with \(name)", systemImage: "safari") }.accessibilityIdentifier("airlineCheckin")
                    }
                    Button { checkedIn(!r.checkedIn) } label: {
                        if r.checkedIn { Label("I haven't checked in yet", systemImage: "arrow.uturn.backward") } else { Label("I've already checked in", systemImage: "checkmark") }
                    }
                    .disabled(busy)
                    .accessibilityIdentifier("checkedIn")
                    if r.checkedIn { pass }
                } footer: {
                    if !r.checkedIn, r.airline.url != nil { Text("Opens the airline's website. Check-in can open earlier on some routes and fares.") }
                }
                if let p = r.plan {
                    Section {
                        LabeledContent {
                            Text(verbatim: r.clock(p.leave)).fontWeight(.semibold).foregroundStyle(Theme.ink)
                        } label: {
                            Text("reminders.leaveBy")
                            if r.day(p.leave) != r.day(dep) { Text(verbatim: Fmt.weekdayDate(r.day(p.leave))) }
                        }
                        .accessibilityIdentifier("leaveBy")
                        LabeledContent { Text(verbatim: r.clock(p.there)) } label: {
                            if let c = r.from?.code, !c.isEmpty { Text("Reach \(c)") } else { Text("reminders.reachAirport") }
                        }
                        LabeledContent("Flight takes off") { Text(verbatim: r.clock(dep)) }
                    } header: { Text("Departure day") } footer: { Text("Times in \(r.city)") }
                }
                alerts(r)
                if r.set != nil, r.alerts.isEmpty { Section { Text("No reminders for this flight.").foregroundStyle(Theme.muted) } }
                if !r.alerts.isEmpty { Section { off } }
                failure
            }
            .bottomAction(on: .form) {
                Button { error = nil; path = [.form] } label: { if r.plan == nil { Text("Plan when to leave") } else { Text("Change when to leave") } }
                    .disabled(busy)
                    .accessibilityIdentifier("planLeave")
            }
        } else {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        flightLine(r)
                        Group {
                            if r.cancelled { Text("This flight was cancelled, so it has no reminders.") }
                            else if r.departed { Text("This flight's time has passed.") }
                            else { Text("Add the take-off time to get reminders for this flight.") }
                        }
                        .foregroundStyle(Theme.ink)
                    }
                }
                if !r.cancelled, !r.departed, let edit {
                    Section { Button { dismiss(); edit() } label: { Label("Edit the flight", systemImage: "pencil") } }
                }
            }
        }
    }

    private func flightLine(_ r: FlightReminders) -> some View {
        Text(verbatim: [r.flightNumber.flatMap { $0.isEmpty ? nil : $0 } ?? item.title, r.route, r.terminal.flatMap { $0.isEmpty ? nil : String(localized: "Terminal \($0)") }].compactMap { $0 }.joined(separator: " · "))
            .font(Theme.small).foregroundStyle(Theme.muted)
    }

    @ViewBuilder private func state(_ r: FlightReminders) -> some View {
        if r.checkedIn { Text("You've checked in") }
        else if r.checkinOpen { Text("Check-in is open") }
        else if let d = r.checkinOpens { Text("Check-in opens \(when(r, d))") }
        else if let n = r.airline.name, !n.isEmpty { Text("See with \(n) when check-in opens") }
        else { Text("See with the airline when check-in opens") }
    }

    private func when(_ r: FlightReminders, _ d: Date) -> String {
        switch r.when(d) {
        case .today(let t): String(localized: "today at \(t)")
        case .tomorrow(let t): String(localized: "tomorrow at \(t)")
        case .day(let day, let t): String(localized: "\(Fmt.short(day)) at \(t)")
        }
    }

    // MARK: Shared pieces

    /// The reminders themselves, and what to do when this iPhone can't show them.
    @ViewBuilder private func alerts(_ r: FlightReminders) -> some View {
        if !r.alerts.isEmpty {
            if !model.service.isDemo, let allowed, ![.authorized, .provisional, .ephemeral].contains(allowed) {
                Section {
                    if allowed == .denied {
                        Button("Open iPhone Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }
                    } else {
                        Button("Turn on notifications") { turnOn() }.accessibilityIdentifier("remindersTurnOn")
                    }
                } footer: { Text("Notifications are off on this iPhone, so these reminders can't show here.").foregroundStyle(Theme.orange) }
            }
            Section {
                ForEach(r.alerts) { a in
                    LabeledContent { Text(verbatim: r.clock(a.date)) } label: {
                        if a.kind == "checkin" { Text("reminders.checkin") } else { Text("Leave for the airport") }
                        Text(verbatim: Fmt.weekdayDate(r.day(a.date)))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("alert-\(a.kind)")
                }
            } header: {
                if r.set == nil { Text("From your notification settings") } else { Text("Your reminders") }
            } footer: {
                if r.set == nil { Text("Plan when to leave to set your own times for this flight.") } else { Text("Times in \(r.city)") }
            }
        }
    }

    private var pass: some View {
        Button { path.append(.docs) } label: { Label("Open boarding pass", systemImage: "wallet.pass") }.accessibilityIdentifier("remindersPass")
    }

    private var off: some View {
        Button { save(["checkin": false, "leave": false], then: []) } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Turn off reminders")
                    Text("Only for this flight, only for you").font(Theme.small).foregroundStyle(Theme.muted)
                }
            } icon: { Image(systemName: "bell.slash") }
        }
        .disabled(busy)
        .accessibilityIdentifier("remindersOff")
    }

    @ViewBuilder private var failure: some View {
        if let error { Section { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) } }
    }

    // MARK: Set

    private func confirmed(_ r: FlightReminders) -> some View {
        Form {
            Section {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(r.alerts.count) reminders scheduled").font(Theme.title).foregroundStyle(Theme.ink)
                        flightLine(r)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("remindersSet")
            }
            alerts(r)
            Section {
                Button { path.append(.form) } label: { Label("Change travel time", systemImage: "pencil") }
                pass
                if !r.alerts.isEmpty { off }
            }
            failure
        }
        .bottomAction(on: .form) { Button { dismiss() } label: { Text("Done") }.accessibilityIdentifier("remindersDone") }
        .navigationTitle("Flight reminders set")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .sensoryFeedback(.success, trigger: r.alerts)
    }

    // MARK: Doing

    private func save(_ body: [String: JSON], then next: [Step]) { run({ try await model.service.saveFlightReminders(item: item.id, body) }) { path = next } }
    private func checkedIn(_ done: Bool) { run { try await model.service.flightCheckedIn(item: item.id, done) } }

    /// The phone's own reminders follow what was saved.
    private func run(_ work: @escaping () async throws -> FlightReminders, then: @escaping () -> Void = {}) {
        guard !busy else { return }
        busy = true; error = nil
        Task {
            do {
                let new = try await work()
                withAnimation(Theme.spring) { r = new }
                then()
                await FlightNotifications.sync(model.service)
            } catch { withAnimation { self.error = reminderWords(error) } }
            busy = false
        }
    }

    private func turnOn() {
        Task {
            await PushCenter.shared.turnOn()
            allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            await FlightNotifications.sync(model.service)
        }
    }
}

// MARK: - The form

/// Travel time and time at the airport, with the sum shown as it changes.
private struct RemindersForm: View {
    var r: FlightReminders
    var busy: Bool
    var error: String?
    var clear: () -> Void
    var save: (ReminderDraft) -> Void
    @State private var d: ReminderDraft
    @State private var asked = false
    @State private var choosingMaps = false
    @FocusState private var typing: Bool

    init(r: FlightReminders, busy: Bool, error: String?, clear: @escaping () -> Void, save: @escaping (ReminderDraft) -> Void) {
        self.r = r; self.busy = busy; self.error = error; self.clear = clear; self.save = save
        _d = State(initialValue: ReminderDraft(r))
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Travel time, in minutes").font(Theme.small).foregroundStyle(Theme.muted)
                    TextField(text: $d.travel, prompt: Text(verbatim: "50")) { Text("Travel time, in minutes") }.keyboardType(.numberPad).focused($typing).accessibilityIdentifier("travelMin")
                }
                Picker("Time at the airport", selection: $d.buffer) { ForEach(d.choices, id: \.self) { Text(verbatim: span($0)).tag($0) } }.accessibilityIdentifier("bufferMin")
                Button { typing = false; choosingMaps = true } label: { Label("View route", systemImage: "arrow.triangle.turn.up.right.diamond") }
                    .mapsChooser(r.airportSearch, isPresented: $choosingMaps) { MapsOpener.directions(to: [MapStop(name: r.airportSearch, lat: nil, lng: nil, address: r.airportSearch)], in: $0) }
            } footer: { Text("Type how long it takes. We don't follow traffic, so check the route again before you leave.") }
            if let dep = r.takesOff, let total = d.total, let leave = d.leaves(dep) {
                Section {
                    Text("\(r.clock(dep)) minus \(span(total)): leave by \(r.clock(leave))").font(Theme.title).foregroundStyle(Theme.ink).accessibilityIdentifier("remindersSum")
                    if r.day(leave) != r.day(dep) { Text(verbatim: Fmt.weekdayDate(r.day(leave))).font(Theme.small).foregroundStyle(Theme.muted) }
                } footer: { Text("Times in \(r.city)") }
            }
            if asked, d.wrong { Section { Text("Enter how long it takes to get to the airport, from 5 to 720 minutes.").font(Theme.small).foregroundStyle(Theme.red).accessibilityIdentifier("travelWrong") } }
            Section {
                Toggle(isOn: $d.checkin) {
                    Text("Check-in opens")
                    if let h = r.airline.opens { Text("\(Int(h)) h before take-off") } else { Text("24 h before, to look at the airline's website") }
                }
                .accessibilityIdentifier("onCheckin")
                Toggle(isOn: $d.leave) {
                    Text("Time to leave")
                    Text("From your travel time and time at the airport")
                }
                .accessibilityIdentifier("onLeave")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("The check-in reminder avoids the night (21:00 to 08:00). The one to leave comes on time, day or night.")
                    Text("Only you see and get these reminders. If the flight's time changes here, they move with it.")
                }
            }
            if let error { Section { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red) } }
        }
        .tint(Theme.blue)
        .onChange(of: d) { clear() }
        .bottomAction(on: .form) {
            Button {
                typing = false
                withAnimation { asked = true }
                if !d.wrong { save(d) }
            } label: { if d.checkin && d.leave { Text("Save both reminders") } else { Text("Save") } }
                .disabled(busy)
                .accessibilityIdentifier("saveReminders")
        }
        .navigationTitle("Plan when to leave")
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDone()
    }
}
