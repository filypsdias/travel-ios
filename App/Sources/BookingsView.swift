import SwiftUI
import MapKit
import TravelKit

/// Flights, stays, car and activities, grouped. Tapping one opens a sheet with a floating glass price bar.
struct BookingsView: View {
    @Environment(TripModel.self) private var model
    /// The day picked under Days: a new booking starts on it.
    var day: String = ""
    @State private var openItem: Item?
    @State private var newPlan: NewPlan?
    @State private var saved: Item?
    @State private var kind: ItemKind?
    @State private var plans = PlanStore.shared
    @State private var watching = false

    static let groups: [(String, [ItemKind])] = [(String(localized: "Flights"), [.flight]), (String(localized: "Stays"), [.hotel]), (String(localized: "Car"), [.car, .transport]), (String(localized: "Activities & food"), [.activity, .food])]

    var body: some View {
        if let full = model.full {
            let all = full.bookings.filter { kind == nil || $0.kind == kind }
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    kindFilter
                    if let saved {
                        if let kind, saved.kind != kind {
                            SavedNotice(text: "Saved outside this filter") { show(saved) }
                        } else {
                            SavedNotice(text: "Saved: \(saved.title)")
                        }
                    }
                    summary(full)
                    if plans.priceWatch, kind == nil || kind == .flight, (full.trip.endDate ?? "9") >= Fmt.today() { priceWatch }
                    if all.isEmpty {
                        EmptyState(symbol: "ticket", title: "No bookings yet",
                                   text: model.canEdit ? "Flights, stays and the rental car you add show up here." : "You can view this trip. Only editors can add a booking.")
                    }
                    if model.canEdit, all.isEmpty {
                        // On "All" the form starts at its type picker.
                        Button { add(full) } label: { Text(kind?.addTitle ?? "Add booking").frame(maxWidth: .infinity) }
                            .buttonStyle(.glassProminent).controlSize(.large)
                            .accessibilityIdentifier("addBooking")
                    }
                    ForEach(Self.groups, id: \.0) { title, kinds in
                        let items = all.filter { kinds.contains($0.kind) }
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                SectionTitle(title: LocalizedStringKey(title))
                                ForEach(items) { item in
                                    Button { openItem = item } label: { BookingCard(item: item) }
                                        .buttonStyle(.press)
                                        .accessibilityIdentifier("booking-\(item.id)")
                                        .id(item.id)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .animation(Theme.spring, value: kind)
            }
            // After a save, or Show item: bring the new booking into view.
            .onChange(of: [saved?.id ?? 0, kind == nil || kind == saved?.kind ? 1 : 0]) {
                if let id = saved?.id { withAnimation(Theme.spring) { proxy.scrollTo(id, anchor: .center) } }
            }
            }
            .screenBackground()
            .navigationTitle("Bookings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.canEdit {
                    ToolbarItem(placement: .topBarTrailing) { Button { add(full) } label: { Image(systemName: "plus") }.accessibilityIdentifier("addPlan") }
                }
            }
            .refreshable { await model.load() }
            .sheet(item: $openItem) { item in BookingDetail(item: item).environment(model) }
            .sheet(item: $newPlan) { new in
                PlanForm(item: nil, defaultDate: new.date, defaultKind: new.kind, added: { saved = $0.status == .cancelled ? nil : $0 }).environment(model)
            }
            .sheet(isPresented: $watching) { PriceWatchSheet(service: model.service, trip: full) }
        }
    }

    func add(_ full: TripFull) {
        saved = nil
        // A numbered day of an undated trip has no date to carry.
        newPlan = NewPlan(kind: kind, date: Fmt.date(day) == nil ? full.trip.startDate : day)
    }

    /// Switches to the filter that lists the new booking.
    func show(_ item: Item) {
        kind = [.flight, .hotel, .car, .activity, .food].contains(item.kind) ? item.kind : nil
    }

    /// Fares are worth watching before the tickets are bought, so this sits with the bookings. An add-on of its own.
    var priceWatch: some View {
        Button { watching = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "chart.line.downtrend.xyaxis").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.blue)
                    .frame(width: 44, height: 44).background(Theme.blue.opacity(0.12), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Price Watch").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text("Track fares before you buy · Monthly add-on").font(Theme.small).foregroundStyle(Theme.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
            }
            .card(radius: Theme.rLg)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("tripPriceWatch")
    }

    var kindFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(nil, String(localized: "All"), "square.grid.2x2")
                ForEach([ItemKind.flight, .hotel, .car, .activity, .food], id: \.self) { k in chip(k, k.label, k.symbol) }
            }
        }
    }

    func chip(_ k: ItemKind?, _ label: String, _ symbol: String) -> some View {
        Button { kind = k } label: {
            Label(label, systemImage: symbol)
                .font(.system(size: 14, weight: .medium))
                .padding(.horizontal, 14).padding(.vertical, 9)
                .foregroundStyle(kind == k ? .white : Theme.ink)
                .background(kind == k ? Theme.ink : .white, in: .capsule)
                .overlay(Capsule().stroke(Theme.line, lineWidth: kind == k ? 0 : 1))
        }
        .buttonStyle(.press)
        .sensoryFeedback(.selection, trigger: kind)
    }

    func summary(_ full: TripFull) -> some View {
        let booked = full.bookings.filter { $0.status == .booked }
        // In the trip's currency (QA B6): its own prices as they are, dollars on a real trip at today's rate.
        let cur = full.trip.currency ?? Fmt.currency
        let total = booked.reduce(0.0) { t, i in
            let c = i.currency ?? cur, p = i.price ?? 0
            return t + (c == cur ? p : c == "USD" && cur == "BRL" ? p * (full.fx?.rate ?? 0) : 0)
        }
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(booked.count) of \(full.bookings.count) booked").font(Theme.title).foregroundStyle(Theme.ink)
                Text("Booked total ≈ \(Fmt.money(total))").font(Theme.small).foregroundStyle(Theme.muted)
            }
            Spacer()
            Gauge(value: Double(booked.count), in: 0...Double(max(1, full.bookings.count))) { EmptyView() }
                .gaugeStyle(.accessoryCircularCapacity).tint(Theme.blue).scaleEffect(0.8)
        }
        .card(radius: Theme.rLg)
    }
}

