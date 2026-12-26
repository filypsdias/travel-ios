import SwiftUI
import TravelKit

// Shared expenses on the phone (travel #176): each person's balance, who pays whom, settle-ups written down by hand, and
// the trip's split settings. The words and the sums are the web's (web/src/trip/Split.tsx). Nothing here moves money.

/// Someone's initials on their own colour, the same one everywhere on this screen.
struct SplitAvatar: View {
    var name: String
    var index: Int
    var size: CGFloat = 34
    static let colors: [UInt32] = [0x0A84FF, 0xFF7A45, 0x34C759, 0xAF52DE, 0xFF2D55, 0x5AC8FA, 0xFF9F0A, 0x8E8E93]
    var body: some View {
        Text(verbatim: name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased())
            .font(.system(size: size * 0.38, weight: .bold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hex: Self.colors[index % Self.colors.count]), in: .circle)
            .accessibilityHidden(true)
    }
}

/// Splitting is off: what it does, and Set up (the owner turns it on).
struct SplitOffer: View {
    var setUp: () -> Void
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "person.2.fill").foregroundStyle(Theme.blue).frame(width: 40, height: 40).background(Theme.soft, in: .circle).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Split expenses").font(Theme.title).foregroundStyle(Theme.ink)
                Text("Track who paid what and who owes whom, in \(Fmt.currency).").font(Theme.small).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            Button("Set up", action: setUp).buttonStyle(.borderedProminent).buttonBorderShape(.capsule).accessibilityIdentifier("splitSetUp")
        }
        .card(radius: Theme.rLg)
    }
}

