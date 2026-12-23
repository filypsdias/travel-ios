import SwiftUI
import TravelKit

// MARK: - Checklist & packing

struct ChecklistView: View {
    @Environment(TripModel.self) private var model
    var list: TaskList
    @State private var newTitle = ""
    @State private var reminderFor: TripTask?
    @State private var onlyMe = false
    @State private var wardrobe = false
    @State private var packing = false
    @State private var forecast = false
    @State private var editing: TripTask?
    @FocusState private var adding: Bool

    var body: some View {
        let all = (model.full?.tasks ?? []).filter { $0.list == list }
        let suggested = all.filter(\.isSuggestion), tasks = all.filter(\.counts)
        let open = tasks.filter { !$0.done }, done = tasks.filter(\.done)
        List {
            if model.suggestingTasks {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Suggesting a checklist for this trip…").font(Theme.small).foregroundStyle(Theme.muted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("taskSuggesting")
                }
            }
            if !suggested.isEmpty {
                Section {
                    ForEach(suggested) { SuggestionRow(task: $0) }
                        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                    if model.canEdit && suggested.count > 1 {
                        Button { Task { await model.acceptAll(suggested) } } label: {
                            Label("Accept all", systemImage: "checkmark.circle")
                        }
                        .accessibilityIdentifier("acceptAllTasks")
                    }
                } header: {
                    Label("Suggested by the AI Concierge", systemImage: "sparkles")
                } footer: { Text("Not on the list until you accept. They don't count in the progress.") }
            }
            if !model.isOwner, model.trip != nil {
                Section { AccessChip() }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            if list == .packing {
                Section {
                    entry("Packing for a child", "Quantities by age, days and washes", symbol: "suitcase.fill", color: Theme.orange) { packing = true }
                        .accessibilityIdentifier("packingEntry")
                    entry("Plan outfits for your trip", "What to wear each day, from the weather and your plans", symbol: "tshirt.fill", color: Theme.blue) { wardrobe = true }
                        .accessibilityIdentifier("wardrobeEntry")
                    Button { forecast = true } label: { ForecastRow() }.buttonStyle(.plain).accessibilityIdentifier("forecastEntry")
                }
            }
            if !tasks.isEmpty {
                Section {
                    ProgressView(value: Double(done.count), total: Double(max(1, tasks.count))) {
                        Text("\(done.count) of \(tasks.count) done").font(Theme.small).foregroundStyle(Theme.muted)
                    }
                    .tint(Theme.green)
                    .animation(Theme.spring, value: done.count)
                }
            }
            Section {
                ForEach(open) { row($0) }
                // Everyone can add: a viewer's items are only theirs; owners and editors can keep one to themselves.
                HStack {
                    Image(systemName: "plus.circle.fill").foregroundStyle(Theme.blue).font(.title3)
                    TextField(list == .packing ? "Add something to pack" : "Add a to-do", text: $newTitle)
                        .focused($adding)
                        .submitLabel(.done)
                        .onSubmit { add() }
                        .accessibilityIdentifier("newTask")
                    if model.canEdit {
                        Button { onlyMe.toggle() } label: {
                            Label("Only me", systemImage: onlyMe ? "lock.fill" : "lock.open")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(onlyMe ? Theme.blue : Theme.muted)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(onlyMe ? Theme.soft : Theme.line.opacity(0.5), in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("onlyMe")
                        .accessibilityValue(onlyMe ? "On" : "Off")
                    }
                }
            } footer: {
                if !model.canEdit {
                    Text("What you add here only you can see. Your ticks on the shared list are yours too.")
                } else if onlyMe {
                    Text("New items stay private: only you see them.")
                }
            }
            if !done.isEmpty {
                Section("Done") { ForEach(done) { row($0) } }
            }
            if model.canEdit {
                Section {
                    Button { Task { await model.suggestTasks() } } label: {
                        Label("Suggest with AI", systemImage: "sparkles")
                    }
                    .disabled(model.suggestingTasks)
                    .accessibilityIdentifier("suggestTasks")
                } footer: {
                    if model.nothingNewToSuggest {
                        Text("Nothing new to suggest: your checklist already covers this trip.").accessibilityIdentifier("nothingNew")
                    } else if all.isEmpty {
                        Text("Ideas for this trip from its places, dates and weather: passports, visas, clothes. Nothing is added until you accept.")
                    }
                }
            }
        }
        .animation(Theme.spring, value: all.map(\.done))
        .animation(Theme.spring, value: all.map(\.ai))
        .refreshable { await model.refresh() }
        .task(id: model.trip?.id) { await model.autoSuggestTasks() }
        .overlay(alignment: .bottom) { UndoToast() }
        .sheet(item: $reminderFor) { t in ReminderSheet(task: t).environment(model) }
        .sheet(item: $editing) { TaskSheet(task: $0).environment(model) }
        .sheet(isPresented: $wardrobe) { WardrobeView(trip: model) }
        .sheet(isPresented: $packing) { PackingView(trip: model) }
        .sheet(isPresented: $forecast) { ForecastView().environment(model) }
    }

    private func entry(_ title: LocalizedStringKey, _ text: LocalizedStringKey, symbol: String, color: Color, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(color)
                    .frame(width: 40, height: 40)
                    .background(color.opacity(0.12), in: .rect(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.body.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(text).font(Theme.small).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    func add() {
        let t = newTitle.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        newTitle = ""
        Task { await model.addTask(t, list: list, onlyMe: model.canEdit && onlyMe); adding = true }
    }

    func row(_ t: TripTask) -> some View {
        HStack(spacing: 12) {
            Button { Task { await model.toggle(task: t) } } label: {
                Image(systemName: t.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24))
                    .foregroundStyle(t.done ? Theme.green : Theme.line)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.success, trigger: t.done) { _, new in new }
            .accessibilityIdentifier("task-\(t.id)")
            if model.canChange(t) {
                Button { editing = t } label: { words(t) }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Edit"))
                    .accessibilityIdentifier("editTask-\(t.id)")
            } else { words(t) }
        }
        .swipeActions {
            if model.canChange(t) {
                Button(role: .destructive) { Task { await model.deleteTask(t.id) } } label: { Label("Delete", systemImage: "trash") }
                Button { reminderFor = t } label: { Label("Remind", systemImage: "bell") }.tint(Theme.blue)
                Button { editing = t } label: { Label("Edit", systemImage: "pencil") }.tint(Theme.muted)
            }
        }
    }

    private func words(_ t: TripTask) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(verbatim: t.title).strikethrough(t.done).foregroundStyle(t.done ? Theme.muted : Theme.ink)
                if t.isPrivate { OnlyYouBadge() }
            }
            if let g = t.goalId, let goal = model.goal(g) { GoalTag(title: goal.title) }
            HStack(spacing: 8) {
                if let d = t.dueDate { Label("Due \(Fmt.short(d))", systemImage: "calendar") }
                if let r = t.remindDate { Label("\(Fmt.short(r)) \(Fmt.time(t.remindTime))", systemImage: "bell.fill").foregroundStyle(Theme.blue) }
                if let i = t.itemTitle { Label(i, systemImage: "link") }
            }
            .font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}

struct ReminderSheet: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var task: TripTask
    @State private var date = Date().addingTimeInterval(3600)
    @State private var denied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Remind me", selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.graphical)
                        .environment(\.timeZone, Fmt.tz)
                } footer: { Text("Times are in your phone's time zone. The reminder is also saved on the website.") }
                if denied { Text("Notifications are off for Tripola. Turn them on in Settings → Apps → Tripola.").foregroundStyle(Theme.orange) }
                if task.remindDate != nil {
                    Button("Remove reminder", role: .destructive) {
                        Task { await model.updateTask(task.id, ["remind_date": .null, "remind_time": .null]); dismiss() }
                    }
                }
            }
            .navigationTitle(task.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            if !(await Reminders.requestAccess()) { denied = true }
                            let hm = DateFormatter(); hm.timeZone = Fmt.tz; hm.dateFormat = "HH:mm"
                            await model.updateTask(task.id, ["remind_date": .string(Fmt.ymd(date)), "remind_time": .string(hm.string(from: date)), "remind_tz": .string(Fmt.tz.identifier)])
                            if !denied { dismiss() }
                        }
                    }
                }
            }
            .onAppear { if let d = Reminders.fireDate(task) { date = d } }
        }
        .presentationDetents([.large])
    }
}

