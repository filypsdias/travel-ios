import SwiftUI
import TravelKit

/// One open trip: everything the tabs show, kept in sync with the server after each change.
@MainActor @Observable
final class TripModel {
    let id: Int
    let service: any TravelService
    var full: TripFull?
    var budget: BudgetData?
    /// What the shopping list still needs, from the list on screen, so a change there shows in Money at once.
    var toBuy: ToBuy { full?.toBuy ?? ToBuy([], rates: TripRates(to: Fmt.currency)) }
    var error: String?
    var loading = false
    var chat: [ChatMessage] = []
    /// Costs tried out on the Ask screen, kept until the trip is closed or the conversation cleared.
    var costTests: [CostTest] = []
    /// The last Concierge decision, for Undo.
    var undo: UndoNote?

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
            if let c = f.trip.currency { Fmt.currency = c }
            withAnimation(Theme.spring) { full = f }
            await Reminders.sync(tasks: f.tasks, tripTitle: f.trip.title)
        } catch { self.error = error.localizedDescription }
    }

    /// Pulling down anywhere in the trip: everything fresh, the budget too.
    func refresh() async {
        await load()
        if budget != nil { await loadBudget() }
    }

    func loadBudget() async {
        do { let b = try await service.budget(trip: id); if let c = b.currency { Fmt.currency = c }; budget = b } catch { self.error = error.localizedDescription }
    }

    /// Runs a change and shows a plain message if it fails. Returns whether it worked.
    @discardableResult
    func run(_ op: () async throws -> Void) async -> Bool {
        do { try await op(); return true } catch {
            withAnimation { self.error = error.localizedDescription }
            return false
        }
    }

    // MARK: Money alerts
    /// Today's target, the dollar and open balances. Nil from a server without them, offline, or far from the trip: then nothing shows.
    var money: MoneyAlerts?
    var rate: MoneyRate?
    /// The Money tab is on its balances, not its expenses.
    var showBalances = false

    /// On the trip, or close to it on either side.
    func isNear(_ m: MoneyAlerts) -> Bool { m.state == "during" || MoneyAlerts.near(start: trip?.startDate, end: trip?.endDate) }

    func loadMoney() async {
        guard let m = try? await service.moneyAlerts(trip: id) else { return }
        withAnimation(Theme.spring) { money = m }
        guard m.dollars, m.prefs.rate, m.state != "ended", isNear(m) else { return }
        if let r = try? await service.moneyRate(trip: id) { withAnimation(Theme.spring) { rate = r } }
    }

    // MARK: Holidays and closures
    /// Plans to check and the trip's holidays. Nil from a server without them, offline, or far from the trip: then nothing shows.
    var closures: Closures?
    /// A day another screen asked the Days page to open on; it takes it and clears it.
    var showDay: String?

    /// The first look at a trip may still be reading its lists: with `wait`, asks twice more.
    func loadClosures(wait: Bool = false) async {
        guard Closures.near(start: trip?.startDate, end: trip?.endDate) else { return }
        for left in (wait ? [2, 1, 0] : [0]) {
            guard let c = try? await service.closures(trip: id), !Task.isCancelled else { return }
            withAnimation(Theme.spring) { closures = c }
            guard c.checking == true, left > 0 else { return }
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
        }
    }

    // MARK: Suggestions
    /// Weather, closed venues, full days, missing bookings and the morning brief, what matters first. Offline it just shows none.
    var cards: [ProactiveCard] = []
    /// Whether this person wants them for this trip; nil until known, and from a server that can't turn them off per trip.
    var suggestionsOn: Bool?

    func loadCards() async {
        guard let c = try? await service.cards(trip: id) else { return }
        withAnimation(Theme.spring) { cards = c.cards.filter { $0.status != "dismissed" }; suggestionsOn = c.on }
    }

    /// The weather swap, as it was looked at: the outdoor plans go to the trip's ideas, the indoor ones come in.
    func apply(card: ProactiveCard) async throws -> ProactiveCard {
        put(card: try await service.applyCard(trip: id, card: card.id, stamp: card.stamp))
    }

    /// The original plan back.
    func undo(card: ProactiveCard) async throws -> ProactiveCard { put(card: try await service.undoCard(trip: id, card: card.id)) }

    private func put(card c: ProactiveCard) -> ProactiveCard {
        withAnimation(Theme.spring) { if let i = cards.firstIndex(where: { $0.id == c.id }) { cards[i] = c } }
        return c
    }

    func dismiss(card: ProactiveCard) async {
        let before = cards
        withAnimation(Theme.spring) { cards.removeAll { $0.id == card.id } }
        let ok = await run { try await service.dismissCard(trip: id, card: card.id) }
        if !ok { withAnimation { cards = before } }
    }

    // MARK: Plans
    @discardableResult
    func save(item id: Int?, _ body: Fields, added: @escaping (Item) -> Void = { _ in }) async -> Bool {
        await run {
            let item: Item
            if let id {
                item = try await service.updateItem(id, body)
                if let i = full?.items.firstIndex(where: { $0.id == id }) { withAnimation(Theme.spring) { full?.items[i] = item } }
            } else {
                item = try await service.addItem(trip: self.id, body)
                withAnimation(Theme.spring) { full?.items.append(item) }
                added(item)
            }
            awaitPin(item)
        }
    }

    /// QA F-71: the server finds a plan's place on the map in the background (a second or a few per lookup), so the
    /// plan comes back without coordinates. Reload a few times until its pin arrives, then the day map shows it.
    private func awaitPin(_ item: Item) {
        guard item.lat == nil, !(item.location ?? "").isEmpty || !(item.address ?? "").isEmpty else { return }
        Task { [weak self] in
            for wait in [2.0, 4.0, 8.0] {
                try? await Task.sleep(for: .seconds(wait))
                guard let self else { return }
                await self.load()
                if self.full?.items.first(where: { $0.id == item.id })?.lat != nil { return }
            }
        }
    }
    func delete(item id: Int) async {
        await run { try await service.deleteItem(id); withAnimation { full?.items.removeAll { $0.id == id } } }
    }

    // MARK: Checklist
    @discardableResult
    func addTask(_ title: String, list: TaskList, due: String? = nil, onlyMe: Bool = false, category: PackCategory? = nil) async -> Bool {
        await run {
            var body: Fields = ["title": .string(title), "list": .string(list.rawValue), "due_date": .text(due)]
            if onlyMe { body["private"] = .bool(true) }
            // Left out when automatic: the server sorts it by its words.
            if let category { body["category"] = .string(category.rawValue) }
            let tasks = try await service.addTask(trip: id, body)
            withAnimation(Theme.spring) { full?.tasks = tasks }
        }
    }
    @discardableResult
    func updateTask(_ id: Int, _ body: Fields) async -> Bool {
        await run {
            let tasks = try await service.updateTask(id, body)
            withAnimation(Theme.spring) { full?.tasks = tasks }
            await Reminders.sync(tasks: tasks, tripTitle: trip?.title ?? String(localized: "Trip"))
        }
    }
    @discardableResult
    func toggle(task: TripTask) async -> Bool {
        func show(_ done: Bool) {
            if let i = full?.tasks.firstIndex(where: { $0.id == task.id }) { withAnimation(Theme.spring) { full?.tasks[i].done = done } }
        }
        show(!task.done)
        let ok = await updateTask(task.id, ["done": .bool(!task.done)])
        // Not saved: the tick goes back to what the list has.
        if !ok { show(task.done) }
        return ok
    }
    @discardableResult
    func deleteTask(_ id: Int) async -> Bool {
        await run { let t = try await service.deleteTask(id); withAnimation { full?.tasks = t } }
    }
    /// The packing list changed on the server.
    func packed(_ tasks: [TripTask]) async {
        withAnimation(Theme.spring) { full?.tasks = tasks }
        await Reminders.sync(tasks: tasks, tripTitle: trip?.title ?? String(localized: "Trip"))
    }

    // AI-suggested checklist
    /// Asking the AI for the trip's to-dos and packing (the loading row).
    var suggestingTasks = false
    /// The last "Suggest with AI" found nothing that isn't on the list already.
    var nothingNewToSuggest = false
    /// Why the last try failed, shown with a retry where the suggestions go.
    var suggestFailed: String?
    private var autoSuggested = false

    /// Once: an owner or editor opening a checklist nobody has had suggested yet gets suggestions without asking.
    func autoSuggestTasks() async {
        guard !autoSuggested, canEdit, let t = trip, t.checklistAiAt == nil else { return }
        autoSuggested = true
        await suggestTasks(auto: true)
    }

    /// New pending suggestions with a why (passport, visa, clothes for the weather…), replacing the earlier pending ones.
    /// A failure waits inside the suggestions, for whoever opens them.
    func suggestTasks(auto: Bool = false) async {
        guard !suggestingTasks else { return }
        withAnimation(Theme.spring) { suggestingTasks = true; nothingNewToSuggest = false; suggestFailed = nil }
        do {
            let r = try await service.suggestTasks(trip: id)
            // Not in the free plan: the automatic run stays quiet, the button offers the plans and then does it.
            if r.planRequired == true {
                withAnimation(Theme.spring) { suggestingTasks = false }
                if !auto, let ask = PlanGate.shared.ask, await ask(PlanNeed(code: "plan_required", feature: "templates", tripId: id)) { await suggestTasks() }
                return
            }
            withAnimation(Theme.spring) {
                full?.tasks = r.tasks
                full?.trip.checklistAiAt = r.checklistAiAt ?? ISO8601DateFormatter().string(from: Date())
                nothingNewToSuggest = !auto && r.suggested == 0
                suggestingTasks = false
            }
        } catch {
            withAnimation(Theme.spring) {
                suggestingTasks = false
                suggestFailed = error.localizedDescription
            }
        }
    }

    /// Accept every suggestion shown; Undo puts them all back as suggestions.
    func acceptAll(_ tasks: [TripTask]) async {
        var accepted: [TripTask] = []
        await run {
            for t in tasks where t.ai == .pending {
                let list = try await service.updateTask(t.id, ["ai": "accepted"])
                accepted.append(t)
                withAnimation(Theme.spring) { full?.tasks = list }
            }
        }
        guard !accepted.isEmpty else { return }
        let done = accepted
        let goals = Set(done.compactMap(\.goalId))
        for g in goals { await refreshGoal(g) }
        note(String(localized: "Accepted \(done.count) suggestions")) {
            for t in done {
                if let list = try? await self.service.updateTask(t.id, ["ai": "pending"]) { withAnimation(Theme.spring) { self.full?.tasks = list } }
            }
            for g in goals { await self.refreshGoal(g) }
        }
    }

    // MARK: Shopping
    @discardableResult
    func addShopping(_ body: Fields) async -> Bool {
        await run { let s = try await service.addShopping(trip: id, body); withAnimation(Theme.spring) { full?.shopping = s } }
    }
    func toggle(shop: ShopItem) async {
        await run { let s = try await service.updateShopping(shop.id, ["bought": .bool(!shop.bought)]); withAnimation(Theme.spring) { full?.shopping = s } }
        // What's bought counts as spent.
        if budget != nil { await loadBudget() }
    }
    func deleteShopping(_ id: Int) async {
        let bought = full?.shopping?.first { $0.id == id }?.bought == true
        await run { let s = try await service.deleteShopping(id); withAnimation { full?.shopping = s } }
        if bought, budget != nil { await loadBudget() }
    }

    func setShopping(_ id: Int, _ body: Fields) async {
        await run { let s = try await service.updateShopping(id, body); withAnimation(Theme.spring) { full?.shopping = s } }
    }

    // MARK: AI Concierge
    var goals: [Goal] { full?.goals ?? [] }
    func goal(_ id: Int) -> Goal? { full?.goals?.first { $0.id == id } }
    private func put(_ g: Goal) {
        withAnimation(Theme.spring) {
            // Build the new list first: reading `full` inside its own optional-chained write trips Swift's exclusivity check.
            var list = full?.goals ?? []
            if let i = list.firstIndex(where: { $0.id == g.id }) { list[i] = g } else { list.append(g) }
            full?.goals = list
        }
    }

    /// A new goal: the server starts searching at once. Returns its id.
    func addGoal(_ body: Fields) async -> Int? {
        var id: Int?
        await run { let g = try await service.addGoal(trip: self.id, body); put(g); id = g.id }
        return id
    }
    /// While a goal searches; once it's done, the lists are reloaded for its suggestions.
    func refreshGoal(_ id: Int) async {
        let was = goal(id)?.status
        guard let g = try? await service.goal(id) else { return }
        put(g)
        if was == .working || was == .new, !g.isWorking { await load() }
    }
    func editGoal(_ id: Int, _ body: Fields) async -> Bool {
        await run {
            put(try await service.updateGoal(id, body))
            put(try await service.searchGoal(id, widen: false))
        }
    }
    func searchGoal(_ id: Int, widen: Bool = false) async {
        await run { put(try await service.searchGoal(id, widen: widen)) }
    }
    func deleteGoal(_ id: Int) async {
        await run {
            let r = try await service.deleteGoal(id)
            withAnimation(Theme.spring) {
                full?.goals = r.goals
                if let s = r.shopping { full?.shopping = s }
                if let t = r.tasks { full?.tasks = t }
            }
        }
    }
    func dismissPlace(goal: Int, place: Int, _ dismissed: Bool = true) async {
        await run { let c = try await service.setGoalPlace(goal: goal, place: place, dismissed: dismissed); put(c.goal) }
        if dismissed, let p = self.goal(goal)?.places?.first(where: { $0.id == place }) {
            note(String(localized: "Hidden: \(p.name)")) { await self.dismissPlace(goal: goal, place: place, false) }
        }
    }
    @discardableResult
    func schedule(goal: Int, place: Int, date: String?, time: String?) async -> Bool {
        await run {
            let r = try await service.scheduleGoalPlace(goal: goal, place: place, date: date, time: time)
            put(r.goal)
            withAnimation(Theme.spring) { full?.items.append(r.item) }
        }
    }

    /// Accept or dismiss a suggested item; Undo puts it back as a suggestion.
    func decide(_ s: ShopItem, _ mark: AIMark) async {
        let ok = await run {
            let list = try await service.updateShopping(s.id, ["ai": .string(mark.rawValue)])
            withAnimation(Theme.spring) { full?.shopping = list }
        }
        guard ok else { return }
        if let g = s.goalId { await refreshGoal(g) }
        note(mark == .accepted ? String(localized: "Added to Shopping: \(s.title)") : String(localized: "Dismissed: \(s.title)")) {
            let list = try? await self.service.updateShopping(s.id, ["ai": "pending"])
            if let list { withAnimation(Theme.spring) { self.full?.shopping = list } }
            if let g = s.goalId { await self.refreshGoal(g) }
        }
    }
    func decide(_ t: TripTask, _ mark: AIMark) async {
        let ok = await run {
            let list = try await service.updateTask(t.id, ["ai": .string(mark.rawValue)])
            withAnimation(Theme.spring) { full?.tasks = list }
        }
        guard ok else { return }
        if let g = t.goalId { await refreshGoal(g) }
        note(mark == .accepted ? String(localized: "Added to Checklist: \(t.title)") : String(localized: "Dismissed: \(t.title)")) {
            let list = try? await self.service.updateTask(t.id, ["ai": "pending"])
            if let list { withAnimation(Theme.spring) { self.full?.tasks = list } }
            if let g = t.goalId { await self.refreshGoal(g) }
        }
    }
    func note(_ text: String, revert: @escaping @MainActor () async -> Void) {
        withAnimation(Theme.spring) { undo = UndoNote(text: text, revert: revert) }
    }

    // Shopping lists
    func addList(_ name: String) async -> Int? {
        var made: Int?
        await run {
            let lists = try await service.addShopList(trip: id, name: name)
            withAnimation(Theme.spring) { full?.shopLists = lists }
            made = lists.first { $0.name == name.trimmingCharacters(in: .whitespaces) }?.id
        }
        return made
    }
    func renameList(_ id: Int, _ name: String) async {
        await run { let l = try await service.renameShopList(id, name: name); withAnimation { full?.shopLists = l } }
    }
    func deleteList(_ id: Int) async {
        await run {
            let r = try await service.deleteShopList(id)
            withAnimation(Theme.spring) { full?.shopLists = r.shopLists; if let s = r.shopping { full?.shopping = s } }
        }
    }

    // MARK: Budget
    /// The whole trip's limit; the categories keep theirs. The budget is read again first, so a category's limit somebody
    /// else changed meanwhile isn't put back. Returns what went wrong, nil when it's saved.
    func setBudget(total: Double) async -> String? {
        do {
            let now = try await service.budget(trip: id)
            let b = try await service.setBudget(trip: id, now.limits(total: total))
            withAnimation(Theme.spring) { budget = b }
        } catch { return error.localizedDescription }
        await load()
        await loadMoney()
        return nil
    }
    @discardableResult
    func addExpense(_ body: Fields) async -> Bool {
        await run { let b = try await service.addExpense(trip: id, body); withAnimation(Theme.spring) { budget = b } }
    }
    func updateExpense(_ id: Int, _ body: Fields) async -> Bool {
        await run { let b = try await service.updateExpense(id, body); withAnimation(Theme.spring) { budget = b } }
    }
    /// Writes a payment down if the balance is still `seen`. When it changed, nothing is written: the balances are read again
    /// and `now` is the new amount.
    func settle(_ body: Fields, seen: Double) async -> (ok: Bool, now: Double?) {
        var fields = body; fields["expected"] = .number(seen)
        do { let b = try await service.addSettlement(trip: id, fields); withAnimation(Theme.spring) { budget = b }; return (true, nil) }
        catch let e as APIError where e.reason == "balance_changed" { await loadBudget(); return (false, e.amount ?? 0) }
        catch { withAnimation { self.error = error.localizedDescription }; return (false, nil) }
    }
    func undoSettlement(_ settlement: Int) async {
        await run { let b = try await service.deleteSettlement(settlement); withAnimation(Theme.spring) { budget = b } }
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
            withAnimation { chat.append(ChatMessage(role: "assistant", content: String(localized: "I couldn't answer that: \(error.localizedDescription)"))) }
        }
    }
    func apply(_ action: AIAction, index: Int, in message: ChatMessage) async {
        let before = full?.items.first { $0.id == action.id }
        var changed: Item?
        let ok = await run { changed = try await service.apply(action, trip: id) }
        guard ok else { return }
        if let m = chat.firstIndex(where: { $0.id == message.id }) {
            withAnimation(Theme.spring) {
                _ = chat[m].applied.insert(index)
                if let changed, let undo = PlanUndo(action, before: before, after: changed) { chat[m].undo = (chat[m].undo ?? [:]).merging([index: undo]) { $1 } }
            }
        }
        await load()
    }
    /// Takes back a plan Ask AI added or changed; the suggestion can be applied again.
    func takeBack(index: Int, in message: ChatMessage) async {
        guard let undo = chat.first(where: { $0.id == message.id })?.undo?[index] else { return }
        var gone = false
        guard await run({ gone = try await service.undo(undo, trip: id) }) else { return }
        // Edited since: it stays, and loading it again takes Undo away.
        guard gone else { return await load() }
        if let m = chat.firstIndex(where: { $0.id == message.id }) {
            withAnimation(Theme.spring) { chat[m].applied.remove(index); chat[m].undo?[index] = nil }
        }
        await load()
    }

    /// Puts the ticked suggestions on their lists. Returns the ones that were there already, nil when it failed.
    func addPicks(in message: UUID) async -> [String]? {
        guard let m = chat.first(where: { $0.id == message }) else { return nil }
        let sent = m.picks.chosen
        var done: PicksAdded?
        guard await run({ done = try await service.addPicks(trip: id, sent.map { $0.body(m.actions.indices.contains($0.ai) ? m.actions[$0.ai] : nil) }) }), let done else { return nil }
        if let i = chat.firstIndex(where: { $0.id == message }) { withAnimation(Theme.spring) { chat[i].picks.mark(sent: sent, added: done.added) } }
        await load()
        return done.kept.map(\.title)
    }
    /// Takes the added ones back. Returns those that changed since and so stay, nil when it failed.
    func undoPicks(in message: UUID) async -> [String]? {
        let sent = chat.first { $0.id == message }?.picks.compactMap(\.added) ?? []
        var done: PicksUndone?
        guard await run({ done = try await service.undoPicks(trip: id, sent) }), let done else { return nil }
        if let i = chat.firstIndex(where: { $0.id == message }) { withAnimation(Theme.spring) { chat[i].picks.unmark(sent, left: done.left) } }
        await load()
        return done.left.map(\.title)
    }
}
typealias Fields = [String: JSON]

/// "Added to Shopping: … · Undo" after a Concierge decision.
struct UndoNote: Identifiable {
    let id = UUID()
    var text: String
    var revert: @MainActor () async -> Void
}