struct BookingCard: View {
    var item: Item
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                KindIcon(kind: item.kind, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                    Text(dates).font(Theme.small).foregroundStyle(Theme.muted)
                }
                Spacer()
                Badge(verbatim: item.status.label, color: item.status == .booked ? Theme.green : item.status == .idea ? Theme.orange : Theme.blue)
            }
            if item.confirmation != nil || item.price != nil {
                Divider()
                HStack {
                    if let c = item.confirmation, !c.isEmpty {
                        Label(c, systemImage: "number").font(.system(size: 14, weight: .medium, design: .monospaced)).foregroundStyle(Theme.ink)
                    }
                    Spacer()
                    if let p = item.price { Text(Fmt.money(p, item.currency)).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink) }
                }
            }
        }
        .card(radius: Theme.rLg)
    }

    var dates: String {
        var s = Fmt.weekdayDate(item.startDate)
        if let t = item.startTime { s += " \(Fmt.time(t))" }
        if let e = item.endDate, e != item.startDate { s += " → \(Fmt.weekdayDate(e))" }
        return s
    }
}

/// A plan in full: map, times, codes and details, with the price and main action in a floating glass bar.
struct BookingDetail: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var item: Item
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var choosingMaps = false
    @State private var reminding = false

    var current: Item { model.full?.items.first { $0.id == item.id } ?? item }

    var body: some View {
        let item = current
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let lat = item.lat, let lng = item.lng {
                        let c = CLLocationCoordinate2D(latitude: lat, longitude: lng)
                        Map(initialPosition: .region(MKCoordinateRegion(center: c, latitudinalMeters: 1800, longitudinalMeters: 1800))) {
                            Marker(item.title, systemImage: item.kind.symbol, coordinate: c).tint(Theme.color(for: item.kind))
                        }
                        .frame(height: 200)
                        .clipShape(.rect(cornerRadius: Theme.rLg))
                        .allowsHitTesting(false)
                    }
                    HStack(spacing: 14) {
                        KindIcon(kind: item.kind, size: 52)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).font(Theme.display(24)).foregroundStyle(Theme.ink)
                            HStack { Badge(verbatim: item.kind.label, color: Theme.color(for: item.kind)); Badge(verbatim: item.status.label, color: Theme.muted) }
                        }
                    }
                    VStack(spacing: 0) {
                        row("calendar", String(localized: "Starts"), [Fmt.longDate(item.startDate), Fmt.time(item.startTime)].filter { !$0.isEmpty }.joined(separator: " · "))
                        if item.endDate != nil || item.endTime != nil {
                            row("calendar.badge.checkmark", String(localized: "Ends"), [Fmt.longDate(item.endDate ?? item.startDate), Fmt.time(item.endTime)].filter { !$0.isEmpty }.joined(separator: " · "))
                        }
                        row("mappin.and.ellipse", String(localized: "Where"), [item.location, item.address].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n"))
                        row("number", String(localized: "Confirmation"), item.confirmation ?? "", mono: true, copy: true)
                        ForEach(detailRows(item), id: \.0) { k, v in row("info.circle", k, v) }
                    }
                    .card(radius: Theme.rLg, padding: 0)
                    if model.full?.plan?.features.liveFlights != false, !FlightReminders.ahead([item]).isEmpty {
                        Button { reminding = true } label: { FlightRemindersEntry(item: item) }.buttonStyle(.press).accessibilityIdentifier("flightReminders")
                    }
                    if let n = item.notes, !n.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Notes").font(Theme.title)
                            Text(n).font(Theme.body).foregroundStyle(Theme.muted)
                        }
                        .card(radius: Theme.rLg)
                    }
                    if let u = item.url, let url = URL(string: u) {
                        Link(destination: url) {
                            if SharedPost.isPost(u) { Label("Open post", systemImage: "play.rectangle") } else { Label("Open booking page", systemImage: "safari") }
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(20)
                .padding(.bottom, 90)
            }
            .screenBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") } }
                if model.canEdit {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button("Edit", systemImage: "pencil") { editing = true }
                            Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                        } label: { Image(systemName: "ellipsis") }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar(item) }
            .sheet(isPresented: $editing) { PlanForm(item: item, defaultDate: item.startDate).environment(model) }
            .sheet(isPresented: $reminding) {
                // The reminders close before the flight's form opens.
                FlightRemindersView(model: model, item: item, edit: model.canEdit ? { Task { try? await Task.sleep(for: .milliseconds(600)); editing = true } } : nil)
            }
            .confirmationDialog("Delete \(item.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { Task { await model.delete(item: item.id); dismiss() } }
            }
        }
        .presentationDetents([.large])
        .presentationCornerRadius(Theme.rXl)
    }

    /// Floating glass bar, like Airbnb's price bar: price on the left, the main action as a pill.
    func bottomBar(_ item: Item) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                if let p = item.price {
                    Text(Fmt.money(p, item.currency)).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.ink)
                    if item.currency == "USD", let rate = model.full?.fx?.rate {
                        Text("≈ \(Fmt.money(p * rate)) at \(Fmt.money(rate))").font(.system(size: 12)).foregroundStyle(Theme.muted)
                    }
                } else {
                    Text(item.status.label).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                }
                Text(Fmt.range(item.startDate, item.endDate)).font(.system(size: 13)).foregroundStyle(Theme.muted).underline()
            }
            Spacer()
            if item.lat != nil || !(item.address ?? item.location ?? "").isEmpty {
                Button { choosingMaps = true } label: {
                    Text("Directions").font(.system(size: 16, weight: .semibold)).padding(.horizontal, 8).padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("directions")
                .mapsChooser(String(localized: "Directions"), isPresented: $choosingMaps) {
                    MapsOpener.directions(to: [MapStop(name: item.title, lat: item.lat, lng: item.lng, address: item.address ?? item.location)], in: $0)
                }
            } else if model.canEdit {
                Button { editing = true } label: { Text("Edit").font(.system(size: 16, weight: .semibold)).padding(.horizontal, 8).padding(.vertical, 4) }
                    .buttonStyle(.glassProminent)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }


    @ViewBuilder
    func row(_ symbol: String, _ label: String, _ value: String, mono: Bool = false, copy: Bool = false) -> some View {
        if !value.isEmpty {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: symbol).foregroundStyle(Theme.blue).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.system(size: 13)).foregroundStyle(Theme.muted)
                    Text(value).font(mono ? .system(size: 16, weight: .semibold, design: .monospaced) : Theme.body).foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                }
                Spacer()
                if copy {
                    Button { UIPasteboard.general.string = value } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.borderless)
                }
            }
            .padding(16)
            Divider().padding(.leading, 52)
        }
    }

    /// Extra details the server keeps per plan (car pickup, flight numbers…), as readable rows.
    func detailRows(_ item: Item) -> [(String, String)] {
        guard let obj = item.details?.object else { return [] }
        return obj.keys.sorted().compactMap { k in
            let v: String? = switch obj[k]! {
            case .string(let s): s.isEmpty ? nil : s
            case .number(let n): n == n.rounded() ? String(Int(n)) : String(n)
            case .bool(let b): b ? String(localized: "Yes") : String(localized: "No")
            default: nil
            }
            guard let v else { return nil }
            return (k.replacingOccurrences(of: "_", with: " ").capitalized, v)
        }
    }
}
