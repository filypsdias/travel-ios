import SwiftUI
import TravelKit

// Relatives who can follow a trip without joining it (travel #131). The owner chooses what they see, looks at exactly
// that, and sends a private invitation; they open it with the address it was sent to, for as long as the owner says.
// Same words as the web's (web/src/trip/Guests.tsx and web/src/components/GuestTrip.tsx).

private struct GuestNote: View {
    var text: Text
    var warn = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: warn ? "exclamationmark.triangle.fill" : "info.circle").accessibilityHidden(true)
            text.fixedSize(horizontal: false, vertical: true)
        }
        .font(Theme.small).foregroundStyle(Theme.ink)
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(warn ? Color(hex: 0xF5A524).opacity(0.14) : Theme.blue.opacity(0.08), in: .rect(cornerRadius: 12))
    }
}

/// The refusals the server names, in the phone's language.
private func guestWords(_ error: Error) -> String {
    guard let e = error as? APIError else { return error.localizedDescription }
    return switch e.reason {
    case "guest_member": String(localized: "They're already on this trip.")
    case "guest_exists": String(localized: "They're already a guest. Open their name to change what they see.")
    case "guest_full": String(localized: "A trip can have 20 guests. Remove one first.")
    default: e.message
    }
}

// MARK: - The owner's side

/// Under who's going, for the owner.
struct GuestsSection: View {
    @Environment(TripModel.self) private var model
    @Binding var list: GuestList
    @State private var editing: Editing?

    private struct Editing: Identifiable { var guest: Guest?; var id: Int { guest?.id ?? 0 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Guests, view only")
                .font(.system(size: 13, weight: .bold)).kerning(0.4).textCase(.uppercase)
                .foregroundStyle(Theme.muted.opacity(0.8))
                .padding(.leading, 4)
            VStack(spacing: 0) {
                ForEach(list.guests) { g in
                    row(g)
                    Divider().padding(.leading, 64)
                }
                Button { editing = Editing() } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.badge.plus").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.blue)
                            .frame(width: 38, height: 38).background(Theme.soft, in: .circle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Share with a relative").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.blue)
                            Text("They see days and times, never bookings or costs").font(.system(size: 13)).foregroundStyle(Theme.muted)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("addGuest")
            }
            .background(.white, in: .rect(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.line))
            .padding(.top, 10)
        }
        .sheet(item: $editing) { e in
            GuestSheet(trip: model.id, service: model.service, guest: e.guest, until: list.defaultUntil) { left in withAnimation(Theme.spring) { list.guests = left } }
        }
    }

    private func row(_ g: Guest) -> some View {
        Button { editing = Editing(guest: g) } label: {
            HStack(spacing: 12) {
                Avatars(names: [g.who])
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: g.who).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Group {
                        if g.expired { Text("Access ended on \(Fmt.short(g.expiresOn))") } else { Text("View only · until \(Fmt.short(g.expiresOn))") }
                    }
                    .font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted.opacity(0.6))
            }
            .padding(.horizontal, 14).padding(.vertical, 12).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("guest-\(g.id)")
    }
}

/// Choose, look at exactly what they'll see, send. For someone already following: change it or take it away.
struct GuestSheet: View {
    enum Step: Hashable { case preview, sent }

