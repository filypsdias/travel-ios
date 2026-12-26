import SwiftUI
import TravelKit

// MARK: - Checklist & packing

extension PackCategory {
    var label: LocalizedStringKey {
        switch self {
        case .clothing: "Clothing"
        case .accessory: "Accessories"
        case .toiletries: "Toiletries"
        case .medicine: "Medicine"
        case .electronics: "Electronics"
        case .documents: "Documents"
        case .child: "Kids"
        case .other: "Other"
        }
    }
    var symbol: String {
        switch self {
        case .clothing: "tshirt"
        case .accessory: "sunglasses"
        case .toiletries: "shower"
        case .medicine: "pills"
        case .electronics: "headphones"
        case .documents: "doc.text"
        case .child: "figure.and.child.holdinghands"
        case .other: "shippingbox"
        }
    }
}

/// What kind of thing a packing item is, or nil to let the server sort it from its words.
struct PackCategoryPicker: View {
    @Binding var selection: PackCategory?
    var body: some View {
        Picker("Category", selection: $selection) {
            Label("Automatic", systemImage: "wand.and.stars").tag(PackCategory?.none)
            ForEach(PackCategory.allCases) { Label($0.label, systemImage: $0.symbol).tag(PackCategory?.some($0)) }
        }
    }
}

