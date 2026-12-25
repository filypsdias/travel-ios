import SwiftUI
import TravelKit

extension ConciergeKind {
    var title: LocalizedStringKey {
        switch self {
        case .flights: "Flights"
        case .hotels: "Hotels"
        case .attractions: "Attractions"
        }
    }
    var hint: LocalizedStringKey {
        switch self {
        case .flights: "Direct or with stops, on your dates"
        case .hotels: "Stays for your dates and guests"
        case .attractions: "Things to do where you’re going"
        }
    }
    var symbol: String {
        switch self {
        case .flights: "airplane"
        case .hotels: "bed.double"
        case .attractions: "ticket"
        }
    }
}

/// On the AI tab (travel#235): say what you want, or pick what to look for.
struct ConciergeExplore: View {
    @Environment(TripModel.self) private var model
    @Binding var path: [AIPage]
    @State private var text = ""
    @State private var reading = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Find and book").font(.system(size: 21, weight: .semibold)).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    TextField("Ask for flights, a hotel or attractions", text: $text, axis: .vertical)
                        .lineLimit(1...4).font(.system(size: 16))
                        .accessibilityIdentifier("conciergeText")
                    Button(action: read) {
                        Group { if reading { ProgressView() } else { Image(systemName: "arrow.up").font(.system(size: 16, weight: .semibold)) } }
                            .frame(width: 44, height: 44).background(AITheme.accent.opacity(0.12), in: .circle)
                    }
                    .buttonStyle(.press).foregroundStyle(AITheme.accent)
                    .disabled(reading || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel(Text("Read my request"))
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                ForEach(ConciergeKind.allCases, id: \.self) { kind in
                    Divider().padding(.leading, 74)
                    row(kind)
                }
            }
            .background(.white, in: .rect(cornerRadius: 22))
            if let error { Text(error).font(Theme.small).foregroundStyle(Theme.red) }
        }
        .padding(.top, 8)
    }

    private func row(_ kind: ConciergeKind) -> some View {
        Button {
            guard let trip = model.full?.trip else { return }
            path = [.search(ConciergeRequest(kind: kind, trip: trip, travellers: model.full?.travellers ?? []))]
        } label: {
            HStack(spacing: 14) {
                Image(systemName: kind.symbol).font(.system(size: 19, weight: .semibold)).foregroundStyle(AITheme.accent)
                    .frame(width: 44, height: 44).background(AITheme.accent.opacity(0.12), in: .rect(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(kind.hint).font(.system(size: 14)).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minHeight: 72)
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("concierge-\(kind.rawValue)")
    }

    private func read() {
        guard let trip = model.full?.trip, !reading else { return }
        reading = true
        error = nil
        Task {
            defer { reading = false }
            do {
                var r = try await model.service.conciergeParse(trip: trip.id, text: text.trimmingCharacters(in: .whitespacesAndNewlines)).request
                if r.currency.isEmpty { r.currency = trip.currency ?? "" }
                path = [.search(r)]
            } catch { self.error = PlanWords.text(error) }
        }
    }
}

/// The details, checked by the person before searching; then the travel site, opened in the browser.
struct ConciergeSearchView: View {
    @Environment(TripModel.self) private var model
    @State private var request: ConciergeRequest
    @State private var ages: String
    @State private var budget: String
    @State private var result: ConciergeResult?
    /// The request `result` is for.
    @State private var answered: ConciergeRequest?
    @State private var searching = false
    @State private var error: String?

    init(request: ConciergeRequest) {
        _request = State(initialValue: request)
        _ages = State(initialValue: request.children.map(String.init).joined(separator: ", "))
        _budget = State(initialValue: request.budget.map { $0.formatted(.number.grouping(.never)) } ?? "")
    }

    var body: some View {
        Form {
            Section {
                switch request.kind {
                case .flights:
                    place(.airport, "From", $request.origin, id: "conciergeFrom")
                    place(.airport, "To", $request.destination, id: "conciergeTo")
                    day("Departure", $request.depart)
                    day("concierge.return", $request.back, from: request.firstDay(return: true), optional: true)
                case .hotels:
                    place(.place, "City or area", $request.place, id: "conciergePlace")
                    day("Check-in", $request.checkin)
                    day("Check-out", $request.checkout, from: request.firstDay(checkout: true))
                case .attractions:
                    place(.place, "City or area", $request.place, id: "conciergePlace")
                    day("Date", $request.date, optional: true)
                }
            } header: { Text("Check the details before searching.") }
            Section {
                Stepper(value: $request.adults, in: 1...9) { LabeledContent("Adults", value: request.adults.formatted()) }
                TextField("Children’s ages", text: $ages).keyboardType(.numbersAndPunctuation)
                if request.kind == .hotels {
                    Stepper(value: $request.rooms, in: 1...8) { LabeledContent("Rooms", value: request.rooms.formatted()) }
                }
                if request.kind == .flights {
                    Picker("Cabin", selection: $request.cabin) {
                        Text("Economy").tag("economy")
                        Text("Premium economy").tag("premium")
                        Text("Business").tag("business")
                        Text("First").tag("first")
                    }
                    Picker("Bags", selection: $request.bags) {
                        Text("Carry-on only").tag("carry_on")
                        Text("Checked bag").tag("checked")
                    }
                    Toggle("Direct flights only", isOn: $request.direct)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Separate children’s ages with commas.")
                    if request.hasAdultAge { Text("Children’s ages go up to 17. Count anyone older as an adult.").foregroundStyle(Theme.red) }
                }
            }
            Section {
                TextField("Budget (optional)", text: $budget).keyboardType(.decimalPad).accessibilityIdentifier("conciergeBudget")
                Picker("Currency", selection: $request.currency) {
                    Text(verbatim: "—").tag("")
                    ForEach(Currencies.codes, id: \.self) { Text(verbatim: $0).tag($0) }
                }
                if request.budget != nil {
                    Picker("This budget is", selection: $request.budgetPer) {
                        Text("Total").tag("total")
                        if request.kind == .hotels { Text("Per night").tag("night") } else { Text("Per person").tag("person") }
                    }
                    .pickerStyle(.segmented)
                }
            }
            Section {
                Button(action: search) {
                    HStack {
                        Spacer()
                        if searching { ProgressView() } else { Text("Search").font(.system(size: 17, weight: .semibold)) }
                        Spacer()
                    }
                    .frame(minHeight: 44)
                }
                .disabled(searching || !request.complete)
                .accessibilityIdentifier("conciergeSearch")
                if let error { Text(error).font(Theme.small).foregroundStyle(Theme.red) }
            }
            if let result { answer(result) }
        }
        .navigationTitle(Text(request.kind.title))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: ages) { request.children = ConciergeRequest.ages(ages) }
        .onChange(of: request.depart) { request.keepDatesInOrder() }
        .onChange(of: request.checkin) { request.keepDatesInOrder() }
        .onChange(of: budget) {
            let n = Double(budget.replacingOccurrences(of: ",", with: "."))
            request.budget = n.flatMap { $0 > 0 ? $0 : nil }
            if request.budget == nil { request.budgetPer = "" }
        }
        // Changing anything drops the old answer, so a link never shows an earlier request.
        .onChange(of: request) {
            if request == answered { return }
            result = nil; error = nil
        }
    }

    private func answer(_ result: ConciergeResult) -> some View {
        Section {
            ConciergeAnswer(result: result)
        } footer: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: result.handoff.host)
                Text("You buy and pay on their site.")
            }
        }
    }

    private func place(_ kind: PlaceKind, _ title: LocalizedStringKey, _ value: Binding<String>, id: String) -> some View {
        PlaceField(kind: kind, value: value, service: model.service, title: title, id: id) { shown in
            LabeledContent {
                Group {
                    if let shown { Text(verbatim: shown).foregroundStyle(Theme.ink) } else { Text(kind == .airport ? "City or airport" : "Choose a place").foregroundStyle(Theme.blue) }
                }
                .multilineTextAlignment(.trailing)
            } label: { Text(title).foregroundStyle(Theme.ink) }
        }
    }

    /// A date not said yet is never guessed: it shows a button until the person picks one.
    @ViewBuilder
    private func day(_ title: LocalizedStringKey, _ value: Binding<String>, from: String = Fmt.today(), optional: Bool = false) -> some View {
        let start = Fmt.date(from) ?? Date()
        if let date = Fmt.date(value.wrappedValue) {
            HStack {
                DatePicker(title, selection: Binding(get: { date }, set: { value.wrappedValue = Fmt.ymd($0) }), in: start..., displayedComponents: .date)
                    .environment(\.timeZone, Fmt.calendar.timeZone)
                    .environment(\.calendar, Fmt.calendar)
                if optional {
                    Button { value.wrappedValue = "" } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }
                        .buttonStyle(.borderless).foregroundStyle(Theme.muted)
                        .accessibilityLabel(Text("Remove date"))
                }
            }
        } else {
            LabeledContent {
                Button("Choose a date") { value.wrappedValue = Fmt.ymd(start) }.buttonStyle(.borderless)
            } label: { Text(title) }
        }
    }

    private func search() {
        guard let trip = model.full?.trip, !searching else { return }
        searching = true
        error = nil
        let asked = request
        Task {
            defer { searching = false }
            do {
                let found = try await model.service.conciergeSearch(trip: trip.id, request: asked)
                // The airports as they were understood, so the form says what the prices are for.
                var said = asked
                if let r = found.request, asked.kind == .flights {
                    if !r.origin.isEmpty { said.origin = r.origin }
                    if !r.destination.isEmpty { said.destination = r.destination }
                }
                // Changed while it was searching (the form finding the same airports itself doesn't count): not its answer.
                guard request == asked || request == said else { return }
                answered = said
                request = said
                result = found
            } catch { self.error = PlanWords.text(error) }
        }
    }
}

