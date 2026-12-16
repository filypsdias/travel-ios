import SwiftUI
import TravelKit

struct MoreView: View {
    @Environment(TripModel.self) private var model
    @Environment(AppModel.self) private var app
    var close: () -> Void
    @State private var cacheSize = 0

    var body: some View {
        if let full = model.full {
            List {
                Section {
                    link("Checklist", id: "Checklist", "checklist", Theme.blue, String(localized: "\(full.tasks.filter { $0.list == .todo && !$0.done }.count) left")) { ChecklistView(list: .todo) }
                    link("Packing", id: "Packing", "suitcase.fill", Color(hex: 0x7A5AF8), "\(full.tasks.filter { $0.list == .packing && $0.done }.count)/\(full.tasks.filter { $0.list == .packing }.count)") { ChecklistView(list: .packing) }
                    link("Budget", id: "Budget", "brazilianrealsign.circle.fill", Theme.green, model.budget.map { Fmt.money($0.totalSpent ?? 0) } ?? "") { BudgetView() }
                    link("Shopping", id: "Shopping", "bag.fill", Theme.orange, String(localized: "\((full.shopping ?? []).filter { !$0.bought }.count) to buy")) { ShoppingView() }
                }
                Section {
                    link("Photos", id: "Photos", "photo.on.rectangle.angled", Color(hex: 0xE5484D), "\(full.photos.count)") { PhotosView() }
                    link("People", id: "People", "person.2.fill", Theme.blue, "\(full.members.count)") { PeopleView(onLeft: close) }
                    link("Notes", id: "Notes", "note.text", Theme.muted, "") { NotesView() }
                }
                Section {
                    link("Ask AI", id: "Ask AI", "sparkles", Color(hex: 0x7A5AF8), "") { AskView() }
                    link("AI settings", id: "AI settings", "slider.horizontal.3", Theme.muted, "") { AISettingsView() }
                }
                Section {
                    if let live = model.service as? LiveService {
                        HStack {
                            Label("Saved for offline", systemImage: "arrow.down.circle")
                            Spacer()
                            Text(Fmt.fileSize(cacheSize)).foregroundStyle(Theme.muted)
                        }
                        .onAppear { cacheSize = live.cache.bytes }
                    } else {
                        Label("Demo trip — changes stay on this iPhone until you close the app", systemImage: "theatermasks").foregroundStyle(Theme.muted)
                    }
                    Button { close() } label: { Label("All trips", systemImage: "square.grid.2x2") }
                    Button(role: .destructive) { close(); Task { await app.signOut() } } label: {
                        Label(model.service.isDemo ? "Leave the demo" : "Sign out of this iPhone", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
            .navigationTitle("More")
        }
    }

    func link<D: View>(_ title: LocalizedStringKey, id: String, _ symbol: String, _ color: Color, _ value: String, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 30, height: 30).background(color, in: .rect(cornerRadius: 8))
                Text(title).foregroundStyle(Theme.ink)
                Spacer()
                Text(value).foregroundStyle(Theme.muted).contentTransition(.numericText())
            }
        }
        .accessibilityIdentifier("more-\(id)")
    }
}

// MARK: - Checklist & packing

struct ChecklistView: View {
    @Environment(TripModel.self) private var model
    var list: TaskList
    @State private var newTitle = ""
    @State private var reminderFor: TripTask?
    @State private var onlyMe = false
    @FocusState private var adding: Bool

    var body: some View {
        let all = (model.full?.tasks ?? []).filter { $0.list == list }
        let suggested = all.filter(\.isSuggestion), tasks = all.filter(\.counts)
        let open = tasks.filter { !$0.done }, done = tasks.filter(\.done)
        List {
            if !suggested.isEmpty {
                Section {
                    ForEach(suggested) { SuggestionRow(task: $0) }
                        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                } header: {
                    Label("Suggested by the AI Concierge", systemImage: "sparkles")
                } footer: { Text("Not on the list until you accept. They don't count in the progress.") }
            }
            if !model.isOwner, model.trip != nil {
                Section { AccessChip() }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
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
        }
        .navigationTitle(list == .packing ? "Packing" : "Checklist")
        .animation(Theme.spring, value: all.map(\.done))
        .animation(Theme.spring, value: all.map(\.ai))
        .overlay(alignment: .bottom) { UndoToast() }
        .sheet(item: $reminderFor) { t in ReminderSheet(task: t).environment(model) }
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
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(t.title).strikethrough(t.done).foregroundStyle(t.done ? Theme.muted : Theme.ink)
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
        }
        .swipeActions {
            if model.canChange(t) {
                Button(role: .destructive) { Task { await model.deleteTask(t.id) } } label: { Label("Delete", systemImage: "trash") }
                Button { reminderFor = t } label: { Label("Remind", systemImage: "bell") }.tint(Theme.blue)
            }
        }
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
                } footer: { Text("Times are Brasília time. The reminder is also saved on the website.") }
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
                            await model.updateTask(task.id, ["remind_date": .string(Fmt.ymd(date)), "remind_time": .string(hm.string(from: date)), "remind_tz": "America/Sao_Paulo"])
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
        .navigationTitle("Shopping")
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
    @State private var currency = "USD"
    @State private var qty = 1
    @State private var onlyMe = false
    @State var listId: Int?
    @State private var weight = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("What to buy", text: $title)
                TextField("Store", text: $store)
                TextField("Link (optional)", text: $url).keyboardType(.URL).textInputAutocapitalization(.never)
                TextField("For whom", text: $who)
                HStack {
                    TextField("Price", text: $price).keyboardType(.decimalPad)
                    Picker("", selection: $currency) { Text(verbatim: "US$").tag("USD"); Text(verbatim: "R$").tag("BRL") }.pickerStyle(.segmented).frame(width: 120)
                }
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
                                                              "price": .num(Double(price.replacingOccurrences(of: ",", with: "."))), "currency": .string(currency), "qty": .number(Double(qty)), "private": .bool(!model.canEdit || onlyMe),
                                                              "list_id": .num(listId.map(Double.init)), "weight_kg": .num(Double(weight.replacingOccurrences(of: ",", with: ".")))])
                            if ok { dismiss() }
                        }
                    }
                    .disabled(title.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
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
