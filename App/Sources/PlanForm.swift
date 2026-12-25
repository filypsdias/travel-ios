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
    /// A new plan can start from a post's link: reading it fills in the form. Nil when editing, or when the server doesn't read posts.
    @State private var post: SocialImportFlow?
    @State private var reading: Task<Void, Never>?
    @State private var prefill = PlanPrefill()
    @State private var place: PostPlace?
    @FocusState private var typingLink: Bool

    static let hm: DateFormatter = { let f = DateFormatter(); f.timeZone = Fmt.tz; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm"; return f }()

    var body: some View {
        NavigationStack {
            Form {
                if let post { linkSection(post) }
                Section {
                    Picker("Type", selection: pickedKind) { ForEach(ItemKind.allCases.filter { $0 != .note || kind == .note }, id: \.self) { Label($0.label, systemImage: $0.symbol).tag($0) } }
                    TextField("Title", text: $title).accessibilityIdentifier("planTitle")
                    Picker("Status", selection: pickedStatus) { ForEach(ItemStatus.allCases, id: \.self) { Text($0.label).tag($0) } }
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
        .onChange(of: post?.input) { _, _ in linkChanged() }
        .onDisappear { reading?.cancel() }
        // A half-filled new plan isn't lost to a stray swipe; Cancel still closes it.
        .interactiveDismissDisabled(item == nil && !(title.isEmpty && price.isEmpty && location.isEmpty && notes.isEmpty && post?.input.isEmpty != false))
    }

    // MARK: From a post

    /// A type or status picked by hand is never replaced by the post's.
    private var pickedKind: Binding<ItemKind> { Binding { kind } set: { kind = $0; prefill.kindPicked = true } }
    private var pickedStatus: Binding<ItemStatus> { Binding { status } set: { status = $0; prefill.statusPicked = true } }

    private func linkSection(_ post: SocialImportFlow) -> some View {
        Section {
            HStack {
                TextField("Link (optional)", text: Bindable(post).input)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($typingLink)
                    .submitLabel(.done)
                    .accessibilityIdentifier("planLink")
                if post.step == .reading {
                    ProgressView().controlSize(.small).accessibilityLabel(Text("Reading the post…"))
                } else if !post.input.isEmpty {
                    Button { post.input = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted).frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Clear link"))
                    .accessibilityIdentifier("planLinkClear")
                }
            }
            if !post.input.isEmpty, post.link == nil, !typingLink {
                Text("Paste one Instagram, TikTok or X post link.").font(.footnote).foregroundStyle(Theme.red).accessibilityIdentifier("planLinkInvalid")
            }
            if case .problem(let p) = post.step { problem(p) }
            if post.step == .review {
                if let place {
                    Label("From the post: \(place.title). Check the details before saving.", systemImage: "checkmark.circle")
                        .font(.footnote).foregroundStyle(Theme.muted)
                        .accessibilityIdentifier("planFromPost")
                } else {
                    Text("The post names several places. Choose one for this plan.").font(.footnote).foregroundStyle(Theme.muted)
                }
                if post.places.count > 1 { ForEach(post.places) { choice($0) } }
                if let place, let far = post.otherCountry(place) {
                    Text("This place seems to be in another country (\(far)), and this trip doesn't go there.").font(.footnote).foregroundStyle(Theme.overage).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("otherCountry")
                }
            }
        } footer: {
            Text("Paste an Instagram, TikTok or X post link. AI reads it and fills in the plan.")
        }
    }

    private func choice(_ p: PostPlace) -> some View {
        Button { use(p) } label: {
            HStack(spacing: 12) {
                Image(systemName: p.kind.symbol).foregroundStyle(Theme.blue).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: p.title).foregroundStyle(Theme.ink)
                    if let l = p.location, !l.isEmpty { Text(verbatim: l).font(.footnote).foregroundStyle(Theme.muted) }
                }
                Spacer(minLength: 8)
                if place?.id == p.id { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Theme.blue).accessibilityHidden(true) }
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(place?.id == p.id ? .isSelected : [])
        .accessibilityIdentifier("planPlace")
    }

    private func problem(_ p: SocialImportFlow.Problem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                switch p {
                case .unreadable: Text("Can’t open this post"); Text("It may be private. Enter a place or change the link.")
                case .noPlaces: Text("No places found"); Text("Enter a name or change the link.")
                case .aiLimit: Text("Today’s AI limit is reached")
                case .aiUnavailable: Text("AI is unavailable right now")
                case .aiOff: Text("AI is off. Enter a place, or turn AI on in your account’s AI features.")
                case .featureOff: Text("Import is unavailable right now")
                case .failed: Text("Couldn’t read the post. Try again.")
                }
            }
            .font(.footnote).foregroundStyle(Theme.muted)
            // Trying again can't help with the others today.
            if [.unreadable, .aiUnavailable, .aiOff, .failed].contains(p) {
                Button("Try again") { read(again: true) }.font(.footnote.weight(.semibold)).buttonStyle(.borderless).frame(minHeight: 44)
                    .accessibilityIdentifier("planLinkRetry")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("planLinkProblem")
    }

    /// Another link, or none: what the last one filled in goes, what the person typed stays.
    private func linkChanged() {
        reading?.cancel()
        post?.back()
        place = nil
        apply(prefill.takeBack(form))
        if post?.link != nil { read() }
    }

    private func read(again: Bool = false) {
        guard let post else { return }
        reading?.cancel()
        reading = Task {
            if again {
                await post.readAgain()
            } else {
                // Still typing: wait for the whole address.
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                await post.read()
            }
            guard !Task.isCancelled, post.step == .review else { return }
            if post.places.count == 1 { use(post.places[0]) } else {
                AccessibilityNotification.Announcement(String(localized: "The post names several places. Choose one for this plan.")).post()
            }
        }
    }

    private func use(_ p: PostPlace) {
        place = p
        apply(prefill.fill(form, with: p))
        AccessibilityNotification.Announcement(String(localized: "From the post: \(p.title). Check the details before saving.")).post()
    }

    private var form: PlanPrefill.Fields { .init(kind: kind, status: status, title: title, location: location) }
    private func apply(_ f: PlanPrefill.Fields) { kind = f.kind; status = f.status; title = f.title; location = f.location }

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
        // The post stays with the plan, read or not.
        if let link = post?.link { b["url"] = .string(PostLink.plain(link)) }
        return b
    }

    func fill() {
        guard let i = item else {
            if post == nil, SocialImportSwitch.on { post = SocialImportFlow(service: model.service, trip: model.id) }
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