struct BalancesView: View {
    @Environment(TripModel.self) private var model
    var split: SplitInfo
    var me: Int?
    var spent: Double
    var count: Int
    var openSettings: () -> Void
    @State private var settling: SplitTransfer?
    @State private var paying: SplitTransfer?
    @State private var editingKey = false
    /// What to open once the Pix sheet has closed: two sheets can't be up at once.
    @State private var next: AfterPix?
    private enum AfterPix { case key, record(SplitTransfer) }
    /// Pix only moves reais, and only the two people of a balance see its code.
    var pixMe: SplitPerson? { Fmt.currency == "BRL" ? split.people.first { $0.userId != nil && $0.userId == me } : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Balances").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
                    Spacer()
                    Button { openSettings() } label: { Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44) }
                        .accessibilityLabel("Expense settings").accessibilityIdentifier("splitSettings")
                }
                Group {
                    if let mine = split.people.first(where: { $0.userId != nil && $0.userId == me }) {
                        Text("Your share \(Fmt.money(mine.share)) · you paid \(Fmt.money(mine.paid))")
                    } else { Text("The group spent \(Fmt.money(spent))") }
                }
                .font(Theme.small).foregroundStyle(Theme.muted)
                VStack(spacing: 0) { ForEach(Array(split.people.enumerated()), id: \.element.id) { i, p in person(p, i) } }
                if split.unassigned > 0 {
                    Label("\(split.unassigned) expenses have nobody as payer, so they're left out. Open them to say who paid.", systemImage: "exclamationmark.circle")
                        .font(Theme.small).foregroundStyle(Theme.ink)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: 0xF5A524).opacity(0.14), in: .rect(cornerRadius: 12))
                }
            }
            .card(radius: Theme.rLg)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Who pays whom").font(Theme.title).foregroundStyle(Theme.ink)
                    Spacer()
                    ShareLink(item: summary) { Label("Share", systemImage: "square.and.arrow.up").font(.system(size: 15, weight: .medium)) }
                        .accessibilityIdentifier("shareBalances")
                }
                if split.transfers.isEmpty {
                    Label("Everyone is even.", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.green).padding(.vertical, 8).accessibilityIdentifier("allEven")
                }
                ForEach(split.transfers) { x in
                    transfer(x)
                    if let mine = pixMe, x.from == mine.id || x.to == mine.id { pixButton(x, owes: x.from == mine.id) }
                }
                if pixMe != nil { pixKeyRow }
            }
            .card(radius: Theme.rLg)

            if !split.settlements.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Settle-ups").font(Theme.title).foregroundStyle(Theme.ink)
                    ForEach(split.settlements) { x in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(split.name(x.fromId)) paid \(split.name(x.toId))").foregroundStyle(Theme.ink)
                                Text(verbatim: "\(Fmt.money(x.amount)) · \(Fmt.short(x.date))").font(Theme.small).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            if model.canEdit {
                                Button("Undo") { Task { await model.undoSettlement(x.id) } }
                                    .buttonStyle(.bordered).buttonBorderShape(.capsule).accessibilityIdentifier("undoSettle-\(x.id)")
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
                .card(radius: Theme.rLg)
            }
        }
        .sheet(item: $settling) { x in SettleSheet(split: split, transfer: x).environment(model) }
        .sheet(item: $paying, onDismiss: afterPix) { x in
            PixPaySheet(split: split, transfer: x, openKey: { next = .key }, record: { next = .record($0) }).environment(model)
        }
        .sheet(isPresented: $editingKey) { PixKeySheet().environment(model) }
    }

    func afterPix() {
        switch next {
        case .key: editingKey = true
        case .record(let x): settling = x
        case nil: break
        }
        next = nil
    }

    @ViewBuilder func pixButton(_ x: SplitTransfer, owes: Bool) -> some View {
        let label = Label(owes ? String(localized: "Pay with Pix") : String(localized: "Show my code"), systemImage: "qrcode").frame(maxWidth: .infinity)
        Button { paying = x } label: { label }
            .buttonStyle(.bordered).buttonBorderShape(.capsule).accessibilityIdentifier("pix-\(x.id)")
    }

    var pixKeyRow: some View {
        Button { editingKey = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "key.fill").foregroundStyle(Theme.blue).frame(width: 34, height: 34).background(Theme.blue.opacity(0.12), in: .circle).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your Pix key").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                    Text("So the people who owe you can pay you.").font(Theme.small).foregroundStyle(Theme.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            .padding(.vertical, 6).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityIdentifier("pixKey")
    }

    func person(_ p: SplitPerson, _ i: Int) -> some View {
        let even = abs(p.balance) < 0.005, owes = p.balance < 0
        return HStack(spacing: 12) {
            SplitAvatar(name: p.name, index: i)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: p.name).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink)
                Group {
                    if p.splitOut && p.paid == 0 && p.share == 0 { Text("Left out by default") }
                    else { Text("Paid \(Fmt.money(p.paid)) · share \(Fmt.money(p.share))") }
                }
                .font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: even ? Fmt.money(0) : (owes ? "−" : "+") + Fmt.money(abs(p.balance)))
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(even ? Theme.muted : owes ? Theme.red : Theme.green)
                if !even { (owes ? Text("owes") : Text("is owed")).font(.system(size: 12)).foregroundStyle(Theme.muted) }
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("balance-\(p.id)")
    }

    func transfer(_ x: SplitTransfer) -> some View {
        HStack(spacing: 8) {
            SplitAvatar(name: split.name(x.from), index: index(x.from), size: 28)
            Image(systemName: "arrow.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true)
            SplitAvatar(name: split.name(x.to), index: index(x.to), size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(split.name(x.from)) owes \(split.name(x.to))").font(Theme.small).foregroundStyle(Theme.muted)
                Text(Fmt.money(x.amount)).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
            }
            Spacer(minLength: 0)
            if model.canEdit {
                Button("Settle up") { settling = x }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).accessibilityIdentifier("settle-\(x.id)")
            }
        }
        .padding(.vertical, 6)
    }

    func index(_ id: Int) -> Int { split.people.firstIndex { $0.id == id } ?? 0 }

    /// Names and amounts only: no receipts, notes or card details.
    var summary: String {
        var lines = ["\(model.trip?.title ?? "") · \(String(localized: "group expenses"))", String(localized: "Total: \(Fmt.money(spent)) · \(count) expenses"), ""]
        if split.transfers.isEmpty { lines.append(String(localized: "Everyone is even.")) } else {
            lines.append(String(localized: "Who pays whom") + ":")
            lines += split.transfers.map { "• \(split.name($0.from)) → \(split.name($0.to)): \(Fmt.money($0.amount))" }
        }
        return lines.joined(separator: "\n")
    }
}