/// The checklist or the packing list: adding comes first, then what's on it, then the AI's suggestions, folded away.
struct ChecklistView: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    var list: TaskList
    /// Opened to look at the suggestions: they're unfolded and scrolled to.
    var review: Bool
    @State private var newTitle = ""
    @State private var reminderFor: TripTask?
    @State private var onlyMe = false
    @State private var saving = false
    /// Why the last one couldn't be added; its words are still in the field.
    @State private var failed: String?
    @State private var wardrobe = false
    @State private var packing = false
    @State private var forecast = false
    @State private var editing: TripTask?
    @State private var showDone = false
    @State private var showTools = false
    @State private var showSuggestions: Bool
    /// The kind for the next packing item; nil sorts it by its words.
    @State private var category: PackCategory?
    /// Only this kind is shown; nil shows all.
    @State private var filter: PackCategory?
    @FocusState private var adding: Bool

    init(list: TaskList, review: Bool = false) {
        self.list = list
        self.review = review
        _showSuggestions = State(initialValue: review)
    }

    var body: some View {
        let all = (model.full?.tasks ?? []).filter { $0.list == list }
        let suggested = all.filter(\.isSuggestion), tasks = all.filter(\.counts)
        let kinds = PackCategory.counts(tasks)
        // The last item of a kind can leave while the list shows only that kind: then it shows everything again.
        let only = kinds.contains { $0.kind == filter } ? filter : nil
        let shown = only == nil ? tasks : tasks.filter { $0.packCategory == only }
        let open = shown.filter { !$0.done }, done = shown.filter(\.done)
        let packed = tasks.filter(\.done).count
        // With very large text the field would cover the list, so there it scrolls with it.
        let inList = type.isAccessibilitySize
        ScrollViewReader { proxy in
            List {
                if inList {
                    Section { addEntry }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
                if !model.isOwner, model.trip != nil {
                    Section { AccessChip() }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
                if !tasks.isEmpty {
                    Section {
                        ProgressView(value: Double(packed), total: Double(max(1, tasks.count))) {
                            Text("\(packed) of \(tasks.count) done").font(.subheadline.weight(.medium)).foregroundStyle(Theme.muted)
                        }
                        .tint(Theme.positive)
                        .animation(Theme.spring, value: packed)
                    }
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6))
                }
                if kinds.count > 1 {
                    Section {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                chip(nil, tasks.count, on: only == nil)
                                ForEach(kinds, id: \.kind) { chip($0.kind, $0.count, on: only == $0.kind) }
                            }
                        }
                        .scrollIndicators(.hidden).scrollClipDisabled()
                    }
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
                if !open.isEmpty {
                    Section { ForEach(open) { row($0) } }
                }
                if !done.isEmpty {
                    Section {
                        FoldRow(title: Text("Done (\(done.count))"), symbol: "checkmark.circle", color: Theme.positive, words: Theme.ink, open: $showDone, id: "doneTasks")
                        if showDone { ForEach(done) { row($0) } }
                    }
                }
                if list == .packing {
                    Section {
                        FoldRow(title: Text("Packing tools"), symbol: "suitcase", color: Theme.action, words: Theme.ink, open: $showTools, id: "packingTools")
                        if showTools {
                            entry("Packing for a child", "Quantities by age, days and washes", symbol: "suitcase.fill", color: Theme.orange) { packing = true }
                                .accessibilityIdentifier("packingEntry")
                            entry("Plan outfits for your trip", "What to wear each day, from the weather and your plans", symbol: "tshirt.fill", color: Theme.blue) { wardrobe = true }
                                .accessibilityIdentifier("wardrobeEntry")
                            Button { forecast = true } label: { ForecastRow() }.buttonStyle(.plain).accessibilityIdentifier("forecastEntry")
                        }
                    }
                }
                if model.canEdit || !suggested.isEmpty { suggestions(suggested, none: all.isEmpty) }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .listSectionSpacing(14)
            .environment(\.defaultMinListRowHeight, 58)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) {
                if !inList { addEntry.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 10).background(Theme.paper) }
            }
            // Only for the screen opened to review them: suggestions that come in on their own never move the list.
            .task(id: review ? suggested.count : 0) {
                guard review else { return }
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, !adding else { return }
                withAnimation(Theme.spring) { proxy.scrollTo(FoldRow.suggestions, anchor: .top) }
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

    /// Adding, right under the picker. Everyone can add: a viewer's items are only theirs; owners and editors can keep one
    /// to themselves.
    private var addEntry: some View {
        VStack(alignment: .leading, spacing: 6) {
            let stack = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            stack {
                HStack(spacing: 10) {
                    Button { if newTitle.trimmingCharacters(in: .whitespaces).isEmpty { adding = true } else { add() } } label: {
                        Image(systemName: "plus.circle").font(.title2).foregroundStyle(Theme.action).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(prompt)
                    .accessibilityIdentifier("addTask")
                    TextField(text: $newTitle, prompt: Text(prompt).foregroundStyle(Theme.action).fontWeight(.semibold)) { Text(prompt) }
                        .focused($adding)
                        .submitLabel(.done)
                        .onSubmit { add() }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("newTask")
                }
                if model.canEdit {
                    Button { onlyMe.toggle() } label: {
                        Label("Only me", systemImage: onlyMe ? "lock.fill" : "lock.open")
                            .labelStyle(.titleAndIcon)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(onlyMe ? Theme.action : Theme.muted)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(onlyMe ? Theme.soft : .clear, in: .capsule)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .accessibilityIdentifier("onlyMe")
                    .accessibilityValue(onlyMe ? "On" : "Off")
                }
            }
            .padding(.leading, 6).padding(.trailing, 8).padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: .rect(cornerRadius: 20))
            .contentShape(.rect(cornerRadius: 20))
            .onTapGesture { adding = true }
            if sorted, adding || category != nil || !newTitle.isEmpty {
                Menu { PackCategoryPicker(selection: $category) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: category?.symbol ?? "wand.and.stars").accessibilityHidden(true)
                        Text("Category").foregroundStyle(Theme.muted)
                        Text(category?.label ?? "Automatic")
                        Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.action)
                    .padding(.horizontal, 6).frame(minHeight: 44).contentShape(.rect)
                }
                .accessibilityIdentifier("newTaskCategory")
            }
            if let failed {
                HStack(spacing: 8) {
                    Text(verbatim: failed).font(.footnote).foregroundStyle(Theme.overage)
                    Spacer(minLength: 0)
                    Button("Try again") { add() }.font(.footnote.weight(.semibold)).frame(minHeight: 44).disabled(saving)
                        .accessibilityIdentifier("retryTask")
                }
                .padding(.horizontal, 6)
            }
            if !model.canEdit {
                hint("What you add here only you can see. Your ticks on the shared list are yours too.")
            } else if onlyMe {
                hint("New items stay private: only you see them.")
            }
        }
    }

    /// Whether this server sorts packing into kinds: an older one sends none.
    private var sorted: Bool {
        guard list == .packing else { return false }
        let all = (model.full?.tasks ?? []).filter { $0.list == .packing }
        return all.isEmpty || all.contains { $0.category != nil }
    }

    private func chip(_ kind: PackCategory?, _ count: Int, on: Bool) -> some View {
        Button { withAnimation(Theme.spring) { filter = kind } } label: {
            HStack(spacing: 6) {
                if let kind { Image(systemName: kind.symbol).font(.system(size: 13, weight: .semibold)).accessibilityHidden(true) }
                Text(kind?.label ?? "All").font(.system(size: 14, weight: .semibold))
                Text("\(count)").font(.system(size: 12, weight: .bold)).foregroundStyle(on ? Theme.blue : Theme.muted)
                    .padding(.horizontal, 6).padding(.vertical, 1).background(on ? .white : Theme.line, in: .capsule)
            }
            .foregroundStyle(on ? .white : Theme.ink)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(on ? Theme.blue : .white, in: .capsule)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("packFilter-\(kind?.rawValue ?? "all")")
    }

    private var prompt: LocalizedStringKey { list == .packing ? "Add a packing item" : "Add a to-do" }
    private func hint(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.footnote).foregroundStyle(Theme.muted).padding(.horizontal, 6).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func suggestions(_ suggested: [TripTask], none: Bool) -> some View {
        Section {
            FoldRow(title: suggested.isEmpty ? Text("Suggestions") : Text("Suggestions (\(suggested.count))"), symbol: "sparkles",
                    color: Theme.ai, words: Theme.ai, open: $showSuggestions, id: FoldRow.suggestions, busy: model.suggestingTasks)
                .id(FoldRow.suggestions)
            if showSuggestions {
                if model.suggestingTasks {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Suggesting a checklist for this trip…").font(Theme.small).foregroundStyle(Theme.muted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("taskSuggesting")
                } else if let e = model.suggestFailed {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: e).font(Theme.small).foregroundStyle(Theme.overage)
                        Button("Try again") { Task { await model.suggestTasks() } }.buttonStyle(.borderless).fontWeight(.semibold).frame(minHeight: 44)
                            .accessibilityIdentifier("retrySuggest")
                    }
                }
                ForEach(suggested) { SuggestionRow(task: $0) }
                    .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                if model.canEdit && suggested.count > 1 {
                    Button { Task { await model.acceptAll(suggested) } } label: { Label("Accept all", systemImage: "checkmark.circle") }
                        .accessibilityIdentifier("acceptAllTasks")
                }
                if model.canEdit && suggested.isEmpty && !model.suggestingTasks && model.suggestFailed == nil {
                    Button { Task { await model.suggestTasks() } } label: { Label("Suggest with AI", systemImage: "sparkles") }
                        .accessibilityIdentifier("suggestTasks")
                }
            }
        } footer: {
            if showSuggestions {
                if !suggested.isEmpty {
                    Text("Not on the list until you accept. They don't count in the progress.")
                } else if model.nothingNewToSuggest {
                    Text("Nothing new to suggest: your checklist already covers this trip.").accessibilityIdentifier("nothingNew")
                } else if none {
                    Text("Ideas for this trip from its places, dates and weather: passports, visas, clothes. Nothing is added until you accept.")
                }
            }
        }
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

    /// The words stay in the field until they're saved, and the field stays ready for the next one.
    func add() {
        let sent = newTitle, t = sent.trimmingCharacters(in: .whitespacesAndNewlines)
        adding = true
        guard !t.isEmpty, !saving else { return }
        saving = true; failed = nil
        let kind = category
        Task {
            let ok = await model.addTask(t, list: list, onlyMe: model.canEdit && onlyMe, category: kind)
            saving = false
            if ok {
                // The new item is always in view: a filter it may not match goes away.
                if kind == nil || kind != filter { filter = nil }
                if category == kind { category = nil }
                // What was typed for the next one while this one was being saved isn't lost.
                newTitle = newTitle.hasPrefix(sent) ? String(newTitle.dropFirst(sent.count)) : newTitle
            } else {
                failed = model.error ?? String(localized: "Couldn't add it.")
                model.error = nil
                if let failed { AccessibilityNotification.Announcement(failed).post() }
            }
        }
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
            if let kind = t.packCategory { PackTag(kind: kind) }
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

/// The kind of a packing item, under its name.
struct PackTag: View {
    var kind: PackCategory
    var body: some View {
        Label(kind.label, systemImage: kind.symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
    }
}

/// A row that unfolds the ones under it. VoiceOver hears whether it's open, and the count in its title.
struct FoldRow: View {
    static let suggestions = "aiSuggestions"
    var title: Text
    var symbol: String
    var color: Color
    var words: Color
    @Binding var open: Bool
    var id: String
    var busy = false

    var body: some View {
        Button { withAnimation(Theme.spring) { open.toggle() } } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 20, weight: .medium)).foregroundStyle(color).frame(width: 26).accessibilityHidden(true)
                title.font(.body.weight(.semibold)).foregroundStyle(words).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if busy { ProgressView().controlSize(.small) }
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(color)
                    .rotationEffect(.degrees(open ? 90 : 0)).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? Text("Expanded") : Text("Collapsed"))
        .accessibilityIdentifier(id)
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
    @Binding var listFilter: Int?
    @State private var showBought = false
    @State private var showSuggestions = false
    @State private var naming = false
    @State private var newList = ""

    var body: some View {
        let all = model.full?.shopping ?? []
        let suggested = all.filter(\.isSuggestion)
        let items = all.filter { $0.counts && inFilter($0) }
        let open = items.filter { !$0.bought }, bought = items.filter(\.bought)
        // What these rows take off the trip's budget. The filter only narrows this sum; Money always counts every list.
        let rates = model.full?.exchange ?? TripRates(to: Fmt.currency)
        let shared = ToBuy(open, rates: rates), mine = rates.total(open.filter(\.isPrivate).compactMap { $0.cost(or: rates.to) })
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
            if items.isEmpty && suggested.isEmpty { EmptyState(symbol: "bag", title: "Nothing to buy yet", text: "Add things to buy before or during the trip.") }
            if !open.isEmpty {
                Section { ForEach(open) { s in row(s, lists, rates) } } header: {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline) { toBuyTitle; Spacer(minLength: 12); toBuyTotal(shared) }
                        VStack(alignment: .leading, spacing: 2) { toBuyTitle; toBuyTotal(shared) }
                    }
                    .textCase(nil)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("shopTotal")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if shared.count > 0 { Text("Included in your trip budget") }
                        if mine.amount > 0 { Text("Only yours, not in the trip budget: \(Fmt.money(mine.amount))").accessibilityIdentifier("shopPrivate") }
                        NotCounted(sums: shared.unconverted)
                    }
                }
            }
            if !model.canEdit {
                Text("What you add here only you can see, and it stays out of the trip's budget.")
                    .font(Theme.small).foregroundStyle(Theme.muted)
            }
            if !bought.isEmpty {
                Section {
                    FoldRow(title: Text("Bought (\(bought.count))"), symbol: "checkmark.circle", color: Theme.positive, words: Theme.ink, open: $showBought, id: "boughtItems")
                    if showBought { ForEach(bought) { s in row(s, lists, rates) } }
                }
            }
            ForEach(goals) { g in
                if g.prefs.budgetBrl != nil || g.totals.bagKg > 0 {
                    Section { GoalMeters(goal: g, compact: true) }
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
            }
            if !suggested.isEmpty {
                Section {
                    FoldRow(title: Text("Suggestions (\(suggested.count))"), symbol: "sparkles", color: Theme.ai, words: Theme.ai, open: $showSuggestions, id: FoldRow.suggestions)
                    if showSuggestions {
                        ForEach(suggested) { SuggestionRow(shop: $0) }
                            .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                    }
                } footer: { if showSuggestions { Text("Not on the list until you accept. They stay out of the totals.") } }
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .listSectionSpacing(14)
        .environment(\.defaultMinListRowHeight, 58)
        .animation(Theme.spring, value: all)
        .refreshable { await model.refresh() }
        .tripToolbar(id: "addShopping", label: "Add to shopping") { adding = true }
        .sheet(isPresented: $adding) { ShopForm(listId: listFilter == 0 ? nil : listFilter).environment(model) }
        .alert("New list", isPresented: $naming) {
            TextField("Grandma's list", text: $newList).accessibilityIdentifier("listName")
            Button("Cancel", role: .cancel) {}
            Button("Add") { Task { if let id = await model.addList(newList) { listFilter = id } } }
        } message: { Text("For someone's own wishes, or a store.") }
        .overlay(alignment: .bottom) { UndoToast() }
    }

    private var toBuyTitle: some View { Text("Still to buy").font(.title3.weight(.semibold)).foregroundStyle(Theme.ink) }
    @ViewBuilder private func toBuyTotal(_ t: ToBuy) -> some View {
        if t.total > 0 { Text(Fmt.money(t.total)).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.ink) }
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

    func row(_ s: ShopItem, _ lists: [ShopList], _ rates: TripRates) -> some View {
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
                Text([s.store, s.who.map { String(localized: "for \($0)") }, s.weightKg.map { Fmt.kg($0 * Double(s.qty ?? 1)) },
                      listFilter == nil ? s.listId.flatMap { id in lists.first { $0.id == id }?.name } : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                // As it was typed: the price in its own currency, and how many.
                if let p = s.price, s.isPriced {
                    Text(verbatim: "\(max(1, s.qty ?? 1)) × \(Fmt.money(p, s.currency))").font(.subheadline).monospacedDigit().foregroundStyle(Theme.muted)
                } else {
                    Text("Price missing").font(.subheadline).foregroundStyle(Theme.muted).accessibilityIdentifier("priceMissing")
                }
                if let g = s.goalId, let goal = model.goal(g) { GoalTag(title: goal.title) }
            }
            Spacer(minLength: 8)
            amount(s, rates)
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

extension ShoppingView {
    /// The row's part of the budget, in the trip's currency; in its own when there's no rate, or once it's bought and the
    /// expense has the exact amount.
    @ViewBuilder func amount(_ s: ShopItem, _ rates: TripRates) -> some View {
        if s.isPriced, let own = s.cost(or: rates.to) {
            Group {
                if !s.bought, let v = s.cost(in: rates) { Text(Fmt.money(v)) } else { Text(Fmt.money(own.amount, own.currency)) }
            }
            .font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.ink).fixedSize()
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
    var badWeight: Bool { !weight.trimmingCharacters(in: .whitespaces).isEmpty && Amount.parse(weight) == nil }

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
                if badWeight { Text("Enter a weight like 1.5 or 1,5.").font(.footnote).foregroundStyle(Theme.red).accessibilityIdentifier("shopWeightInvalid") }
                Section {
                    if model.canEdit {
                        Toggle("Only me", isOn: $onlyMe)
                    } else {
                        Label("Only you", systemImage: "lock.fill").foregroundStyle(Theme.muted)
                    }
                } footer: {
                    Text(model.canEdit && !onlyMe ? "A shared item with a price reduces your available budget. When bought, it moves to expenses." : "Only you see it, and it stays out of the trip's budget.")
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
                    .disabled(title.isEmpty || badPrice || badWeight)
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
