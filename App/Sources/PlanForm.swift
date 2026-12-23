import SwiftUI
import TravelKit

/// Add or edit a plan (flight, stay, car, activity…). Times are local to the place.
struct PlanForm: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var item: Item?
    var defaultDate: String?
    /// For a new plan: the type the screen it was opened from is showing.
    var defaultKind: ItemKind? = nil
    /// Called with a newly added plan, so the screen underneath can show it.
    var added: (Item) -> Void = { _ in }

    @State private var kind: ItemKind = .activity
    @State private var status: ItemStatus = .planned
    @State private var title = ""
    @State private var start = Date()
    @State private var hasTime = false
    @State private var hasEnd = false
    @State private var end = Date()
    @State private var location = ""
    @State private var address = ""
    @State private var confirmation = ""
    @State private var price = ""
    @State private var currency = Fmt.currency
    @State private var notes = ""
    @State private var busy = false

    static let hm: DateFormatter = { let f = DateFormatter(); f.timeZone = Fmt.tz; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm"; return f }()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $kind) { ForEach(ItemKind.allCases.filter { $0 != .note || kind == .note }, id: \.self) { Label($0.label, systemImage: $0.symbol).tag($0) } }
                    TextField("Title", text: $title).accessibilityIdentifier("planTitle")
                    Picker("Status", selection: $status) { ForEach(ItemStatus.allCases, id: \.self) { Text($0.label).tag($0) } }
                }
                Section("Booking") {
                    HStack {
                        TextField("Price", text: $price).keyboardType(.decimalPad).accessibilityIdentifier("planPrice")
                        CurrencyPicker(selection: $currency)
                    }
                    if badPrice { Text("Enter an amount like 1850.50 or 1,850.50.").font(.footnote).foregroundStyle(Theme.red).accessibilityIdentifier("priceInvalid") }
                    TextField("Confirmation code", text: $confirmation).textInputAutocapitalization(.characters).autocorrectionDisabled()
                }
                Section("When") {
                    // QA F-70: a new id after each pick closes the calendar popover.
                    DatePicker("Date", selection: $start, displayedComponents: .date).id("date-\(Fmt.ymd(start))")
                    Toggle("Set a time", isOn: $hasTime.animation())
                    if hasTime { DatePicker("Time", selection: $start, displayedComponents: .hourAndMinute) }
                    Toggle(kind == .hotel ? "Check-out" : kind == .car ? "Return" : "Ends", isOn: $hasEnd.animation())
                    if hasEnd { DatePicker("End", selection: $end, in: start..., displayedComponents: hasTime ? [.date, .hourAndMinute] : .date).id("end-\(Fmt.ymd(end))") }
                }
                .environment(\.timeZone, Fmt.tz)
                Section("Where") {
                    TextField("Place", text: $location)
                    TextField("Address", text: $address)
                }
                Section("Notes") { TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...8) }
                if item == nil {
                    Section { Label("Check the date and status before saving.", systemImage: "info.circle").font(.footnote).foregroundStyle(Theme.muted) }
                }
            }
            .navigationTitle(heading)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        // Set before the task starts, so a second tap can't add the plan twice.
                        guard !busy else { return }
                        busy = true
                        Task { if await model.save(item: item?.id, payload, added: added) { dismiss() }; busy = false }
                    }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || busy || badPrice)
                        .accessibilityIdentifier("savePlan")
                }
            }
            .keyboardDone()
            .onAppear(perform: fill)
        }
        // A half-filled new plan isn't lost to a stray swipe; Cancel still closes it.
        .interactiveDismissDisabled(item == nil && !(title.isEmpty && price.isEmpty && location.isEmpty && notes.isEmpty))
    }

    /// QA B4: "1,850.50" is 1850.50, not 1.85 or nothing. Anything that isn't an amount is an error, never a silent blank.
    var amount: Double? { Amount.parse(price) }
    var badPrice: Bool { !price.trimmingCharacters(in: .whitespaces).isEmpty && amount == nil }

    var heading: LocalizedStringKey {
        if item != nil { return "Edit plan" }
        return defaultKind?.addTitle ?? "New plan"
    }

    var payload: Fields {
        var b: Fields = ["kind": .string(kind.rawValue), "status": .string(status.rawValue), "title": .string(title),
                       "start_date": .string(Fmt.ymd(start)), "start_time": hasTime ? .string(Self.hm.string(from: start)) : .null,
                       "end_date": hasEnd ? .string(Fmt.ymd(end)) : .null, "end_time": hasEnd && hasTime ? .string(Self.hm.string(from: end)) : .null,
                       "location": .text(location), "address": .text(address), "confirmation": .text(confirmation),
                       "price": .num(amount), "notes": .text(notes)]
        b["currency"] = price.isEmpty ? .null : .string(currency)
        return b
    }

    func fill() {
        guard let i = item else {
            if let defaultKind { kind = defaultKind }
            if let d = Fmt.date(defaultDate) { start = d.addingTimeInterval(9 * 3600); end = start }
            return
        }
        kind = i.kind; status = i.status; title = i.title
        location = i.location ?? ""; address = i.address ?? ""; confirmation = i.confirmation ?? ""; notes = i.notes ?? ""
        price = Amount.input(i.price); currency = i.currency ?? Fmt.currency
        let dt = DateFormatter(); dt.timeZone = Fmt.tz; dt.locale = Locale(identifier: "en_US_POSIX"); dt.dateFormat = "yyyy-MM-dd HH:mm"
        if let s = i.startDate { start = dt.date(from: "\(s) \(Fmt.time(i.startTime).isEmpty ? "09:00" : Fmt.time(i.startTime))") ?? start }
        hasTime = i.startTime != nil
        if let e = i.endDate { hasEnd = true; end = dt.date(from: "\(e) \(Fmt.time(i.endTime).isEmpty ? "09:00" : Fmt.time(i.endTime))") ?? start }
    }
}

extension ItemKind {
    /// "Add flight", "Add stay"…: the button and the form's title when the type is already known.
    var addTitle: LocalizedStringKey {
        switch self {
        case .flight: "Add flight"
        case .hotel: "Add stay"
        case .car: "Add car"
        case .food: "Add food"
        case .activity, .transport, .note: "Add activity"
        }
    }
}

/// What a new-plan sheet starts with. Carried in the presented item, so the sheet can't read stale state.
struct NewPlan: Identifiable {
    let id = UUID()
    var kind: ItemKind?
    var date: String?
}

/// Confirms where a new plan went, with a way to it when the current filter hides it.
struct SavedNotice: View {
    var text: LocalizedStringKey
    var show: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(text, systemImage: "checkmark.circle.fill").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                .accessibilityIdentifier("savedNotice")
            if let show {
                Button("Show item", action: show)
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.blue)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("showItem")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Theme.green.opacity(0.12), in: .rect(cornerRadius: 14))
    }
}
