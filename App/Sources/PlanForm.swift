import SwiftUI
import TravelKit

/// Add or edit a plan (flight, stay, car, activity…). Times are local to the place.
struct PlanForm: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var item: Item?
    var defaultDate: String?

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
    @State private var currency = "BRL"
    @State private var notes = ""
    @State private var busy = false

    static let hm: DateFormatter = { let f = DateFormatter(); f.timeZone = Fmt.tz; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm"; return f }()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $kind) { ForEach(ItemKind.allCases, id: \.self) { Label($0.label, systemImage: $0.symbol).tag($0) } }
                    TextField("Title", text: $title).accessibilityIdentifier("planTitle")
                    Picker("Status", selection: $status) { ForEach(ItemStatus.allCases, id: \.self) { Text($0.label).tag($0) } }
                }
                Section("When") {
                    DatePicker("Date", selection: $start, displayedComponents: .date)
                    Toggle("Set a time", isOn: $hasTime.animation())
                    if hasTime { DatePicker("Time", selection: $start, displayedComponents: .hourAndMinute) }
                    Toggle(kind == .hotel ? "Check-out" : kind == .car ? "Return" : "Ends", isOn: $hasEnd.animation())
                    if hasEnd { DatePicker("End", selection: $end, in: start..., displayedComponents: hasTime ? [.date, .hourAndMinute] : .date) }
                }
                .environment(\.timeZone, Fmt.tz)
                Section("Where") {
                    TextField("Place", text: $location)
                    TextField("Address", text: $address)
                }
                Section("Booking") {
                    TextField("Confirmation code", text: $confirmation).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    HStack {
                        TextField("Price", text: $price).keyboardType(.decimalPad)
                        Picker("", selection: $currency) { Text(verbatim: "R$").tag("BRL"); Text(verbatim: "US$").tag("USD") }.pickerStyle(.segmented).frame(width: 120)
                    }
                }
                Section("Notes") { TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...8) }
            }
            .navigationTitle(item == nil ? "New plan" : "Edit plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { busy = true; if await model.save(item: item?.id, payload) { dismiss() }; busy = false } }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                        .accessibilityIdentifier("savePlan")
                }
            }
            .onAppear(perform: fill)
        }
    }

    var payload: Fields {
        var b: Fields = ["kind": .string(kind.rawValue), "status": .string(status.rawValue), "title": .string(title),
                       "start_date": .string(Fmt.ymd(start)), "start_time": hasTime ? .string(Self.hm.string(from: start)) : .null,
                       "end_date": hasEnd ? .string(Fmt.ymd(end)) : .null, "end_time": hasEnd && hasTime ? .string(Self.hm.string(from: end)) : .null,
                       "location": .text(location), "address": .text(address), "confirmation": .text(confirmation),
                       "price": .num(Double(price.replacingOccurrences(of: ",", with: "."))), "notes": .text(notes)]
        b["currency"] = price.isEmpty ? .null : .string(currency)
        return b
    }

    func fill() {
        guard let i = item else {
            if let d = Fmt.date(defaultDate) { start = d.addingTimeInterval(9 * 3600); end = start }
            return
        }
        kind = i.kind; status = i.status; title = i.title
        location = i.location ?? ""; address = i.address ?? ""; confirmation = i.confirmation ?? ""; notes = i.notes ?? ""
        price = i.price.map { String(format: "%.2f", $0) } ?? ""; currency = i.currency ?? "BRL"
        let dt = DateFormatter(); dt.timeZone = Fmt.tz; dt.locale = Locale(identifier: "en_US_POSIX"); dt.dateFormat = "yyyy-MM-dd HH:mm"
        if let s = i.startDate { start = dt.date(from: "\(s) \(Fmt.time(i.startTime).isEmpty ? "09:00" : Fmt.time(i.startTime))") ?? start }
        hasTime = i.startTime != nil
        if let e = i.endDate { hasEnd = true; end = dt.date(from: "\(e) \(Fmt.time(i.endTime).isEmpty ? "09:00" : Fmt.time(i.endTime))") ?? start }
    }
}