/// What a search found, for the Concierge and Explore flights: prices with what they leave out, or why there are none,
/// and one button to the travel site.
struct ConciergeAnswer: View {
    @Environment(\.openURL) private var openURL
    var result: ConciergeResult

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let none = result.noPrices {
                Group {
                    switch none {
                    case .tooMany: Text("We can show prices for up to 9 travellers. For a bigger group, search on \(site).")
                    case .unavailable: Text("Live prices aren’t available right now. Open \(site) with your search filled in.")
                    case .noneFound: Text("We found no flights for this search. Try other dates, or look on \(site).")
                    case .notCovered: Text("See prices on \(site), with your search filled in.")
                    }
                }
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("conciergeNoPrices")
            } else {
                ForEach(result.offers) { offer in
                    row(offer)
                    Divider()
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Totals for everyone travelling.")
                    if let read { Text(verbatim: read) }
                    ForEach(result.priceNotes ?? [], id: \.self) { note in
                        switch note {
                        case "children_as_adults": Text("Children are priced as adults here, so the final price may be lower. Enter their ages on the site.")
                        case "bags_extra": Text("Checked bags aren't included in these prices.")
                        default: EmptyView()
                        }
                    }
                }
                .font(Theme.small).foregroundStyle(Theme.muted)
            }
            if !result.handoff.leftOut.isEmpty {
                Text("Set these on the site: \(result.handoff.leftOut.map(name).formatted(.list(type: .and))).")
                    .font(Theme.small).foregroundStyle(Theme.muted)
            }
            if let url = result.handoff.link {
                Button { openURL(url) } label: {
                    Label { if result.offers.isEmpty { Text("Open \(site)") } else { Text("See these flights on \(site)") } } icon: { Image(systemName: "arrow.up.right") }
                        .fontWeight(.semibold).multilineTextAlignment(.leading)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                // Its own button inside a form's row, which would otherwise be tappable everywhere.
                .buttonStyle(.borderless)
                .accessibilityIdentifier("conciergeOpen")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var site: String { result.handoff.site }

    /// Where the prices are from and when they were read.
    private var read: String? {
        guard let source = result.source else { return nil }
        guard let at = result.offers.first?.checkedDate?.formatted(date: .abbreviated, time: .shortened) else { return source }
        return String(localized: "\(source), checked \(at)")
    }

    /// One price. Not a link: the site only opens at the search, never at this flight.
    private func row(_ offer: ConciergeOffer) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: offer.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(offer.total, format: .currency(code: offer.currency)).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("conciergeOffer")
    }

    private func name(_ leftOut: String) -> String {
        switch leftOut {
        case "travellers": String(localized: "Travellers")
        case "bags": String(localized: "Checked bag")
        default: String(localized: "Budget")
        }
    }
}
