import SwiftUI
import TravelKit

/// A day's part of the checklist, under its plans: what's due that day, and what belongs to one of its plans. Editors add,
/// change, remove and tick; a viewer's ticks are their own.
struct DayTasks: View {
    @Environment(TripModel.self) private var model
    var day: String
    var openChecklist: () -> Void
    @State private var editing: TripTask?
    @State private var adding = false
    @State private var failed = false

    /// A numbered day has no date to put on something new.
    private var canAdd: Bool { model.canEdit && !day.hasPrefix("#") }

    var body: some View {
        let all = model.full?.tasks(on: day) ?? []
        let open = all.filter { !$0.done }
        if canAdd || !all.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("To do this day").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    if !all.isEmpty {
                        if open.isEmpty { Badge(text: "All done", color: Theme.green) } else { Badge(text: "\(open.count) left", color: Theme.muted) }
                    }
                }
                if all.isEmpty { Text("Nothing due this day.").font(Theme.small).foregroundStyle(Theme.muted).padding(.vertical, 6) }
                ForEach(open + all.filter(\.done)) { t in
                    row(t)
                    Divider()
                }
                if failed, let error = model.error { Text(verbatim: error).font(Theme.small).foregroundStyle(Theme.red).padding(.vertical, 4) }
                if canAdd {
                    Button { adding = true } label: {
                        Label("Add something for this day…", systemImage: "plus.circle.fill").font(Theme.body).foregroundStyle(Theme.blue)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("addDayTask")
                } else if !model.canEdit {
                    Text("Your ticks here are only yours.").font(.system(size: 12)).foregroundStyle(Theme.muted).padding(.top, 6)
                }
                Button(action: openChecklist) {
                    HStack(spacing: 4) {
                        Text("Whole-trip checklist")
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    }
                    .font(Theme.small).foregroundStyle(Theme.blue)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("wholeChecklist")
            }
            .card(padding: 14)
            .animation(Theme.spring, value: all.map(\.done))
            .sheet(item: $editing) { TaskSheet(task: $0).environment(model) }
            .sheet(isPresented: $adding) { TaskSheet(day: day).environment(model) }
        }
    }

    private func row(_ t: TripTask) -> some View {
        HStack(spacing: 4) {
            Button { Task { failed = !(await model.toggle(task: t)) } } label: {
                Image(systemName: t.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24)).foregroundStyle(t.done ? Theme.green : Theme.line)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 36, height: 48, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.success, trigger: t.done) { _, new in new }
            .accessibilityLabel(Text(verbatim: t.title))
            .accessibilityAddTraits(t.done ? .isSelected : [])
            .accessibilityIdentifier("dayTask-\(t.id)")
            if model.canChange(t) {
                Button { editing = t } label: { words(t) }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Edit"))
                    .accessibilityIdentifier("editDayTask-\(t.id)")
            } else { words(t) }
        }
    }

    private func words(_ t: TripTask) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(verbatim: t.title).font(Theme.body).strikethrough(t.done).foregroundStyle(t.done ? Theme.muted : Theme.ink)
                if t.isPrivate { OnlyYouBadge() }
            }
            HStack(spacing: 8) {
                if t.list == .packing { Label("Packing", systemImage: "suitcase.fill") }
                if let i = t.itemTitle { Label(i, systemImage: "link") }
            }
            .font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .contentShape(.rect)
    }
}

/// Adds or changes something on a checklist: its words and the day it's due.
struct TaskSheet: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// nil: something new, due on `day`.
    private let task: TripTask?
    @State private var title: String
    @State private var dated: Bool
    @State private var due: Date
    /// A packing item's kind; nil lets the server sort it.
    @State private var category: PackCategory?
    @State private var busy = false
    @State private var deleting = false
    @FocusState private var typing: Bool

    init(task: TripTask) { self.init(task, due: task.dueDate) }
    init(day: String) { self.init(nil, due: day) }
    private init(_ task: TripTask?, due: String?) {
        self.task = task
        let date = Fmt.date(due)
        _title = State(initialValue: task?.title ?? "")
        _dated = State(initialValue: date != nil)
        _due = State(initialValue: date ?? Date())
        _category = State(initialValue: task?.packCategory)
    }

    private var words: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title, axis: .vertical)
                        .focused($typing)
                        .onChange(of: title) { _, new in if new.count > 200 { title = String(new.prefix(200)) } }
                        .accessibilityIdentifier("taskTitle")
                }
                if task?.packCategory != nil {
                    Section { PackCategoryPicker(selection: $category).accessibilityIdentifier("taskCategory") }
                }
                Section {
                    Toggle("Due date", isOn: $dated.animation()).accessibilityIdentifier("taskDated")
                    if dated {
                        // A new id after each pick closes the calendar popover (QA F-70).
                        DatePicker("Date", selection: $due, displayedComponents: .date).id("due-\(Fmt.ymd(due))").environment(\.timeZone, Fmt.tz)
                    }
                }
                if task != nil {
                    Section { Button("Delete", role: .destructive) { deleting = true }.accessibilityIdentifier("deleteTask") }
                }
            }
            .disabled(busy)
            .overlay(alignment: .top) { ErrorBanner(message: $model.error) }
            .navigationTitle(task == nil ? "Add a to-do" : "Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(words.isEmpty || busy).accessibilityIdentifier("saveTask")
                }
            }
            .confirmationDialog(Text("Delete \(task?.title ?? "")?"), isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { run { await model.deleteTask(task?.id ?? 0) } }.accessibilityIdentifier("confirmDeleteTask")
            }
        }
        .tint(Theme.blue)
        .presentationDetents([.medium, .large])
        .onAppear { model.error = nil; typing = task == nil }
    }

    private func save() {
        let date = dated ? Fmt.ymd(due) : nil
        guard let task else { return run { await model.addTask(words, list: .todo, due: date) } }
        // Only what changed, so an edit by someone else in the meantime isn't put back.
        var body: Fields = [:]
        if words != task.title { body["title"] = .string(words) }
        if date != task.dueDate.map({ String($0.prefix(10)) }) { body["due_date"] = .text(date) }
        if category != task.packCategory { body["category"] = category.map { JSON.string($0.rawValue) } ?? JSON.null }
        guard !body.isEmpty else { return dismiss() }
        run { await model.updateTask(task.id, body) }
    }

    /// Stays open with the reason when it fails.
    private func run(_ op: @escaping @MainActor () async -> Bool) {
        busy = true
        Task {
            if await op() { dismiss() }
            busy = false
        }
    }
}