    var trip: Int
    var service: any TravelService
    var guest: Guest?
    var changed: ([Guest]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var access: GuestAccess
    @State private var day: Date
    @State private var view: GuestView?
    @State private var path: [Step] = []
    @State private var busy = false
    @State private var error: String?
    @State private var confirmRemove = false

    init(trip: Int, service: any TravelService, guest: Guest?, until: String, changed: @escaping ([Guest]) -> Void) {
        self.trip = trip; self.service = service; self.guest = guest; self.changed = changed
        let a = guest.map { GuestAccess($0, until: until) } ?? GuestAccess(until: until)
        _access = State(initialValue: a)
        _day = State(initialValue: Fmt.date(a.expiresOn) ?? Date())
    }

    var body: some View {
        NavigationStack(path: $path) {
            form
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .preview: preview
                    case .sent: sent
                    }
                }
        }
        .interactiveDismissDisabled(busy)
    }

    private var form: some View {
        Form {
            if guest?.expired == true {
                GuestNote(text: Text("\(access.who) can't see the trip any more. Choose a new date and save to share it again."), warn: true)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
            if guest == nil {
                Section {
                    TextField("Their email", text: $access.email)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("guestEmail")
                    TextField("Name (optional)", text: $access.name).accessibilityIdentifier("guestName")
                } footer: { Text("They sign in with this address to see the trip.") }
            } else {
                Section { TextField("Name (optional)", text: $access.name).accessibilityIdentifier("guestName") } footer: { Text(verbatim: access.email) }
            }
            Section {
                toggle("guests.plans", "The day, local time and title of each plan", $access.showPlans, "guestPlans")
                toggle("Flights and hotels", "When and where you arrive, leave and check in", $access.showBookings, "guestBookings")
                toggle("Pickup meeting point", "Off unless you turn it on", $access.showPickup, "guestPickup")
                if access.showPickup {
                    TextField("Arrivals door 4", text: $access.pickup, axis: .vertical).accessibilityLabel("Meeting point").accessibilityIdentifier("guestPickupPoint")
                }
            } header: { Text("What they see") } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if access.showPickup { Text("Shown exactly as you write it.") }
                    Text("Costs, booking codes, addresses, notes and documents are never shown.")
                }
            }
            Section {
                DatePicker("Access ends on", selection: $day, in: days, displayedComponents: .date).id("until-\(Fmt.ymd(day))")
                    .environment(\.timeZone, Fmt.tz)
            }
            if let error { Text(error).foregroundStyle(Theme.red).accessibilityIdentifier("guestError") }
            if guest != nil {
                Section {
                    Button { look() } label: { Text("Preview what \(access.who) sees") }.accessibilityIdentifier("guestSee")
                    Button("Remove access", role: .destructive) { confirmRemove = true }.accessibilityIdentifier("removeGuest")
                        .confirmationDialog("Remove access?", isPresented: $confirmRemove, titleVisibility: .visible) {
                            Button("Remove access", role: .destructive) { remove() }
                            Button("Keep access", role: .cancel) {}
                        } message: { Text("\(access.who) will lose access immediately") }
                }
            }
        }
        .disabled(busy)
        .onChange(of: access) { error = nil }
        .onChange(of: day) { access.expiresOn = Fmt.ymd(day) }
        .bottomAction(on: .form) {
            Button { guest == nil ? look() : save() } label: {
                Text(guest == nil ? String(localized: "Preview what they see") : String(localized: "Save changes"))
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).disabled(busy)
            .accessibilityIdentifier(guest == nil ? "previewGuest" : "saveGuest")
        }
        .navigationTitle(guest.map { Text(verbatim: $0.who) } ?? Text("Share with a relative"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }

    @ViewBuilder private var preview: some View {
        if let view {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("This is everything \(access.who) will see.").font(Theme.small).foregroundStyle(Theme.muted)
                    GuestTrip(view: view)
                    if let error { Text(error).font(Theme.small).foregroundStyle(Theme.red).accessibilityIdentifier("guestError") }
                }
                .padding(20)
            }
            .screenBackground()
            .bottomAction {
                Button { guest == nil ? send() : save() } label: {
                    Text(guest == nil ? String(localized: "Send private invitation") : String(localized: "Save changes"))
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).disabled(busy)
                .accessibilityIdentifier("sendGuest")
            }
            .navigationTitle("What \(access.who) sees")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var sent: some View {
        ScrollView {
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 54)).foregroundStyle(Theme.green).padding(.top, 40).accessibilityHidden(true)
                Text("\(access.who) can follow this trip").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink).accessibilityIdentifier("guestSent")
                Text("We're emailing \(access.email.trimmingCharacters(in: .whitespaces)). It opens only when they sign in with that address.").foregroundStyle(Theme.muted)
                Text("View only · until \(Fmt.short(access.expiresOn))").font(Theme.small).foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(24)
        }
        .screenBackground()
        .bottomAction {
            Button("Done") { dismiss() }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).accessibilityIdentifier("guestDone")
        }
        .navigationTitle("Invitation sent")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
    }

    /// From today to a year from now, in the days the server counts.
    private var days: ClosedRange<Date> {
        let today = Fmt.date(Fmt.today()) ?? Date()
        return today...today.addingTimeInterval(365 * 86_400)
    }

    private func toggle(_ title: LocalizedStringKey, _ sub: LocalizedStringKey, _ on: Binding<Bool>, _ id: String) -> some View {
        Toggle(isOn: on.animation(Theme.spring)) {
            Text(title)
            Text(sub)
        }
        .accessibilityIdentifier(id)
    }

    /// Something's missing: say it here, before asking the server.
    private func ready() -> Bool {
        switch access.problem {
        case nil: return true
        case .email: error = String(localized: "Enter a valid email address.")
        case .nothing: error = String(localized: "Choose at least one thing to share.")
        case .pickup: error = String(localized: "Write the pickup meeting point, or turn it off.")
        }
        return false
    }
    private func run(_ work: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true; error = nil
        Task {
            do { try await work() } catch { withAnimation { self.error = guestWords(error) } }
            busy = false
        }
    }
    private func look() {
        guard ready() else { return }
        run { view = try await service.previewGuest(trip: trip, access); path = [.preview] }
    }
    private func send() { run { changed(try await service.addGuest(trip: trip, access)); path = [.sent] } }
    private func save() {
        guard let guest, ready() else { return }
        run { changed(try await service.updateGuest(trip: trip, guest: guest.id, access)); dismiss() }
    }
    private func remove() {
        guard let guest else { return }
        run { changed(try await service.removeGuest(trip: trip, guest: guest.id)); dismiss() }
    }
}