/// "Did Maria pay Alex?": writes a payment made outside the app down. Undone under Balances.
struct SettleSheet: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var split: SplitInfo
    var transfer: SplitTransfer
    @State private var amount: String
    @State private var date = Date()
    @State private var saving = false
    @State private var once = UUID().uuidString
    /// The balance on screen. The server doesn't record against another one, so nobody pays or records twice by accident.
    @State private var seen: Double
    @State private var changed: (before: Double, now: Double)?

    init(split: SplitInfo, transfer: SplitTransfer) {
        self.split = split; self.transfer = transfer
        _amount = State(initialValue: Amount.input(transfer.amount))
        _seen = State(initialValue: transfer.amount)
    }
    var value: Double? { Amount.parse(amount).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Paid by") { Text(verbatim: split.name(transfer.from)) }
                    LabeledContent("Paid to") { Text(verbatim: split.name(transfer.to)) }
                    LabeledContent("Amount paid") {
                        TextField("Amount paid", text: $amount).keyboardType(.decimalPad).multilineTextAlignment(.trailing).accessibilityIdentifier("settleAmount")
                    }
                    if value == nil && !amount.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text("Enter an amount like 1850.50 or 1,850.50.").font(.footnote).foregroundStyle(Theme.red).accessibilityIdentifier("settleInvalid")
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date).environment(\.timeZone, Fmt.tz)
                } header: {
                    Text("Did \(split.name(transfer.from)) pay \(split.name(transfer.to))?").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink).textCase(nil)
                } footer: {
                    Text("This only records that the debt was paid outside the app (cash, transfer…). No money goes through the app.")
                }
                if let changed {
                    Section {
                        Label("This balance was \(Fmt.money(changed.before)) and is now \(Fmt.money(changed.now)). If you've already paid, record the amount you really sent. If not, check before you send anything.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(Theme.small).foregroundStyle(Theme.ink).accessibilityIdentifier("settleChanged")
                    }
                    .listRowBackground(Color(hex: 0xF5A524).opacity(0.14))
                }
                Section {
                    Button { save() } label: {
                        HStack { Spacer(); if saving { ProgressView() } else { Text("Mark as settled").fontWeight(.semibold) }; Spacer() }
                    }
                    .disabled(value == nil || saving)
                    .accessibilityIdentifier("markSettled")
                } footer: { Text("You can undo this later under Balances → Settle-ups.") + Text(verbatim: " ") + Text("Undoing here doesn't reverse a bank transfer.") }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .keyboardDone()
        }
        .presentationDetents([.medium, .large])
    }

    func save() {
        guard let value, !saving else { return }
        saving = true
        Task {
            let r = await model.settle(["from_id": .number(Double(transfer.from)), "to_id": .number(Double(transfer.to)), "amount": .number(value),
                                         "date": .string(Fmt.ymd(date)), "once": .string(once)], seen: seen)
            saving = false
            if r.ok { dismiss() } else if let now = r.now { withAnimation(Theme.spring) { changed = (seen, now); seen = now } }
        }
    }
}

extension SplitMode {
    var label: LocalizedStringKey {
        switch self {
        case .equal: "Equally"
        case .shares: "By shares"
        case .exact: "Amounts"
        case .me: "Just me"
        }
    }
}

/// The split part of the expense form: payer, way of splitting, each person's part, and who will owe whom.
struct SplitEditor: View {
    var info: SplitInfo
    var me: Int?
    @Binding var draft: SplitDraft
    var amount: Double
    var currency: String

