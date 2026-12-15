import SwiftUI
import TravelKit

/// One open trip: everything the tabs show, kept in sync with the server after each change.
@MainActor @Observable
final class TripModel {
    let id: Int
    let service: any TravelService
    var full: TripFull?
    var budget: BudgetData?
    var error: String?
    var loading = false
    var chat: [ChatMessage] = []

    init(id: Int, service: any TravelService) { self.id = id; self.service = service }

    var trip: Trip? { full?.trip }
    var canEdit: Bool { trip?.role != .viewer }
    /// Only the owner shares the trip, changes who's in and the trip's settings.
    var isOwner: Bool { trip?.role == .owner }
    var ownerName: String { full?.members.first { $0.role == .owner }?.name ?? "" }
    /// Viewers can tick anything (their ticks are their own) and change only what they added themselves.
    func canChange(_ t: TripTask) -> Bool { canEdit || t.isPrivate }
    func canChange(_ s: ShopItem) -> Bool { canEdit || s.isPrivate }

    func load() async {
        loading = full == nil
        defer { loading = false }
        do {
            let f = try await service.trip(id)
            withAnimation(Theme.spring) { full = f }
            await Reminders.sync(tasks: f.tasks, tripTitle: f.trip.title)
        } catch { self.error = error.localizedDescription }
    }

    func loadBudget() async {
        do { budget = try await service.budget(trip: id) } catch { self.error = error.localizedDescription }
    }

    /// Runs a change and shows a plain message if it fails. Returns whether it worked.
    @discardableResult
    func run(_ op: () async throws -> Void) async -> Bool {
        do { try await op(); return true } catch {
            withAnimation { self.error = error.localizedDescription }
            return false
        }
    }

    // MARK: Plans
    @discardableResult
    func save(item id: Int?, _ body: Fields) async -> Bool {
        await run {
            if let id {
                let item = try await service.updateItem(id, body)
                if let i = full?.items.firstIndex(where: { $0.id == id }) { withAnimation(Theme.spring) { full?.items[i] = item } }
            } else {
                let item = try await service.addItem(trip: self.id, body)
                withAnimation(Theme.spring) { full?.items.append(item) }
            }
        }
    }
    func delete(item id: Int) async {
        await run { try await service.deleteItem(id); withAnimation { full?.items.removeAll { $0.id == id } } }
    }

    // MARK: Checklist
    func addTask(_ title: String, list: TaskList, due: String? = nil, onlyMe: Bool = false) async {
        await run {
            var body: Fields = ["title": .string(title), "list": .string(list.rawValue), "due_date": .text(due)]
            if onlyMe { body["private"] = .bool(true) }
            let tasks = try await service.addTask(trip: id, body)
            withAnimation(Theme.spring) { full?.tasks = tasks }
        }
    }
    func updateTask(_ id: Int, _ body: Fields) async {
        await run {
            let tasks = try await service.updateTask(id, body)
            withAnimation(Theme.spring) { full?.tasks = tasks }
            await Reminders.sync(tasks: tasks, tripTitle: trip?.title ?? "Trip")
        }
    }
    func toggle(task: TripTask) async {
        if let i = full?.tasks.firstIndex(where: { $0.id == task.id }) { withAnimation(Theme.spring) { full?.tasks[i].done.toggle() } }
        await updateTask(task.id, ["done": .bool(!task.done)])
    }
    func deleteTask(_ id: Int) async {
        await run { let t = try await service.deleteTask(id); withAnimation { full?.tasks = t } }
    }

    // MARK: Shopping
    @discardableResult
    func addShopping(_ body: Fields) async -> Bool {
        await run { let s = try await service.addShopping(trip: id, body); withAnimation(Theme.spring) { full?.shopping = s } }
    }
    func toggle(shop: ShopItem) async {
        await run { let s = try await service.updateShopping(shop.id, ["bought": .bool(!shop.bought)]); withAnimation(Theme.spring) { full?.shopping = s } }
    }
    func deleteShopping(_ id: Int) async {
        await run { let s = try await service.deleteShopping(id); withAnimation { full?.shopping = s } }
    }

    // MARK: Budget
    @discardableResult
    func addExpense(_ body: Fields) async -> Bool {
        await run { let b = try await service.addExpense(trip: id, body); withAnimation(Theme.spring) { budget = b } }
    }
    func deleteExpense(_ id: Int) async {
        await run { let b = try await service.deleteExpense(id); withAnimation { budget = b } }
    }

    // MARK: Documents
    @discardableResult
    func setTravellers(_ op: () async throws -> [Traveller]) async -> Bool {
        await run { let t = try await op(); withAnimation(Theme.spring) { full?.travellers = t } }
    }

    // MARK: Trip
    @discardableResult
    func updateTrip(_ body: Fields) async -> Bool {
        await run {
            try await service.updateTrip(id, body)
            let f = try await service.trip(id)
            withAnimation { full = f }
        }
    }

    // MARK: Trip photo (owner only)
    func headerOptions(_ query: String) async throws -> HeaderOptions { try await service.headerOptions(trip: id, query: query) }
    /// A Commons photo, one of the trip's own (`photo`), or nil for the automatic one; then the cover is reloaded.
    @discardableResult
    func setCover(file: String? = nil, photo: Int? = nil) async -> Bool {
        await run {
            if let file { try await service.setHeader(trip: id, file: file) }
            else if let photo { try await service.updateTrip(id, ["cover_photo_id": .number(Double(photo))]) }
            else { try await service.autoHeader(trip: id) }
            let f = try await service.trip(id)
            withAnimation(Theme.spring) { full = f }
        }
    }

    // MARK: Ask AI
    func ask(_ text: String) async {
        let msg = ChatMessage(role: "user", content: text)
        withAnimation(Theme.spring) { chat.append(msg) }
        do {
            let r = try await service.ask(trip: id, messages: chat)
            withAnimation(Theme.spring) { chat.append(ChatMessage(role: "assistant", content: r.reply, actions: r.actions ?? [])) }
        } catch {
            withAnimation { chat.append(ChatMessage(role: "assistant", content: "I couldn't answer that: \(error.localizedDescription)")) }
        }
    }
    func apply(_ action: AIAction, index: Int, in message: ChatMessage) async {
        let ok = await run { try await service.apply(action, trip: id) }
        guard ok else { return }
        if let m = chat.firstIndex(where: { $0.id == message.id }) { withAnimation(Theme.spring) { _ = chat[m].applied.insert(index) } }
        await load()
    }
}
typealias Fields = [String: JSON]