// MARK: - What a guest sees

/// Days, local times and short place names. The owner's preview draws the same thing.
struct GuestTrip: View {
    var view: GuestView

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: view.title).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
                if view.startDate != nil { Text(verbatim: Fmt.range(view.startDate, view.endDate)).foregroundStyle(Theme.muted) }
                Text("Shared by \(view.sharedBy) · View only").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.blue).padding(.top, 4)
                Text("Available through \(Fmt.short(view.expiresOn))").font(Theme.small).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(radius: Theme.rLg)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("guestTrip")
            if !view.pickup.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "mappin.and.ellipse").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color(hex: 0xB26A00))
                        .frame(width: 40, height: 40).background(Color(hex: 0xFFF4E0), in: .rect(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pickup meeting point").font(Theme.small).foregroundStyle(Theme.muted)
                        Text(verbatim: view.pickup).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: Theme.rLg, padding: 14)
                .accessibilityElement(children: .combine)
            }
            ForEach(view.days) { d in
                VStack(alignment: .leading, spacing: 8) {
                    head(d).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted).padding(.leading, 4).accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(Array(d.events.enumerated()), id: \.offset) { i, e in
                            if i > 0 { Divider().padding(.leading, 52) }
                            row(e)
                        }
                    }
                    .card(radius: Theme.rLg, padding: 14)
                }
            }
            if view.events.isEmpty && view.pickup.isEmpty {
                Text("Nothing to show yet. New plans appear here.").foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading).card(radius: Theme.rLg)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Times are local to each place.")
                Text("Booking codes, addresses and costs aren't shown.")
            }
            .font(Theme.small).foregroundStyle(Theme.muted).padding(.horizontal, 4)
        }
    }

    private func head(_ d: GuestView.Day) -> Text {
        if let date = d.date { Text(verbatim: Fmt.weekdayDate(date)) } else if let n = d.day { Text("Day \(n)") } else { Text("No date yet") }
    }

    private func row(_ e: GuestEvent) -> some View {
        let l = lines(e)
        return HStack(spacing: 12) {
            KindIcon(kind: e.kind)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: l.title).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                if !l.sub.isEmpty { Text(verbatim: l.sub).font(Theme.small).foregroundStyle(Theme.muted) }
            }
            Spacer(minLength: 6)
            if !e.hours.isEmpty { Text(verbatim: e.hours).font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink) }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func lines(_ e: GuestEvent) -> (title: String, sub: String) {
        let both = [e.title, e.spot].filter { !$0.isEmpty }.joined(separator: " · ")
        func flight(_ what: String) -> (String, String) { (e.spot.isEmpty ? what : "\(what) · \(e.spot)", e.title) }
        return switch e.what {
        case .plan: (e.title.isEmpty ? e.kind.label : e.title, e.spot == e.title ? "" : e.spot)
        case .depart: flight(String(localized: "Departure"))
        case .arrive: flight(String(localized: "Arrival"))
        case .checkIn: (String(localized: "Check-in"), both)
        case .checkOut: (String(localized: "Check-out"), both)
        case .pickUpCar: (String(localized: "Car pickup"), both)
        case .returnCar: (String(localized: "Car return"), both)
        }
    }
}