    var body: some View {
        let parts = draft.parts(amount, currency)
        Section {
            Picker("Paid by", selection: $draft.paidBy) {
                Text("Nobody yet").tag(Int?.none)
                ForEach(info.people) { p in
                    (p.userId != nil && p.userId == me ? Text("\(p.name) (you)") : Text(verbatim: p.name)).tag(Int?.some(p.id))
                }
            }
            .accessibilityIdentifier("splitPayer")
            Picker("Split", selection: $draft.mode.animation(Theme.spring)) {
                ForEach(SplitMode.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            .accessibilityIdentifier("splitMode")
            if draft.mode != .me {
                ForEach(Array(info.people.enumerated()), id: \.element.id) { i, p in person(p, i, parts[p.id]) }
            }
        } header: { Text("Split") } footer: { note }

        if let payer = draft.paidBy, amount > 0, draft.problem(amount, currency) == nil {
            let owed = info.people.filter { $0.id != payer && (parts[$0.id] ?? 0) > 0 }
            if !owed.isEmpty {
                Section {
                    ForEach(owed) { p in
                        LabeledContent { Text(Fmt.money(parts[p.id], currency)).fontWeight(.semibold).foregroundStyle(Theme.ink) } label: {
                            Text("\(p.name) owes \(info.name(payer))")
                        }
                        .accessibilityIdentifier("owes-\(p.id)")
                    }
                } footer: { Text("For this expense. No money moves when you save.") }
            }
        }
    }

    @ViewBuilder func person(_ p: SplitPerson, _ i: Int, _ part: Double?) -> some View {
        switch draft.mode {
        case .equal:
            let on = draft.picks.contains(p.id)
            Button { if on { draft.picks.remove(p.id) } else { draft.picks.insert(p.id) } } label: {
                HStack(spacing: 12) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(on ? Theme.blue : Theme.muted)
                    name(p, on: on)
                    Spacer()
                    value(on ? part : nil)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? [.isSelected] : [])
            .accessibilityIdentifier("splitWith-\(p.id)")
        case .shares:
            let w = draft.weights[p.id] ?? 0
            Stepper(value: Binding(get: { draft.weights[p.id] ?? 0 }, set: { draft.weights[p.id] = $0 }), in: 0...100, step: 0.5) {
                HStack {
                    name(p, on: w > 0)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(verbatim: Self.weight(w)).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                        value(w > 0 ? part : nil).font(.system(size: 13))
                    }
                }
            }
            .accessibilityIdentifier("splitShares-\(p.id)")
        case .exact:
            LabeledContent {
                TextField(text: Binding(get: { draft.exact[p.id] ?? "" }, set: { draft.exact[p.id] = $0 }), prompt: Text(verbatim: Fmt.currencySymbol(currency))) { Text(verbatim: p.name) }
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    .accessibilityIdentifier("splitExact-\(p.id)")
            } label: { name(p, on: part != nil) }
            if let typed = draft.exact[p.id], !typed.trimmingCharacters(in: .whitespaces).isEmpty, Amount.parse(typed) == nil {
                Text("Enter an amount like 1850.50 or 1,850.50.").font(.footnote).foregroundStyle(Theme.red).accessibilityIdentifier("splitInvalid-\(p.id)")
            }
        case .me: EmptyView()
        }
    }

    func name(_ p: SplitPerson, on: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: p.name).foregroundStyle(on ? Theme.ink : Theme.muted)
            if p.splitOut && !on { Text("Left out by default").font(.system(size: 12)).foregroundStyle(Theme.muted) }
        }
    }
    func value(_ v: Double?) -> some View { Text(verbatim: v.map { Fmt.money($0, currency) } ?? "—").foregroundStyle(v == nil ? Theme.muted : Theme.blue).monospacedDigit() }
    static func weight(_ w: Double) -> String { w.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(w))" : w < 1 ? "½" : "\(Int(w))½" }

    @ViewBuilder var note: some View {
        let left = draft.left(amount, currency)
        switch draft.problem(amount, currency) {
        case .needPayer: Text("Say who paid.").foregroundStyle(Theme.red)
        case .needPeople: Text("Pick at least one person to share it.").foregroundStyle(Theme.red)
        case .mustAdd where left > 0: Text("\(Fmt.money(left, currency)) still to assign.").foregroundStyle(Theme.red).accessibilityIdentifier("splitLeft")
        case .mustAdd: Text("\(Fmt.money(-left, currency)) over the total.").foregroundStyle(Theme.red).accessibilityIdentifier("splitLeft")
        case nil:
            switch draft.mode {
            case .me: Text("Only the payer's share: nobody owes anything for it.")
            case .exact: Text("The amounts add up to the total.")
            default: Text("Leftover cents go to whoever paid.")
            }
        }
    }
}