// MARK: - Shopping

struct ShoppingView: View {
    @Environment(TripModel.self) private var model
    @State private var adding = false
    /// nil: all lists; 0: the general list; otherwise a named list.
    @State private var listFilter: Int?
    @State private var naming = false
    @State private var newList = ""

    var body: some View {
        let all = model.full?.shopping ?? []
        let suggested = all.filter(\.isSuggestion)
        let items = all.filter { $0.counts && inFilter($0) }
        let lists = model.full?.shopLists ?? []
        let goals = model.goals.filter { $0.kind == .shopping && !$0.isWorking }
        List {
            if !model.isOwner, model.trip != nil {
                Section { AccessChip() }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("All", nil, count: all.filter(\.counts).count, label: String(localized: "All"))
                        chip("General", 0, count: all.filter { $0.counts && $0.listId == nil }.count, label: String(localized: "General"))
                        ForEach(lists) { l in
                            chip(l.name, l.id, count: all.filter { $0.counts && $0.listId == l.id }.count)
                                .contextMenu {
                                    if model.canEdit {
                                        Button(role: .destructive) { Task { await model.deleteList(l.id); if listFilter == l.id { listFilter = nil } } } label: {
                                            Label("Delete list (items move to General)", systemImage: "trash")
                                        }
                                    }
                                }
                        }
                        if model.canEdit {
                            Button { newList = ""; naming = true } label: {
                                Label("New list", systemImage: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.blue)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .overlay(Capsule().stroke(Theme.blue.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                            }
                            .buttonStyle(.press)
                            .accessibilityIdentifier("newList")
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 4)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            ForEach(goals) { g in
                if g.prefs.budgetBrl != nil || g.totals.bagKg > 0 {
                    Section { GoalMeters(goal: g, compact: true) }
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
            }
            if !suggested.isEmpty {
                Section {
                    ForEach(suggested) { SuggestionRow(shop: $0) }
                        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                } header: {
                    Label("Suggested by the AI Concierge", systemImage: "sparkles")
                } footer: { Text("Not on the list until you accept. They stay out of the totals.") }
            }
            if items.isEmpty && suggested.isEmpty { EmptyState(symbol: "bag", title: "Nothing to buy yet", text: "Add things to buy before or during the trip.") }
            if !model.canEdit {
                Text("What you add here only you can see, and it stays out of the trip's budget.")
                    .font(Theme.small).foregroundStyle(Theme.muted)
            }
            Section {
                ForEach(items.sorted { !$0.bought && $1.bought }) { s in row(s, lists) }
            }
        }
        .animation(Theme.spring, value: all)
        .refreshable { await model.refresh() }
        .toolbar { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityIdentifier("addShopping") }
        .sheet(isPresented: $adding) { ShopForm(listId: listFilter == 0 ? nil : listFilter).environment(model) }
        .alert("New list", isPresented: $naming) {
            TextField("Grandma's list", text: $newList).accessibilityIdentifier("listName")
            Button("Cancel", role: .cancel) {}
            Button("Add") { Task { if let id = await model.addList(newList) { listFilter = id } } }
        } message: { Text("For someone's own wishes, or a store.") }
        .overlay(alignment: .bottom) { UndoToast() }
    }

    func inFilter(_ s: ShopItem) -> Bool {
        switch listFilter { case nil: true; case 0: s.listId == nil; case let id?: s.listId == id }
    }

    func chip(_ name: String, _ id: Int?, count: Int, label: String? = nil) -> some View {
        let on = listFilter == id
        return Button { withAnimation(Theme.spring) { listFilter = id } } label: {
            HStack(spacing: 6) {
                Text(label ?? name).font(.system(size: 14, weight: .semibold))
                Text("\(count)").font(.system(size: 12, weight: .bold)).foregroundStyle(on ? Theme.blue : Theme.muted)
                    .padding(.horizontal, 6).padding(.vertical, 1).background(on ? .white : Theme.line, in: .capsule)
            }
            .foregroundStyle(on ? .white : Theme.ink)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(on ? Theme.blue : .white, in: .capsule)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("list-\(name)")
    }

    func row(_ s: ShopItem, _ lists: [ShopList]) -> some View {
        HStack(spacing: 12) {
            Button { Task { await model.toggle(shop: s) } } label: {
                Image(systemName: s.bought ? "checkmark.circle.fill" : "circle").font(.system(size: 24))
                    .foregroundStyle(s.bought ? Theme.green : Theme.line)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .disabled(!model.canChange(s))
            .accessibilityIdentifier("shop-\(s.id)")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(s.title).strikethrough(s.bought).foregroundStyle(Theme.ink)
                    if s.isPrivate { OnlyYouBadge() }
                }
                Text([s.store, s.who.map { String(localized: "for \($0)") }, (s.qty ?? 1) > 1 ? "×\(s.qty!)" : nil, s.weightKg.map { Fmt.kg($0 * Double(s.qty ?? 1)) },
                      listFilter == nil ? s.listId.flatMap { id in lists.first { $0.id == id }?.name } : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                if let g = s.goalId, let goal = model.goal(g) { GoalTag(title: goal.title) }
            }
            Spacer()
            if let p = s.price { Text(Fmt.money(p, s.currency)).font(.system(size: 15, weight: .medium)) }
            if let u = s.url, let url = URL(string: u) { Link(destination: url) { Image(systemName: "safari") } }
        }
        .swipeActions {
            if model.canChange(s) { Button(role: .destructive) { Task { await model.deleteShopping(s.id) } } label: { Label("Delete", systemImage: "trash") } }
        }
        .contextMenu {
            if model.canChange(s) {
                Menu("Move to list") {
                    Button("General") { Task { await model.setShopping(s.id, ["list_id": .null]) } }
                    ForEach(lists) { l in Button(l.name) { Task { await model.setShopping(s.id, ["list_id": .number(Double(l.id))]) } } }
                }
            }
        }
    }
}

struct ShopForm: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var store = ""
    @State private var url = ""
    @State private var who = ""
    @State private var price = ""
    @State private var currency = Fmt.currency
    @State private var qty = 1
    @State private var onlyMe = false
    @State var listId: Int?
    @State private var weight = ""
    /// Reading the pasted link's page; what it gave is replaced by the next link's, what was typed isn't.
    @State private var reading = false
    @State private var unread: String?
    @State private var tries = 0
    @State private var filled = ShopLink()
    /// QA B4: "1,850.50" is 1850.50, not 1.85.
    var badPrice: Bool { !price.trimmingCharacters(in: .whitespaces).isEmpty && Amount.parse(price) == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Link (optional)", text: $url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityIdentifier("shopLink")
                        if reading { ProgressView().controlSize(.small) }
                    }
                    if let unread {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(unread).font(.footnote).foregroundStyle(Theme.muted)
                            Button("Try again") { tries += 1 }.font(.footnote.weight(.semibold)).frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("shopLinkFailed")
                    }
                } footer: { Text("Paste a store's link to fill in the name, store and price.") }
                TextField("What to buy", text: $title).accessibilityIdentifier("shopTitle")
                TextField("Store", text: $store)
                TextField("For whom", text: $who)
                HStack {
                    TextField("Price", text: $price).keyboardType(.decimalPad).accessibilityIdentifier("shopPrice")
                    CurrencyPicker(selection: $currency)
                }
                if badPrice { Text("Enter an amount like 1850.50 or 1,850.50.").font(.footnote).foregroundStyle(Theme.red).accessibilityIdentifier("shopPriceInvalid") }
                Stepper("Quantity: \(qty)", value: $qty, in: 1...99)
                if !(model.full?.shopLists ?? []).isEmpty {
                    Picker("List", selection: $listId) {
                        Text("General").tag(Int?.none)
                        ForEach(model.full?.shopLists ?? []) { l in Text(l.name).tag(Int?.some(l.id)) }
                    }
                }
                HStack {
                    Text("Weight")
                    TextField("For the luggage meter", text: $weight).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    Text("kg").foregroundStyle(Theme.muted)
                }
                Section {
                    if model.canEdit {
                        Toggle("Only me", isOn: $onlyMe)
                    } else {
                        Label("Only you", systemImage: "lock.fill").foregroundStyle(Theme.muted)
                    }
                } footer: {
                    Text(model.canEdit && !onlyMe ? "Everyone on the trip sees it, and its price counts in the budget once bought." : "Only you see it, and it stays out of the trip's budget.")
                }
            }
            .navigationTitle("Add to shopping").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        Task {
                            let ok = await model.addShopping(["title": .string(title), "store": .text(store), "url": .text(url), "who": .text(who),
                                                              "price": .num(Amount.parse(price)), "currency": .string(currency), "qty": .number(Double(qty)), "private": .bool(!model.canEdit || onlyMe),
                                                              "list_id": .num(listId.map(Double.init)), "weight_kg": .num(Amount.parse(weight))])
                            if ok { dismiss() }
                        }
                    }
                    .disabled(title.isEmpty || badPrice)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task(id: "\(tries) \(ShopLink.address(url) ?? "")") { await read() }
    }

    private func read() async {
        unread = nil; reading = false
        guard let link = ShopLink.address(url) else { return }
        // Still typing: wait for the whole address.
        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        reading = true
        defer { if !Task.isCancelled { reading = false } }
        do {
            let p = try await model.service.previewLink(link)
            guard !Task.isCancelled else { return }
            fill(p)
            if p.price == nil { unread = String(localized: "The store doesn't show the price. Type it here.") }
        } catch {
            guard !Task.isCancelled else { return }
            unread = error.localizedDescription
        }
    }

    /// Fills what's empty or came from the link before; what the person typed stays.
    private func fill(_ p: ShopLink) {
        if let t = p.title, !t.isEmpty, title.isEmpty || title == filled.title { title = t }
        if let s = p.store, !s.isEmpty, store.isEmpty || store == filled.store { store = s }
        if price.isEmpty || price == Amount.input(filled.price) {
            price = Amount.input(p.price)
            if p.price != nil, let c = p.currency, Currencies.codes.contains(c) { currency = c }
        }
        filled = p
    }
}

// MARK: - Notes

struct NotesView: View {
    @Environment(TripModel.self) private var model
    @State private var text = ""
    @State private var saved = true

    var body: some View {
        let notes = (model.full?.items ?? []).filter { $0.kind == .note }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TextEditor(text: $text)
                    .frame(minHeight: 220)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .background(.white, in: .rect(cornerRadius: Theme.rLg))
                    .disabled(!model.canEdit)
                    .onChange(of: text) { _, v in saved = v == (model.trip?.notes ?? "") }
                if !notes.isEmpty {
                    SectionTitle(title: "Note plans")
                    ForEach(notes) { n in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(n.title).font(Theme.title)
                            if let t = n.notes { Text(t).font(Theme.body).foregroundStyle(Theme.muted) }
                        }
                        .card()
                    }
                }
            }
            .padding(20)
        }
        .screenBackground()
        .navigationTitle("Notes")
        .toolbar {
            if model.canEdit {
                Button(saved ? "Saved" : "Save") { Task { if await model.updateTrip(["notes": .text(text)]) { saved = true } } }
                    .disabled(saved)
            }
        }
        .onAppear { text = model.trip?.notes ?? "" }
    }
}
