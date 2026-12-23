import SwiftUI
import TravelKit

// Suggested tasks to pick from (travel #97): untick what isn't wanted, change the name, list, date or who sees it, and add
// the rest together. The batch can be taken back. The words are the website's (web/src/trip/PickTasks.tsx).

extension PickList {
    var name: String {
        switch self {
        case .todo: String(localized: "To-dos")
        case .packing: String(localized: "Packing")
        case .shopping: String(localized: "Shopping")
        }
    }
}

struct PickTasks: View {
    @Environment(TripModel.self) private var model
    var message: ChatMessage
    @State private var editing: TaskPick?
    @State private var note: String?
    @State private var busy = false

    private var waiting: [TaskPick] { message.picks.filter { $0.added == nil } }
    private var added: [TaskPick] { message.picks.filter { $0.added != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !waiting.isEmpty { choices }
            if !added.isEmpty { receipt }
            if let note { Text(note).font(Theme.small).foregroundStyle(Theme.muted).accessibilityIdentifier("picksNote") }
        }
        .card(padding: 12)
        .sensoryFeedback(.success, trigger: added.count) { $1 > $0 }
        .sheet(item: $editing) { p in PickSheet(pick: p) { new in change { if let i = $0.firstIndex(where: { $0.ai == new.ai }) { $0[i] = new } } } }
    }

    @ViewBuilder private var choices: some View {
        let all = waiting.allSatisfy(\.on), count = message.picks.chosen.count
        HStack {
            Text("Pick what to add").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button { change { for i in $0.indices where $0[i].added == nil { $0[i].on = !all } } } label: {
                (all ? Text("Select none") : Text("Select all")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.blue).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        ForEach(PickList.allCases) { list in
            let rows = waiting.filter { $0.list == list }
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(list.name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.muted)
                    ForEach(rows) { row($0) }
                }
            }
        }
        Button { act { await model.addPicks(in: message.id) } words: { String(localized: "Already on the list, so not added again: \($0)") } } label: {
            Text("Add selected (\(count))").font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.glassProminent).disabled(busy || count == 0).accessibilityIdentifier("addPicks")
    }

    private func row(_ p: TaskPick) -> some View {
        HStack(spacing: 4) {
            Button { change { if let i = $0.firstIndex(where: { $0.ai == p.ai }) { $0[i].on.toggle() } } } label: {
                HStack(spacing: 10) {
                    Image(systemName: p.on ? "checkmark.circle.fill" : "circle").font(.system(size: 21)).foregroundStyle(p.on ? Theme.blue : Theme.muted).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.title).font(.system(size: 14.5, weight: .medium)).foregroundStyle(Theme.ink)
                        if p.list != .shopping || p.onlyMe {
                            HStack(spacing: 5) {
                                if p.list != .shopping { p.due.map { Text(Fmt.short($0)) } ?? Text("No date") }
                                if p.onlyMe { Image(systemName: "lock.fill").accessibilityLabel("Only me") }
                            }
                            .font(Theme.small).foregroundStyle(Theme.muted)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityAddTraits(p.on ? .isSelected : []).accessibilityIdentifier("pick-\(p.ai)")
            Button { editing = p } label: { Image(systemName: "pencil").foregroundStyle(Theme.muted).frame(width: 44, height: 44).contentShape(.rect) }
                .buttonStyle(.plain).accessibilityLabel("Edit \(p.title)").accessibilityIdentifier("editPick-\(p.ai)")
        }
        .disabled(busy)
    }

    private var receipt: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label("Added: \(added.count)", systemImage: "checkmark.circle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.green)
                Spacer(minLength: 8)
                Button("Undo") { act { await model.undoPicks(in: message.id) } words: { String(localized: "Changed since it was added, so it stays: \($0)") } }
                    .font(.system(size: 14, weight: .semibold)).frame(minHeight: 44).disabled(busy).accessibilityIdentifier("undoPicks")
            }
            ForEach(added) { p in
                HStack(alignment: .firstTextBaseline) {
                    Text(p.title).foregroundStyle(Theme.ink)
                    Spacer(minLength: 12)
                    Text(verbatim: [p.list.name, p.list == .shopping ? "" : Fmt.short(p.due)].filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(Theme.muted)
                }
                .font(Theme.small).accessibilityElement(children: .combine)
            }
        }
    }

    /// The choices live in the conversation, so leaving Ask keeps them.
    private func change(_ edit: (inout [TaskPick]) -> Void) {
        guard let i = model.chat.firstIndex(where: { $0.id == message.id }) else { return }
        withAnimation(Theme.spring) { edit(&model.chat[i].picks) }
    }

    private func act(_ op: @escaping @MainActor () async -> [String]?, words: @escaping (String) -> String) {
        busy = true; note = nil
        Task {
            if let titles = await op(), !titles.isEmpty { withAnimation { note = words(titles.joined(separator: ", ")) } }
            busy = false
        }
    }
}

/// One suggestion's name, list, date and who sees it, before it's added.
private struct PickSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var pick: TaskPick
    var save: (TaskPick) -> Void

    private var dated: Binding<Bool> { Binding { pick.due != nil } set: { pick.due = $0 ? Fmt.ymd(Date()) : nil } }
    private var due: Binding<Date> { Binding { Fmt.date(pick.due) ?? Date() } set: { pick.due = Fmt.ymd($0) } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $pick.title, axis: .vertical)
                        .onChange(of: pick.title) { _, new in if new.count > 200 { pick.title = String(new.prefix(200)) } }
                        .accessibilityIdentifier("pickTitle")
                    Picker("List", selection: $pick.list) { ForEach(PickList.allCases) { Text($0.name).tag($0) } }
                }
                Section {
                    if pick.list != .shopping {
                        Toggle("Due date", isOn: dated.animation())
                        // A new id after each pick closes the calendar popover (QA F-70).
                        if pick.due != nil { DatePicker("Date", selection: due, displayedComponents: .date).id(pick.due).environment(\.timeZone, Fmt.tz) }
                    }
                } footer: { if pick.list == .shopping { Text("Shopping items don't have a date.") } }
                Section { Toggle("Only me", isOn: $pick.onlyMe) }
            }
            .navigationTitle("Edit").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { save(pick); dismiss() }.disabled(pick.name.isEmpty).accessibilityIdentifier("donePick") }
            }
        }
        .tint(Theme.blue).presentationDetents([.medium, .large])
    }
}