/// One expense: what it was, who paid and everyone's part. Editors change or delete it from here.
struct ExpenseDetail: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var id: Int
    var me: Int?
    @State private var editing = false
    @State private var asking = false

    var body: some View {
        NavigationStack {
            if let b = model.budget, let e = b.expenses.first(where: { $0.id == id }) {
                List {
                    if !model.canEdit {
                        Label { VStack(alignment: .leading) { Text("View only").fontWeight(.semibold); Text("An editor can change expenses.").font(Theme.small) } } icon: { Image(systemName: "eye") }
                            .foregroundStyle(Theme.blue).listRowBackground(Theme.soft)
                    }
                    Section {
                        LabeledContent("Amount") { Text(e.inTrip).fontWeight(.semibold).foregroundStyle(Theme.ink) }
                        if e.currency != (b.currency ?? Fmt.currency) { LabeledContent("Original amount") { Text(Fmt.money(e.amount, e.currency)) } }
                        LabeledContent("Date") { Text(Fmt.short(e.date)) }
                        LabeledContent("Category") { Text(BudgetView.label(e.category).0) }
                        if let p = BudgetView.payment(e.payment) { LabeledContent("Paid with") { Text(p) } }
                        if let n = e.notes, !n.isEmpty { LabeledContent("Notes") { Text(verbatim: n) } }
                    }
                    if let split = b.split, split.on {
                        let payer = e.shared(in: split).payer
                        Section("Split") {
                            LabeledContent("Paid by") { if let payer { Text(verbatim: split.name(payer)) } else { Text("Nobody yet") } }
                            if payer != nil {
                                ForEach(e.parts(in: split, currency: b.currency ?? Fmt.currency), id: \.id) { p in
                                    LabeledContent { Text(Fmt.money(p.amount)) } label: { Text(verbatim: split.name(p.id)) }
                                }
                            }
                        }
                    }
                    if model.canEdit {
                        Button("Delete expense", role: .destructive) { asking = true }
                            .accessibilityIdentifier("deleteExpense")
                            .confirmationDialog("Delete “\(e.title)”?", isPresented: $asking, titleVisibility: .visible) {
                                Button("Delete", role: .destructive) { Task { await model.deleteExpense(id); dismiss() } }.accessibilityIdentifier("confirmDeleteExpense")
                            }
                    }
                }
                .navigationTitle(Text(verbatim: e.title)).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                    if model.canEdit { ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true }.accessibilityIdentifier("editExpense") } }
                }
                .sheet(isPresented: $editing) { ExpenseForm(expense: e, me: me).environment(model) }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Splitting on or off and how new expenses start (the owner), who's left out by default and a new traveller (editors).
struct SplitSettings: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var on = true
    @State private var mode = SplitMode.equal
    @State private var out: Set<Int> = []
    @State private var name = ""
    @State private var busy = false
    @State private var ready = false

    var split: SplitInfo? { model.budget?.split }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Split expenses in this trip", isOn: $on.animation(Theme.spring)).disabled(!model.isOwner).accessibilityIdentifier("splitOn")
                    if on {
                        Picker("New expenses split", selection: $mode) { ForEach(SplitMode.allCases, id: \.self) { Text($0.label).tag($0) } }.disabled(!model.isOwner)
                    }
                } footer: {
                    if !model.isOwner { Text("Only the trip owner can turn splitting on or off.") }
                    else if on && split?.on == false { Text("Turning this on counts earlier expenses as paid by whoever added them and split equally. You can edit any of them.") }
                }
                if on, let split {
                    Section {
                        ForEach(split.people) { p in
                            Toggle(isOn: Binding(get: { out.contains(p.id) }, set: { if $0 { out.insert(p.id) } else { out.remove(p.id) } })) { Text(verbatim: p.name) }
                                .disabled(!model.canEdit).accessibilityIdentifier("leftOut-\(p.id)")
                        }
                    } header: { Text("Left out by default") } footer: { Text("For example small kids. You can still add them to any expense.") }
                    if model.canEdit {
                        Section("Add traveller") {
                            HStack {
                                TextField("Traveller's name", text: $name).submitLabel(.done).onSubmit(add).accessibilityIdentifier("splitNewName")
                                Button("Add", action: add).disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Expense settings").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(busy || !model.canEdit).accessibilityIdentifier("saveSplit") }
            }
        }
        .onAppear {
            guard !ready, let split else { return }
            on = split.on || model.isOwner // opened from "Set up": turned on already, saved with Save
            mode = split.mode; out = Set(split.people.filter(\.splitOut).map(\.id)); ready = true
        }
    }

    func add() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !busy else { return }
        busy = true
        Task {
            if await model.setTravellers({ try await model.service.addTraveller(trip: model.id, name: n, isSelf: false) }) { name = ""; await model.loadBudget() }
            busy = false
        }
    }

    func save() {
        guard let split, !busy else { return }
        busy = true
        Task {
            var ok = true
            for p in split.people where ok && p.splitOut != out.contains(p.id) {
                ok = await model.setTravellers { try await model.service.setTravellerSplitOut(p.id, out.contains(p.id)) }
            }
            if ok, model.isOwner, on != split.on || mode != split.mode { ok = await model.updateTrip(["split_on": .bool(on), "split_mode": .string(mode.rawValue)]) }
            await model.loadBudget()
            busy = false
            if ok { dismiss() }
        }
    }
}