/// On the trips page, under "Shared with you".
struct SharedTripCard: View {
    var trip: SharedTrip
    var open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Image(systemName: "eye").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.blue)
                    .frame(width: 52, height: 52).background(Theme.soft, in: .rect(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Shared by \(trip.sharedBy) · View only").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.blue)
                    Text(verbatim: trip.title).font(Theme.title).foregroundStyle(Theme.ink)
                    if trip.startDate != nil { Text(verbatim: Fmt.range(trip.startDate, trip.endDate)).font(Theme.small).foregroundStyle(Theme.muted) }
                }
                .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted.opacity(0.6))
            }
            .card(radius: Theme.rLg)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("shared-\(trip.id)")
    }
}

/// Someone else's trip. The server checks my access each time it opens; nothing of it is kept for offline.
struct SharedTripView: View {
    var trip: SharedTrip
    var service: any TravelService
    /// The trips list should be read again: I stopped following, or access has ended.
    var changed: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var view: GuestView?
    @State private var ended = false
    @State private var me: User?
    @State private var error: String?
    @State private var confirmLeave = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if ended { gone } else if let view {
                        GuestTrip(view: view)
                        Text("Ask \(view.sharedBy) if something should change.").font(Theme.small).foregroundStyle(Theme.muted).padding(.horizontal, 4)
                        if let error { Text(error).font(Theme.small).foregroundStyle(Theme.red) }
                        Button("Stop following this trip", role: .destructive) { confirmLeave = true }
                            .font(.system(size: 16, weight: .semibold)).frame(minHeight: 44).padding(.horizontal, 4)
                            .accessibilityIdentifier("leaveShared")
                            .confirmationDialog("Stop following this trip?", isPresented: $confirmLeave, titleVisibility: .visible) {
                                Button("Stop following this trip", role: .destructive) { leave() }
                            } message: { Text("Only the owner can share it with you again.") }
                    } else if let error {
                        GuestNote(text: Text(verbatim: error), warn: true)
                        Button("Try again") { Task { await load() } }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(50)
                    }
                }
                .padding(20)
            }
            .refreshable { await load() }
            .screenBackground()
            .navigationTitle(ended ? Text("Trip details are hidden") : Text("Shared trip"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.accessibilityIdentifier("closeShared") } }
        }
        .task { await load() }
    }

    @ViewBuilder private var gone: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "eye.slash").font(.system(size: 24, weight: .semibold)).foregroundStyle(Theme.blue).padding(.bottom, 6).accessibilityHidden(true)
            Text("Access expired or was removed.").font(Theme.title).foregroundStyle(Theme.ink).accessibilityIdentifier("sharedEnded")
            Text("Only the trip's owner can share it again.").foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: Theme.rLg)
        if let me {
            GuestNote(text: me.emailVerified == false ? Text("Confirm \(me.email) first, with the link we emailed you. Then open the trip again.")
                      : Text("You're signed in as \(me.email). A shared trip opens only with the address it was sent to."), warn: me.emailVerified == false)
        }
    }

    private func load() async {
        error = nil
        do { view = try await service.sharedTrip(trip.id); ended = false }
        catch let e as APIError where e.reason == "guest_ended" {
            view = nil; ended = true
            changed()
            me = try? await service.me().user
        } catch is CancellationError {
        } catch { if view == nil || (error as? APIError)?.status != -1 { self.error = error.localizedDescription } }
    }
    private func leave() {
        Task {
            do { try await service.leaveSharedTrip(trip.id); changed(); dismiss() }
            catch { self.error = error.localizedDescription }
        }
    }
}
