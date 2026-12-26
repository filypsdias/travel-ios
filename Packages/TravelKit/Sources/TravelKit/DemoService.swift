import Foundation

/// A made-up family trip kept in memory: the app's demo mode, the simulator walkthrough and previews.
/// Names, prices and codes are invented; nothing here comes from a real account.
public actor DemoService: TravelService {
    public nonisolated var isDemo: Bool { true }
    let conciergeOn: Bool
    let flightPrices: Bool
    let pricesDown: Bool
    var full: TripFull
    var budgetData: BudgetData
    var split = DemoSplit()
    var myPixKey: PixKey?
    var settings: AISettings
    var notifyPrefs = NotifyPrefs()
    /// Each flight's own reminders, and those already checked in (FlightReminders.swift).
    var flightChoices: [Int: FlightReminders.Choices] = [:]
    var flightsCheckedIn: Set<Int> = []
    /// Money alerts (MoneyAlerts.swift): the choices, and whether to show a made-up day over its target.
    var moneyPrefs = MoneyAlerts.Prefs()
    var moneySample = false
    /// Holidays and closures (Closures.swift): whether to show the made-up ones, and the ones hidden.
    var closureSample = false
    var closuresHidden: Set<String> = []
    var pushPrefs = PushPrefs()
    var proactivePrefs = ProactivePrefs()
    var demoCards = DemoData.cards
    var cardsOn = true
    var cardsClash = false
    var swapped: (out: [Item], added: [Int]) = ([], [])
    var demoInbox: [InboxItem]?
    var nextId = 1000
    var planned: [Int: TripFull] = [:]
    /// Trips deleted in this session.
    var removed: Set<Int> = []
    var deleted = false
    /// Maria's trip, shared with Alex as view only.
    var shared: TripFull
    var left = false
    var code: ShareCode?
    var pending: [PendingInvite]
    /// Trips joined in this session, from an invite or a code.
    var joined: [PendingInvite] = []
    /// When each new goal's search started: the demo plays "working" for a few seconds, then shows the places.
    var goalStarted: [Int: Date] = [:]
    let today: Date
    var user = User(id: 1, email: "alex@example.com", name: "Alex", isAdmin: true, hasPassword: true, createdAt: "2026-03-02T10:00:00Z",
                    homeCity: "Brasília", homeAirport: "BSB", homeAirportCity: "Brasília", currency: "BRL", picture: DemoData.picture(1, "Alex"))
    /// A photo picked in the demo, served back as /pictures/1 (kept in memory only).
    var photo: Data?

    /// UI tests (-manyTrips): more made-up trips, to check the wallet with a long list.
    var extras: [TripSummary] = []

    /// UI tests (-plans): plans are on sale, and Alex has used the free AI requests (DemoPlans.swift). nil: payments are off.
    var plans: DemoPlans?
    /// Alex's clothes and outfits (DemoWardrobe.swift).
    var closet = DemoWardrobe()
    /// Rest times (DemoFamily.swift): none until one is set.
    var rests: [RestTime] = []
    /// Relatives following Alex's trip (Guests.swift), and trips Alex follows (UI tests: -guestTrips).
    var relatives: [Guest] = []
    var followed: [SharedTrip] = []
    /// Routes in Price Watch (DemoPriceWatch.swift): empty unless a UI test asks for made-up ones (-priceWatch).
    var fares: DemoPriceWatch

    public init(today: Date = Date(), manyTrips: Bool = false, plans: Bool = false, priceWatch: Bool = false, guestTrips: Bool = false, moneyAlerts: Bool = false, closures: Bool = false, suggestions: Bool = false, concierge: Bool = false, flightPrices: Bool = false, pricesDown: Bool = false) {
        conciergeOn = concierge
        self.flightPrices = flightPrices
        self.pricesDown = pricesDown
        closureSample = closures
        if suggestions { demoCards.append(DemoData.fullDay); cardsClash = true }
        self.today = today
        moneySample = moneyAlerts
        if guestTrips { followed = Self.sampleFollowed }
        fares = DemoPriceWatch(today: today, sample: priceWatch)
        if plans || priceWatch { self.plans = DemoPlans() }
        if priceWatch { self.plans?.purchases = [DemoPriceWatch.addOn] }
        if manyTrips { extras = DemoData.extraTrips }
        full = DemoData.trip(today: today)
        DemoData.addConcierge(&full)
        // The Store screenshots keep the checklist they had: its suggestions only show when asked for.
        if !DemoStrings.table.isEmpty { full.trip.checklistAiAt = "2026-12-01T09:00:00Z" }
        shared = DemoData.sharedTrip
        code = DemoData.shareCode(today: today, role: .viewer, code: "LX7K4P9Q")
        pending = [DemoData.invite]
        budgetData = DemoData.budget
        settings = AISettings(provider: "builtin", model: "demo", hasKey: false, keyHint: nil, providers: DemoData.providers)
    }

    func newId() -> Int { nextId += 1; return nextId }

    public func me() async throws -> Me {
        if deleted { throw APIError(status: 401, message: "Signed out") }
        SocialImportSwitch.on = true
        ConciergeSearchSwitch.on = conciergeOn
        return Me(user: user, timezone: "America/Sao_Paulo", payments: plans != nil, priceWatch: plans != nil, sharedPosts: true, conciergeSearch: conciergeOn)
    }
    public func trips() async throws -> [TripSummary] {
        if deleted { throw APIError(status: 401, message: "Signed out") }
        let t = full.trip
        let made = planned.values.sorted { $0.trip.id > $1.trip.id }.map { p in
            DemoData.wallet(TripSummary(id: p.trip.id, title: p.trip.title, destinations: p.trip.destinations, startDate: p.trip.startDate, endDate: p.trip.endDate, travelers: p.trip.travelers,
                        role: .owner, itemCount: p.items.count, photoCount: 0, memberCount: 1, cover: nil, docWarnings: nil, suggestions: 0), p, me: user)
        }
        return DemoStrings.apply((made + [DemoData.wallet(TripSummary(id: t.id, title: t.title, destinations: t.destinations, startDate: t.startDate, endDate: t.endDate, travelers: 4, role: .owner,
                            itemCount: full.items.count, photoCount: full.photos.count, memberCount: full.members.count, cover: t.cover,
                            docWarnings: DocWarnings(bad: 0, warn: full.warningCount), suggestions: 0, headerMode: t.headerMode, headerCredit: t.headerCredit), full, me: user),
                DemoData.pastTrip]
            + extras
            + (left ? [] : [DemoData.summary(shared, me: user)])
            + joined.map { DemoData.summary(DemoData.joinedTrip($0, me: user), me: user) }
        ).filter { !removed.contains($0.id) })
    }
    public func trip(_ id: Int) async throws -> TripFull {
        if id == shared.trip.id && !left { return DemoStrings.apply(shared) }
        if let j = joined.first(where: { $0.trip.id == id }) { return DemoStrings.apply(DemoData.joinedTrip(j, me: user)) }
        if let p = planned[id] {
            for g in p.goals ?? [] where g.status == .working { try advance(g.id) }
            return DemoStrings.apply(planned[id] ?? p)
        }
        for g in full.goals ?? [] where g.status == .working { try advance(g.id) }
        // Dismissed suggestions are kept for Undo but, as on the server, not listed.
        var f = full
        f.shopping = visibleShopping; f.tasks = visibleTasks
        f.members = f.members.map { m in var m = m; if m.id == user.id { m.name = user.name; m.picture = user.picture }; return m }
        f.plan = plans?.plan(trip: f.trip.id)
        f.family = familyTimes
        return DemoStrings.apply(f)
    }
    public func createTrip(_ body: Body) async throws -> Int { full.trip.id }
    public func updateTrip(_ id: Int, _ body: Body) async throws {
        if let n = body["notes"]?.string { full.trip.notes = n }
        if let t = body["title"]?.string { full.trip.title = t }
        if case .bool(let on) = body["split_on"] { split.on = on }
        if let m = body["split_mode"]?.string.flatMap(SplitMode.init(rawValue:)) { split.mode = m }
        if let v = body["cover_photo_id"] {
            // One of the trip's own photos on the cover, or none: back to the automatic one (src/trips.mjs).
            if let pid = v.number.map(Int.init), let p = full.photos.first(where: { $0.id == pid }) {
                full.trip.coverPhotoId = pid; full.trip.cover = p.urls; full.trip.headerMode = "photo"; full.trip.headerCredit = nil
            } else {
                full.trip.coverPhotoId = nil; useHeader(DemoData.autoHeader, mode: "auto")
            }
        }
    }

    // Trip photo: three made-up Commons results built from the app's bundled covers (see CREDITS.md).
    public func headerOptions(trip: Int, query: String) async throws -> HeaderOptions {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return HeaderOptions(query: "Miami & Orlando", options: DemoData.headerOptions) }
        let words = q.lowercased().split(separator: " ").map(String.init)
        let hits = DemoData.headerOptions.filter { o in words.contains { w in ((o.title ?? "") + " " + o.file).lowercased().contains(w) } }
        return HeaderOptions(query: q, options: hits)
    }
    public func setHeader(trip: Int, file: String) async throws {
        guard let o = DemoData.headerOptions.first(where: { $0.file == file }) else { throw APIError(status: 400, message: "That photo isn't on Wikimedia Commons any more.") }
        full.trip.coverPhotoId = nil
        useHeader(o, mode: "picked")
    }
    public func autoHeader(trip: Int) async throws {
        full.trip.coverPhotoId = nil
        useHeader(DemoData.autoHeader, mode: "auto")
    }
    func useHeader(_ o: HeaderOption, mode: String) {
        full.trip.cover = PhotoURLs(thumb: o.preview, display: o.preview, original: o.preview)
        full.trip.headerMode = mode
        full.trip.headerCredit = HeaderCredit(file: o.file, title: o.title, artist: o.artist, license: o.license, page: o.page)
    }
    public func deleteTrip(_ id: Int) async throws {
        planned[id] = nil
        removed.insert(id)
    }

    public func addItem(trip: Int, _ body: Body) async throws -> Item {
        var item = Item(id: newId(), kind: ItemKind(rawValue: body["kind"]?.string ?? "") ?? .activity, status: ItemStatus(rawValue: body["status"]?.string ?? "") ?? .idea,
                        title: body["title"]?.string ?? "New plan", startDate: body["start_date"]?.string, startTime: body["start_time"]?.string,
                        location: body["location"]?.string, notes: body["notes"]?.string, price: body["price"]?.number, currency: body["currency"]?.string)
        item.url = body["url"]?.string
        item.updatedAt = UUID().uuidString
        full.items.append(item)
        return item
    }
    public func updateItem(_ id: Int, _ body: Body) async throws -> Item {
        guard let i = full.items.firstIndex(where: { $0.id == id }) else { throw APIError(status: 404, message: "Not found") }
        var it = full.items[i]
        if let v = body["title"]?.string { it.title = v }
        if let v = body["kind"]?.string, let k = ItemKind(rawValue: v) { it.kind = k }
        if let v = body["status"]?.string, let s = ItemStatus(rawValue: v) { it.status = s }
        // Like the server: a field sent empty is cleared, one that isn't sent stays.
        for (key, field) in [("start_date", \Item.startDate), ("start_time", \.startTime), ("end_date", \.endDate), ("end_time", \.endTime),
                             ("location", \.location), ("address", \.address), ("url", \.url), ("notes", \.notes),
                             ("confirmation", \.confirmation), ("currency", \.currency)] as [(String, WritableKeyPath<Item, String?>)] {
            if let v = body[key] { it[keyPath: field] = v.string }
        }
        if let v = body["price"] { it.price = v.number }
        it.updatedAt = UUID().uuidString
        full.items[i] = it
        return it
    }
    public func deleteItem(_ id: Int) async throws { full.items.removeAll { $0.id == id } }

    public func budget(trip: Int) async throws -> BudgetData { demoBudget() }
    /// Like the server: what isn't sent is no longer limited.
    public func setBudget(trip: Int, _ body: Body) async throws -> BudgetData {
        if withTrip(trip, { $0.trip.role }) == .viewer { throw APIError(status: 403, message: "Only the owner and editors can do this.") }
        func limit(_ k: String) -> Double? { body[k]?.number.flatMap { $0 > 0 ? $0 : nil } }
        for i in budgetData.categories.indices { budgetData.categories[i].budget = limit(budgetData.categories[i].id) }
        budgetData.overall = limit("total")
        budgetData.totalBudget = budgetData.overall ?? budgetData.categorySum
        return demoBudget()
    }
    public func addExpense(trip: Int, _ body: Body) async throws -> BudgetData {
        let m = try Self.money(body, full.exchange)
        var e = Expense(id: newId(), category: body["category"]?.string ?? "other", title: body["title"]?.string ?? "Expense", date: body["date"]?.string,
                        amount: m.amount, currency: m.currency, payment: body["payment"]?.string, brl: m.total, notes: nil, createdByName: "Alex", createdBy: 1)
        Self.splitting(&e, body)
        budgetData.expenses.insert(e, at: 0)
        count(e, 1)
        return demoBudget()
    }
    public func deleteExpense(_ id: Int) async throws -> BudgetData {
        if let e = budgetData.expenses.first(where: { $0.id == id }) { count(e, -1) }
        budgetData.expenses.removeAll { $0.id == id }
        return demoBudget()
    }

    // Tasks and shopping live on the family trip (owner) or on Maria's shared trip, where Alex is a viewer and the
    // server's rules apply: Alex's own items are private, and on shared items Alex can only tick.
    func withTrip<T>(_ tripId: Int, _ f: (inout TripFull) throws -> T) rethrows -> T {
        if tripId == shared.trip.id { return try f(&shared) }
        if planned[tripId] != nil { return try f(&planned[tripId]!) }
        return try f(&full)
    }
    func tripOf(task id: Int) -> Int { shared.tasks.contains { $0.id == id } ? shared.trip.id : full.trip.id }
    func tripOf(shop id: Int) -> Int { (shared.shopping ?? []).contains { $0.id == id } ? shared.trip.id : full.trip.id }
    static let viewerNo = APIError(status: 403, message: "You can tick this, but only the owner and editors can change it.")

    public func addTask(trip: Int, _ body: Body) async throws -> [TripTask] {
        let id = newId()
        return withTrip(trip) { t in
            let mine = t.trip.role == .viewer || body["private"] == .bool(true)
            t.tasks.append(TripTask(id: id, list: TaskList(rawValue: body["list"]?.string ?? "") ?? .todo, title: body["title"]?.string ?? "To-do",
                                    notes: body["notes"]?.string, dueDate: body["due_date"]?.string, remindDate: body["remind_date"]?.string, remindTime: body["remind_time"]?.string,
                                    done: false, private: mine))
            if t.tasks.last?.list == .packing { t.tasks[t.tasks.count - 1].category = body["category"]?.string ?? DemoData.packCategory(t.tasks[t.tasks.count - 1].title) }
            return t.tasks
        }
    }
    public func updateTask(_ id: Int, _ body: Body) async throws -> [TripTask] {
        try withTrip(tripOf(task: id)) { t in
            guard let i = t.tasks.firstIndex(where: { $0.id == id }) else { return t.tasks }
            if t.trip.role == .viewer && !t.tasks[i].isPrivate && Set(body.keys) != ["done"] { throw Self.viewerNo }
            if let v = body["ai"]?.string {
                guard t.tasks[i].ai != nil, let m = AIMark(rawValue: v) else { throw APIError(status: 400, message: "Only AI suggestions can be accepted or dismissed.") }
                t.tasks[i].ai = m
            }
            if case .bool(let d)? = body["done"] {
                if d && t.tasks[i].ai == .pending { throw APIError(status: 400, message: "Accept the suggestion first.") }
                t.tasks[i].done = d
            }
            if let v = body["title"]?.string { t.tasks[i].title = v }
            if let v = body["due_date"] { t.tasks[i].dueDate = v.string }
            if let v = body["category"], t.tasks[i].list == .packing { t.tasks[i].category = v.string ?? DemoData.packCategory(t.tasks[i].title) }
            Self.retotal(&t)
            return t.tasks.filter { $0.ai != .dismissed }
        }
    }
    public func deleteTask(_ id: Int) async throws -> [TripTask] {
        try withTrip(tripOf(task: id)) { t in
            if t.trip.role == .viewer, t.tasks.first(where: { $0.id == id })?.isPrivate == false { throw Self.viewerNo }
            t.tasks.removeAll { $0.id == id }
            return t.tasks
        }
    }

    /// Like the server: pending suggestions with a why from the trip's place and month, replacing the earlier pending
    /// ones; nothing already on the list (or dismissed) comes back. Viewers can't ask.
    public func suggestTasks(trip: Int) async throws -> TaskSuggestions {
        if let plan = plans?.plan(trip: trip), !plan.covered { return TaskSuggestions(tasks: visibleTasks, suggested: 0, planRequired: true) }
        try? await Task.sleep(nanoseconds: 900_000_000)
        let ids = (0..<DemoData.maxChecklistIdeas).map { _ in newId() }
        let now = ISO8601DateFormatter().string(from: today)
        let day = today
        return try withTrip(trip) { t in
            if t.trip.role == .viewer { throw APIError(status: 403, message: "Only the owner and editors can do this.") }
            t.tasks.removeAll { $0.goalId == nil && $0.ai == .pending }
            var seen = Set(t.tasks.map { $0.title.lowercased() })
            var n = 0
            for idea in DemoData.checklistIdeas(for: t.trip) where n < ids.count && seen.insert(idea.title.lowercased()).inserted {
                let due = idea.list == .todo ? DemoData.dueDate(start: t.trip.startDate, daysBefore: idea.daysBefore, today: day) : nil
                t.tasks.append(TripTask(id: ids[n], list: idea.list, title: idea.title, dueDate: due, done: false, ai: .pending, aiWhy: idea.why))
                n += 1
            }
            t.trip.checklistAiAt = now
            return TaskSuggestions(tasks: DemoStrings.apply(t.tasks.filter { $0.ai != .dismissed }), suggested: n, checklistAiAt: now)
        }
    }

    public func addShopping(trip: Int, _ body: Body) async throws -> [ShopItem] {
        let id = newId()
        return withTrip(trip) { t in
            let mine = t.trip.role == .viewer || body["private"] == .bool(true)
            t.shopping = (t.shopping ?? []) + [ShopItem(id: id, title: body["title"]?.string ?? "Item", url: body["url"]?.string, store: body["store"]?.string, price: body["price"]?.number,
                                                        currency: body["currency"]?.string ?? "USD", qty: Int(body["qty"]?.number ?? 1), who: body["who"]?.string, notes: body["notes"]?.string,
                                                        bought: false, private: mine, listId: body["list_id"]?.number.map(Int.init), weightKg: body["weight_kg"]?.number)]
            return t.shopping ?? []
        }
    }
    public func updateShopping(_ id: Int, _ body: Body) async throws -> [ShopItem] {
        try withTrip(tripOf(shop: id)) { t in
            guard let i = t.shopping?.firstIndex(where: { $0.id == id }) else { return t.shopping ?? [] }
            if t.trip.role == .viewer && t.shopping?[i].isPrivate == false { throw APIError(status: 403, message: "Only the owner and editors can change the shared list.") }
            if let v = body["ai"]?.string {
                guard t.shopping?[i].ai != nil, let m = AIMark(rawValue: v) else { throw APIError(status: 400, message: "Only AI suggestions can be accepted or dismissed.") }
                t.shopping?[i].ai = m
            }
            if case .bool(let b)? = body["bought"] {
                if b && t.shopping?[i].ai == .pending { throw APIError(status: 400, message: "Accept the suggestion first.") }
                t.shopping?[i].bought = b
            }
            if let v = body["title"]?.string { t.shopping?[i].title = v }
            if let v = body["list_id"] { t.shopping?[i].listId = v.number.map(Int.init) }
            if let v = body["weight_kg"] { t.shopping?[i].weightKg = v.number }
            Self.retotal(&t)
            return (t.shopping ?? []).filter { $0.ai != .dismissed }
        }
    }
    public func deleteShopping(_ id: Int) async throws -> [ShopItem] {
        try withTrip(tripOf(shop: id)) { t in
            if t.trip.role == .viewer, t.shopping?.first(where: { $0.id == id })?.isPrivate == false { throw APIError(status: 403, message: "Only the owner and editors can change the shared list.") }
            t.shopping?.removeAll { $0.id == id }
            return t.shopping ?? []
        }
    }

    public func addTraveller(trip: Int, name: String?, isSelf: Bool) async throws -> [Traveller] {
        full.travellers.append(Traveller(id: newId(), name: isSelf ? "Alex" : (name ?? "Traveller"), sort: full.travellers.count, userId: isSelf ? 1 : nil,
                                         documents: DocKind.offered.dropLast().map { Document(id: newId(), kind: $0, status: .todo) }))
        return full.travellers
    }
    public func renameTraveller(_ id: Int, name: String) async throws -> [Traveller] {
        if let i = full.travellers.firstIndex(where: { $0.id == id }) { full.travellers[i].name = name }
        return full.travellers
    }
    public func removeTraveller(_ id: Int) async throws -> [Traveller] { full.travellers.removeAll { $0.id == id }; return full.travellers }
    public func addDocument(traveller: Int, _ body: Body) async throws -> [Traveller] {
        if let i = full.travellers.firstIndex(where: { $0.id == traveller }) {
            full.travellers[i].documents.append(Document(id: newId(), kind: DocKind(rawValue: body["kind"]?.string ?? "") ?? .other, label: body["label"]?.string, status: .todo))
        }
        return full.travellers
    }
    public func updateDocument(_ id: Int, _ body: Body) async throws -> [Traveller] {
        mutateDoc(id) { d in
            if let s = body["status"]?.string, let st = DocStatus(rawValue: s) { d.status = st }
            if let e = body["expires"] { d.expires = e.string }
            if let l = body["label"]?.string { d.label = l }
        }
        return full.travellers
    }
    public func deleteDocument(_ id: Int) async throws -> [Traveller] {
        for i in full.travellers.indices { full.travellers[i].documents.removeAll { $0.id == id } }
        return full.travellers
    }
    public func setDocumentFile(_ id: Int, data: Data, name: String, type: String) async throws -> [Traveller] {
        mutateDoc(id) { $0.file = DocFile(name: name, type: type, size: data.count, url: "/documents/\(id)/file") }
        return full.travellers
    }
    public func removeDocumentFile(_ id: Int) async throws -> [Traveller] { mutateDoc(id) { $0.file = nil }; return full.travellers }
    func mutateDoc(_ id: Int, _ f: (inout Document) -> Void) {
        for i in full.travellers.indices { if let j = full.travellers[i].documents.firstIndex(where: { $0.id == id }) { f(&full.travellers[i].documents[j]) } }
    }

    public func deletePass(_ id: Int) async throws -> [Pass] { full.passes?.removeAll { $0.id == id }; return full.passes ?? [] }

    public func inviteMember(trip: Int, email: String, role: Role) async throws -> [SentInvite] {
        let e = email.trimmingCharacters(in: .whitespaces).lowercased()
        guard e.contains("@"), e.contains(".") else { throw APIError(status: 400, message: "Enter a valid email address.") }
        // In the demo, addresses at example.com have accounts; anything else gets the server's answer for "no account".
        guard e.hasSuffix("@example.com") else { throw APIError(status: 404, message: "No Tripola account uses that email. Send them the invite code instead.") }
        if full.members.contains(where: { $0.email == e }) { throw APIError(status: 409, message: "They're already on this trip.") }
        if (full.invites ?? []).contains(where: { $0.email == e }) { throw APIError(status: 409, message: "You already invited them.") }
        let name = e.components(separatedBy: "@").first?.capitalized ?? e
        full.invites = (full.invites ?? []) + [SentInvite(id: newId(), userId: nil, email: e, name: name, role: role, createdAt: nil)]
        return full.invites ?? []
    }
    public func cancelInvite(trip: Int, invite: Int) async throws -> [SentInvite] { full.invites?.removeAll { $0.id == invite }; return full.invites ?? [] }
    public func setRole(trip: Int, member: Int, role: Role) async throws -> [Member] {
        guard let i = full.members.firstIndex(where: { $0.id == member }) else { throw APIError(status: 404, message: "Not shared with that person.") }
        if role == .owner {
            // Handing over the trip: the old owner stays on as an editor, as on the server.
            if let o = full.members.firstIndex(where: { $0.role == .owner }) { full.members[o].role = .editor }
            full.trip.role = member == user.id ? .owner : .editor
        }
        full.members[i].role = role
        return full.members
    }
    public func removeMember(trip: Int, member: Int) async throws {
        if trip == shared.trip.id { left = true; return }
        full.members.removeAll { $0.id == member }
    }

    public func shareCode(trip: Int) async throws -> ShareCode? { code }
    public func newShareCode(trip: Int, role: Role) async throws -> ShareCode {
        let c = DemoData.shareCode(today: today, role: role, code: code == nil || code?.code == "LX7K4P9Q" ? "M3RT6WQA" : "LX7K4P9Q")
        code = c
        return c
    }
    public func setShareRole(trip: Int, role: Role) async throws -> ShareCode {
        guard var c = code else { throw APIError(status: 404, message: "There's no invite code. Make one first.") }
        c.role = role; code = c
        return c
    }
    public func revokeShareCode(trip: Int) async throws { code = nil }
    public func pendingInvites() async throws -> [PendingInvite] { pending }
    public func acceptInvite(_ id: Int) async throws -> JoinResult {
        guard let i = pending.first(where: { $0.id == id }) else { throw APIError(status: 404, message: "Invite not found.") }
        pending.removeAll { $0.id == id }
        joined.append(i)
        return JoinResult(tripId: i.trip.id, role: i.role, joined: true)
    }
    public func declineInvite(_ id: Int) async throws -> [PendingInvite] { pending.removeAll { $0.id == id }; return pending }
    public func joinPreview(code raw: String) async throws -> JoinPreview {
        let c = ShareCodes.clean(raw)
        if let mine = code, c == mine.code { return JoinPreview(trip: DemoData.card(full.trip, owner: "Alex"), role: mine.role, memberRole: .owner, expiresAt: mine.expiresAt) }
        // Codes starting ZZ have ended, so the walkthrough can show a code that doesn't work.
        guard ShareCodes.looksValid(c), !c.hasPrefix("ZZ") else { throw APIError(status: 404, message: "That code is wrong or has expired. Ask for a new one.") }
        return JoinPreview(trip: DemoData.chapada, role: .editor, memberRole: nil, expiresAt: nil)
    }
    public func join(code raw: String) async throws -> JoinResult {
        let p = try await joinPreview(code: raw)
        if let r = p.memberRole { return JoinResult(tripId: p.trip.id, role: r, joined: false) }
        if !joined.contains(where: { $0.trip.id == p.trip.id }) { joined.append(PendingInvite(id: newId(), role: p.role, invitedBy: p.trip.ownerName ?? "", trip: p.trip)) }
        return JoinResult(tripId: p.trip.id, role: p.role, joined: true)
    }

    public func uploadPhoto(trip: Int, data: Data, name: String, takenAt: Date?) async throws -> Photo {
        let p = Photo(id: newId(), caption: "", takenAt: nil, width: nil, height: nil, urls: nil)
        full.photos.append(p)
        return p
    }
    public func putPhotoVariant(_ id: Int, variant: String, jpeg: Data) async throws {}
    public func deletePhoto(_ id: Int) async throws { full.photos.removeAll { $0.id == id } }

    public func conciergeParse(trip: Int, text: String) async throws -> ConciergeReading {
        var r = ConciergeRequest(kind: .flights, trip: full.trip, travellers: full.travellers)
        r.origin = "GRU"
        return ConciergeReading(request: r)
    }
    /// A search address only, as the server does without a price provider. UI tests can ask for prices marked as examples
    /// (-flightPrices, for every kind), or for a provider that didn't answer (-pricesDown).
    public func conciergeSearch(trip: Int, request r: ConciergeRequest) async throws -> ConciergeResult {
        let (site, host, path) = switch r.kind {
        case .flights: ("Google Flights", "www.google.com", "/travel/flights")
        case .hotels: ("Booking.com", "www.booking.com", "/searchresults.html")
        case .attractions: ("GetYourGuide", "www.getyourguide.com", "/s/")
        }
        let link = "https://\(host)\(path)"
        var result = ConciergeResult(offers: [], source: nil, handoff: ConciergeHandoff(site: site, host: host, url: link, leftOut: r.budget == nil ? [] : ["budget"]))
        result.request = r
        if pricesDown { result.pricesUnavailable = true }
        guard flightPrices else { return result }
        let checked = Date().formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        let currency = r.currency.isEmpty ? "BRL" : r.currency
        result.source = "Example data"
        switch r.kind {
        case .flights:
            let rows = [("08:00 → 16:30", 3210.0), ("11:15 → 21:05", 3580.0), ("22:40 → 09:10 +1", 4125.0)]
            result.offers = rows.enumerated().map { i, row in
                ConciergeOffer(id: "example-\(i)", title: "EXAMPLE \(i + 1) · \(row.0)", seller: "Example data", total: row.1,
                               currency: currency, url: link, checkedAt: checked)
            }
            result.priceNotes = (r.children.isEmpty ? [] : ["children_as_adults"]) + (r.bags == "checked" ? ["bags_extra"] : [])
        case .hotels:
            let nights = max(1, Fmt.date(r.checkin).flatMap { a in Fmt.date(r.checkout).flatMap { Fmt.calendar.dateComponents([.day], from: a, to: $0).day } } ?? 1)
            let rows: [(night: Double, stars: Int?, rating: Double?, reviews: Int?)] = [(480, 4, 4.5, 2310), (615, 5, 4.7, 1184), (390, nil, nil, nil)]
            result.offers = rows.enumerated().map { i, row in
                ConciergeOffer(id: "example-\(i)", title: "EXAMPLE HOTEL \(i + 1)", seller: "Example data", total: row.night * Double(nights * r.rooms), currency: currency,
                               url: "\(link)?example=\(i + 1)", checkedAt: checked, perNight: row.night * Double(r.rooms), nights: nights, stars: row.stars, rating: row.rating, reviews: row.reviews)
            }
            result.priceNotes = ["taxes_extra"]
        case .attractions:
            let rows: [(price: Double, seller: String, tour: Bool, rating: Double?)] = [(120, "", false, 4.6), (145, "Example data", false, 4.6), (260, "Example data", true, nil)]
            result.offers = rows.enumerated().map { i, row in
                ConciergeOffer(id: "example-\(i)", title: "EXAMPLE TICKET \(i + 1)", seller: row.seller, total: row.price, currency: currency,
                               url: "\(link)?example=\(i + 1)", checkedAt: checked, rating: row.rating, from: true, official: row.seller.isEmpty, tour: row.tour)
            }
            result.priceNotes = ["from_price"]
        }
        return result
    }
    public func ask(trip: Int, messages: [ChatMessage]) async throws -> AskReply {
        if let need = plans?.aiNeed(trip: trip) {
            // As LiveService does for a 402: offer the plans, then answer if one was bought.
            guard let offer = PlanGate.shared.ask, await offer(need) else { throw APIError(status: 402, message: PlanNeed.words(need) ?? "Plan needed", reason: need.code, plan: need) }
        }
        try? await Task.sleep(nanoseconds: 900_000_000)
        let q = messages.last?.content.lowercased() ?? ""
        if q.contains("move"), let it = full.items.first(where: { $0.kind == .activity && $0.startDate != nil }), let day = Fmt.date(it.startDate) {
            let next = Fmt.ymd(day.addingTimeInterval(86_400))
            return AskReply(reply: "I can move \(it.title) to the next day.", actions: [AIAction(type: "update_plan", id: it.id, changes: ["start_date": .string(next)])])
        }
        if q.contains("car seat") || q.contains("to-do") || q.contains("todo") {
            return AskReply(reply: "You rented the SUV from Sunshine Cars for R$ 4.280,00, picked up on 22 Apr at MIA. Here is what I'd add to your lists.",
                            actions: [AIAction(type: "add_task", task: ["title": "Book two toddler car seats with the rental", "list": "todo", "due_date": "2027-03-15"]),
                                      AIAction(type: "add_task", task: ["title": "Car seat covers", "list": "packing", "due_date": "2027-04-21"]),
                                      AIAction(type: "add_shopping", item: ["title": "Window shades for the car", "price": 15, "currency": "USD"])])
        }
        return AskReply(reply: "Day 3 is Zoo Miami in the morning, with lunch nearby and a nap back at the hotel. Plan indoor time after 2 pm: April afternoons often bring rain.", actions: [])
    }
    public func notifySettings() async throws -> NotifySettings { NotifySettings(prefs: notifyPrefs, options: .standard) }
    public func saveNotify(_ prefs: NotifyPrefs) async throws -> NotifySettings { notifyPrefs = prefs; return NotifySettings(prefs: prefs, options: .standard) }
    /// The demo never notifies: its flights are made up.
    public func alertFeed() async throws -> AlertFeed { AlertFeed(prefs: notifyPrefs) }
    public func pushSettings() async throws -> PushSettings { PushSettings(prefs: pushPrefs) }
    public func savePush(_ prefs: PushPrefs) async throws -> PushSettings { pushPrefs = prefs; return PushSettings(prefs: prefs) }
    public func registerPush(token: String, sandbox: Bool, timeZone: String) async throws {}
    public func aiSettings() async throws -> AISettings { settings }
    public func saveAI(provider: String, model: String, key: String?) async throws -> AISettings {
        settings.provider = provider; settings.model = model
        if let key, !key.isEmpty { settings.hasKey = true; settings.keyHint = "…" + key.suffix(4) }
        return settings
    }
    public func aiModels(provider: String, key: String?) async throws -> [String] {
        switch provider {
        case "anthropic": ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"]
        case "openai": ["gpt-5", "gpt-5-mini"]
        default: ["demo"]
        }
    }
    public func forgetAI() async throws -> AISettings { settings.hasKey = false; settings.keyHint = nil; settings.provider = "builtin"; return settings }
    /// Made-up places: the demo never asks anyone.
    public func explore(_ query: ExploreQuery) async throws -> [ExploreIdea] {
        try? await Task.sleep(nanoseconds: 600_000_000)
        return [ExploreIdea(city: "Sample Bay", country: "Demoland", why: "Calm beaches and an aquarium for a family day.", when: "Example: March to May is mild."),
                ExploreIdea(city: "Example Hills", country: "Demoland", why: "Easy trails and a small animal park.", when: "Example: June to August is dry.")]
    }
    public func plannerChat(messages: [ChatMessage], draft: PlanDraft?, brief: PlanBrief?, answer: PlanAnswer?, edit: String?) async throws -> PlanReply {
        // -slowPlanner keeps the drafting animation up long enough for the UI tests' screenshot (typed turns only).
        let slow = edit == nil && answer == nil && ProcessInfo.processInfo.arguments.contains("-slowPlanner")
        try? await Task.sleep(nanoseconds: slow ? 6_000_000_000 : 1_100_000_000)
        let current = draft ?? PlanDraft()
        var r: PlanReply
        if edit == "mustsee" { plannerMust = .init(); r = DemoPlanner.mustAsk(&plannerMust, draft: current) }
        else if let edit { r = DemoPlanner.edit(edit, draft: current, today: today) }
        else if let answer, answer.topic == "mustsee" { r = DemoPlanner.mustAnswer(answer, &plannerMust, draft: current, today: today) }
        else if let answer {
            r = DemoPlanner.answer(answer, line: messages.last?.content ?? "", draft: current)
            // Like the server: once interests are in, the must-see step comes next (only before a plan exists).
            if answer.topic == "interests", plannerMust.stage == "new", current.days.isEmpty, answer.fields["dontknow"] == nil {
                r = DemoPlanner.mustAsk(&plannerMust, draft: r.draft ?? current)
            }
        }
        else { r = DemoPlanner.turn(messages.last?.content ?? "", draft: current, today: today) }
        if let answer, answer.topic == "who", answer.fields["dontknow"] == nil {
            let ids = answer.fields["needs"]?.array?.compactMap(\.string) ?? []
            plannerNeeds = DemoPlanner.needs.filter { ids.contains($0.id) }.map(\.label)
        }
        r.brief = DemoPlanner.brief(r.draft ?? current, needs: plannerNeeds, must: plannerMust)
        return DemoStrings.apply(r)
    }
    /// What the family needs (stroller, naps…), kept for the brief's Who like the server's brief does.
    var plannerNeeds: [String] = []
    /// The must-see step so far (board 5), kept like the server keeps it in the brief.
    var plannerMust = DemoPlanner.Must()

    public func plannerMustSeeSearch(destination: String, query: String) async throws -> [MustPlace] {
        try? await Task.sleep(nanoseconds: 400_000_000)
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return [] }
        return DemoPlanner.mustCatalog.map(\.place).filter { $0.name.lowercased().contains(q) || ($0.desc ?? "").lowercased().contains(q) }
    }

    /// Planner turns as jobs, like the server's: typed turns count days while they draft.
    var plannerJobs: [String: (task: Task<PlanReply, Error>, started: Date, total: Int, draft: PlanDraft?)] = [:]
    public func plannerStart(messages: [ChatMessage], draft: PlanDraft?, brief: PlanBrief?, answer: PlanAnswer?, edit: String?) async throws -> PlanJob {
        let id = "demo-\(plannerJobs.count + 1)"
        let task = Task { try await self.plannerChat(messages: messages, draft: draft, brief: brief, answer: answer, edit: edit) }
        let total = edit == nil && answer == nil ? 4 : 0
        plannerJobs[id] = (task, Date(), total, draft)
        return PlanJob(job: id, status: "running", progress: .init(done: 0, total: total))
    }
    public func plannerJob(_ id: String) async throws -> PlanJob {
        guard let j = plannerJobs[id] else { throw APIError(status: 404, message: "Not found") }
        let elapsed = Date().timeIntervalSince(j.started)
        // Finished when the turn is (it never waits here: a short sleep lets a quick one land).
        try? await Task.sleep(nanoseconds: 50_000_000)
        let done = Int(elapsed / 1.4)
        if elapsed >= (ProcessInfo.processInfo.arguments.contains("-slowPlanner") && j.total > 0 ? 6 : 1.1) {
            do { return PlanJob(job: id, status: "done", progress: .init(done: j.total, total: j.total), result: try await j.task.value) }
            catch { return PlanJob(job: id, status: "failed", error: error.localizedDescription) }
        }
        // Like the server: the brief as it stands while the days are drafted.
        return PlanJob(job: id, status: "running", progress: .init(done: min(Swift.max(0, j.total - 1), done), total: j.total),
                       brief: j.total > 0 ? DemoPlanner.brief(j.draft ?? PlanDraft(), needs: plannerNeeds, must: plannerMust) : nil)
    }

    // Suggestions: a rainy day with an indoor swap and a night without a stay, on the Miami trip.
    public func cards(trip: Int) async throws -> TripCards {
        guard trip == full.trip.id else { return TripCards(cards: [], on: true) }
        return TripCards(cards: cardsOn ? DemoStrings.apply(demoCards.filter { $0.status != "dismissed" }) : [], on: cardsOn)
    }
    public func setCards(trip: Int, on: Bool) async throws -> Bool { cardsOn = on; return on }
    public func applyCard(trip: Int, card: String, stamp: String?) async throws -> ProactiveCard {
        guard let i = demoCards.firstIndex(where: { $0.id == card }), demoCards[i].canApply, let a = demoCards[i].action else {
            throw APIError(status: 409, message: "This card was applied already.")
        }
        if cardsClash {
            // -suggestions: somebody adds a plan to that day while the swap is on the screen, once.
            cardsClash = false
            full.items.append(Item(id: newId(), kind: .activity, status: .planned, title: "Lunch with Grandma", startDate: demoCards[i].day, startTime: "12:30"))
            throw APIError(status: 409, message: "The plans of that day changed. Look at it again.", reason: "plans_changed")
        }
        swapped = (full.items.filter { a.remove.contains($0.id) }, [])
        for n in full.items.indices where a.remove.contains(full.items[n].id) {
            full.items[n].status = .idea; full.items[n].startDate = nil; full.items[n].startTime = nil; full.items[n].endDate = nil; full.items[n].endTime = nil
        }
        for idea in a.add {
            var item = Item(id: newId(), kind: .activity, status: .idea, title: idea.title, startDate: demoCards[i].day, notes: idea.notes)
            item.tripId = full.trip.id
            swapped.added.append(item.id)
            full.items.append(item)
        }
        demoCards[i].status = "applied"; demoCards[i].canUndo = true
        return DemoStrings.apply(demoCards[i])
    }
    public func undoCard(trip: Int, card: String) async throws -> ProactiveCard {
        guard let i = demoCards.firstIndex(where: { $0.id == card }), demoCards[i].canUndo == true else { throw APIError(status: 409, message: "There's nothing to restore.") }
        full.items.removeAll { swapped.added.contains($0.id) }
        for was in swapped.out { if let n = full.items.firstIndex(where: { $0.id == was.id }) { full.items[n] = was } }
        swapped = ([], [])
        demoCards[i].status = "new"; demoCards[i].canUndo = nil
        return DemoStrings.apply(demoCards[i])
    }
    public func dismissCard(trip: Int, card: String) async throws {
        if let i = demoCards.firstIndex(where: { $0.id == card }) { demoCards[i].status = "dismissed" }
    }
    public func proactiveSettings() async throws -> ProactivePrefs { proactivePrefs }
    public func saveProactive(_ prefs: ProactivePrefs) async throws -> ProactivePrefs { proactivePrefs = prefs; return prefs }
    // Notifications inbox: a few pushes from the last days about the Miami trip, two unread.
    func inboxItems() -> [InboxItem] {
        if let demoInbox { return demoInbox }
        let made = DemoData.inbox(trip: full.trip.id, title: full.trip.title, now: today)
        demoInbox = made
        return made
    }
    public func inbox() async throws -> InboxList {
        let items = inboxItems()
        return DemoStrings.apply(InboxList(items: items, unread: items.filter { !$0.read }.count))
    }
    public func inboxItem(_ id: Int) async throws -> InboxItem {
        guard let i = inboxItems().first(where: { $0.id == id }) else { throw APIError(status: 404, message: "This notification has expired or was removed.") }
        return DemoStrings.apply(i)
    }
    public func readInbox(_ id: Int) async throws -> Int {
        var items = inboxItems()
        if let i = items.firstIndex(where: { $0.id == id }) { items[i].read = true }
        demoInbox = items
        return items.filter { !$0.read }.count
    }
    public func readAllInbox() async throws -> InboxList {
        demoInbox = inboxItems().map { var i = $0; i.read = true; return i }
        return try await inbox()
    }
    public func deleteInbox(_ id: Int) async throws -> Int {
        demoInbox = inboxItems().filter { $0.id != id }
        return demoInbox!.filter { !$0.read }.count
    }
    public func plannerCreate(draft: PlanDraft, requestId: String) async throws -> Int {
        let id = newId()
        var items: [Item] = []
        for day in draft.days {
            for p in day.places {
                items.append(Item(id: newId(), kind: ItemKind(rawValue: p.kind) ?? .activity, status: .idea, title: p.name, startDate: day.date, startTime: p.time,
                                  location: p.area, address: p.address, notes: p.why, lat: p.lat, lng: p.lng))
            }
        }
        let trip = Trip(id: id, title: draft.title.isEmpty ? draft.destination : draft.title, destinations: draft.destination, startDate: draft.startDate, endDate: draft.endDate,
                        travelers: draft.travelers, notes: "Planned with the AI trip planner.", role: .owner)
        planned[id] = TripFull(trip: trip, members: Array(full.members.prefix(1)), items: items, photos: [], travellers: [], tasks: [], shopping: [], passes: [], fx: full.fx)
        // Each thing they picked becomes an AI Concierge goal, searching from the start, as on the server.
        for pg in draft.goals.prefix(4) {
            let kind = GoalKind(rawValue: pg.kind) ?? .custom
            var prefs: [String: JSON] = ["kid_friendly": .bool(!draft.kids.isEmpty)]
            if !pg.types.isEmpty { prefs["types"] = .array(pg.types.map { .string($0) }) }
            _ = try await addGoal(trip: id, ["kind": .string(kind.rawValue), "title": .string(pg.title), "prompt": .string(pg.prompt), "prefs": .object(prefs)])
        }
        return id
    }
    private var reviews: [Int: TripReview] = [DemoData.pastTrip.id: DemoData.pastReview]
    public func review(trip: Int) async throws -> TripReview {
        var r = reviews[trip] ?? TripReview(status: "none", ended: trip == DemoData.pastTrip.id, regenerationsLeft: 3)
        r.available = .init(days: r.stats?.days ?? 0, photos: r.stats?.photos ?? 0, expenses: r.money?.byCategory.count ?? 0, notes: 2, children: r.people?.filter(\.child).count ?? 0)
        return r
    }
    public func makeReview(trip: Int, notes: Bool, family: Bool) async throws -> TripReview {
        guard var r = reviews[trip], r.ended else { throw APIError(status: 400, message: "The review is made once the trip has ended.") }
        guard r.regenerationsLeft > 0 else { throw APIError(status: 429, message: "This trip's review can't be regenerated again.") }
        try await Task.sleep(for: .seconds(1.2))
        r.version = (r.version ?? 1) + 1
        r.regenerationsLeft -= 1
        r.generatedAt = ISO8601DateFormatter().string(from: Date())
        // The demo keeps the words; without the family part only the children's moments go.
        r.ai?.kids = family ? DemoData.pastReview.ai?.kids ?? [] : []
        reviews[trip] = r
        return try await review(trip: trip)
    }
    /// Demo photos are the bundled cover pictures.
    public nonisolated func reviewPhoto(_ id: Int) -> String { ["asset:cover-lisbon", "asset:cover-miami", "asset:cover-orlando"][id % 3] }

    public func file(_ path: String) async throws -> Data {
        if path.hasPrefix("/pictures/1"), let photo { return photo }
        throw APIError(status: 404, message: "Demo files aren't available.")
    }
    public func signOut() async {}

    /// A small export of the demo account; the real one holds every trip in full.
    public func exportAccount() async throws -> Data {
        let trips = ([full.trip] + planned.values.map(\.trip)).map { t -> JSON in
            ["id": .number(Double(t.id)), "title": .string(t.title), "start_date": .text(t.startDate), "end_date": .text(t.endDate)]
        }
        let doc: JSON = ["exported_at": .string(ISO8601DateFormatter().string(from: Date())), "demo": true,
                         "user": ["id": .number(Double(user.id)), "name": .string(user.name), "email": .string(user.email)], "trips": .array(trips)]
        return try Coders.encoder.encode(doc)
    }
    /// Any password works in the demo; afterwards the trips are gone and every read answers "signed out".
    public func deleteAccount(password: String?) async throws -> DeleteAccountResult {
        guard deleted == false else { throw APIError(status: 401, message: "Signed out") }
        guard let password, !password.isEmpty else { throw APIError(status: 401, message: "That password isn't right.") }
        deleted = true
        return DeleteAccountResult(deletedTrips: 1 + planned.count, transferredTrips: 1)
    }
    public func forgotPassword(email: String) async throws {}
    public func sendVerifyEmail() async throws -> VerifySend { .sent }
    public func setLanguage(_ code: String) async throws { user.lang = code }

    /// Made-up photos, ratings and links, the same for a place every time (the demo never asks a real service).
    public func placesInfo(destination: String, places: [PlaceQuery]) async throws -> PlacesInfo {
        try? await Task.sleep(nanoseconds: 300_000_000)
        let covers = ["asset:cover-orlando", "asset:cover-miami", "asset:cover-lisbon"]
        return PlacesInfo(source: "demo", places: places.prefix(20).map { q in
            let seed = q.name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
            let slug = q.name.lowercased().filter { $0.isLetter || $0.isNumber }
            // One place nobody has rated, to see that too.
            if q.name == "Corner Bakery House" { return PlaceInfo(name: q.name, area: q.area) }
            return PlaceInfo(name: q.name, area: q.area, photo: covers[seed % covers.count], photoCredit: "Tripola demo",
                             rating: 4.1 + Double(seed % 8) / 10, reviews: 120 + seed % 4800, priceLevel: 1 + seed % 3,
                             website: "https://example.com/\(slug)", phone: "+1 407 555 01\(10 + seed % 89)", address: q.area.isEmpty ? destination : q.area,
                             lat: q.lat, lng: q.lng, googleMapsUrl: nil, wikiUrl: "https://en.wikipedia.org/wiki/\(q.name.replacingOccurrences(of: " ", with: "_"))",
                             summary: Fmt.text("A favourite with families: easy to reach, with space for a stroller."),
                             openHours: ["Mon–Fri 9:00 – 18:00", "Sat–Sun 10:00 – 17:00"], ratingSource: "demo")
        })
    }

    public func setAIConsent(_ on: Bool) async throws -> User { var u = user; u.aiConsent = on; return u }
    public func resetPassword(token: String, password: String, deviceName: String) async throws -> PairResult { PairResult(token: "demo", user: user) }

    // Profile: the same checks as the server, kept in memory.
    public func profile() async throws -> ProfileInfo {
        let trips = try await trips()
        let days = Set(trips.flatMap { t -> [String] in
            guard let a = t.startDate, let b = t.endDate, let s = Fmt.date(a), let e = Fmt.date(b), s <= e else { return [] }
            return stride(from: s.timeIntervalSince1970, through: e.timeIntervalSince1970, by: 86_400).prefix(400).map { String(Int($0 / 86_400)) }
        })
        return ProfileInfo(user: user, stats: TravelStats(trips: trips.count, countries: 4, daysAway: days.count))
    }
    public func saveProfile(_ body: Body) async throws -> ProfileInfo {
        if let v = body["name"] {
            let n = (v.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !n.isEmpty else { throw APIError(status: 400, message: "Enter a name.", reason: "name_required") }
            user.name = n
        }
        if let v = body["home_city"] { user.homeCity = v.string.flatMap { $0.isEmpty ? nil : $0 } }
        if let v = body["home_airport"] {
            let c = v.string?.uppercased() ?? ""
            if !c.isEmpty && !Self.airportList.contains(where: { $0.code == c }) { throw APIError(status: 400, message: "That isn't an airport code we know (three letters, like BSB).", reason: "bad_airport") }
            user.homeAirport = c.isEmpty ? nil : c; user.homeAirportCity = Self.airportList.first { $0.code == c }?.city
        }
        if let v = body["currency"] { user.currency = v.string.flatMap { $0.isEmpty ? nil : $0 } }
        if let v = body["birthday"] {
            let b = v.string ?? ""
            if !b.isEmpty && Birthday.parts(b) == nil { throw APIError(status: 400, message: "Pick a day and month for your birthday.", reason: "bad_birthday") }
            user.birthday = b.isEmpty ? nil : b
        }
        let initials = Picture.initials(user.name)
        user.picture?.initials = initials
        return try await profile()
    }
    public func uploadPicture(jpeg: Data) async throws -> ProfileInfo {
        photo = jpeg
        user.picture = Picture(kind: "photo", url: "/pictures/1?v=\(jpeg.count)", initials: Picture.initials(user.name), color: DemoData.picture(1, user.name).color)
        return try await profile()
    }
    public func pickAvatar(_ avatar: String, bg: String) async throws -> ProfileInfo {
        guard Picture.avatars.contains(avatar), Picture.backgrounds.contains(bg) else { throw APIError(status: 400, message: "Pick one of the avatars.", reason: "bad_avatar") }
        photo = nil
        user.picture = Picture(kind: "avatar", avatar: avatar, bg: bg, initials: Picture.initials(user.name), color: DemoData.picture(1, user.name).color)
        return try await profile()
    }
    public func useInitials() async throws -> ProfileInfo {
        photo = nil
        user.picture = Picture(kind: "initials", initials: Picture.initials(user.name), color: DemoData.picture(1, user.name).color)
        return try await profile()
    }
}

public enum DemoData {
    /// What the server's words would say for the items the demo adds. It knows only a few English ones.
    static func packCategory(_ title: String) -> String {
        let s = title.lowercased()
        let words: [(PackCategory, [String])] = [
            (.child, ["stroller", "nappies", "nappy", "changing mat", "toys", "car seat", "comfort"]), (.medicine, ["medicine", "plasters"]),
            (.electronics, ["charger", "adapter", "headphones", "power bank"]), (.documents, ["passport", "insurance", "ticket"]),
            (.toiletries, ["sunscreen", "wipes", "toothbrush"]), (.accessory, ["sunglasses", "hat", "blanket", "umbrella"]),
            (.clothing, ["shirt", "shorts", "swim", "socks", "underwear", "dress", "jacket", "coat", "jumper", "trousers", "shoes", "sandals", "boots", "pyjamas", "sneakers"]),
        ]
        return (words.first { $0.1.contains { s.contains($0) } }?.0 ?? .other).rawValue
    }

    /// The demo people's pictures: drawn avatars for some, initials for others (made-up people).
    static func picture(_ id: Int, _ name: String) -> Picture {
        let colors = ["#0a84ff", "#30b158", "#ff9f0a", "#bf5af2", "#ff375f", "#32ade6", "#5e5ce6", "#a2845e"]
        let avatars: [Int: (String, String)] = [1: ("a01", "cfe7ff"), 2: ("a04", "f6d6f0"), 4: ("a10", "d9f2d4"), 6: ("a07", "fff0b8")]
        let base = Picture(kind: "initials", initials: Picture.initials(name), color: colors[id % colors.count])
        guard let a = avatars[id] else { return base }
        return Picture(kind: "avatar", avatar: a.0, bg: a.1, initials: base.initials, color: base.color)
    }
    static let providers = [
        AIProviderInfo(id: "builtin", label: "Built-in (free)", needsKey: false, defaultModel: "demo", keyUrl: nil),
        AIProviderInfo(id: "anthropic", label: "Claude (Anthropic)", needsKey: true, defaultModel: "claude-sonnet-5-5", keyUrl: "https://console.anthropic.com/settings/keys"),
        AIProviderInfo(id: "openai", label: "ChatGPT (OpenAI)", needsKey: true, defaultModel: "gpt-5-mini", keyUrl: "https://platform.openai.com/api-keys"),
        AIProviderInfo(id: "gemini", label: "Gemini (Google)", needsKey: true, defaultModel: "gemini-2.5-flash", keyUrl: "https://aistudio.google.com/apikey"),
    ]

    // MARK: Sharing

    static func shareCode(today: Date, role: Role, code: String) -> ShareCode {
        let f = ISO8601DateFormatter()
        return ShareCode(code: code, link: "https://tripola.app/j/\(code)", role: role, createdAt: f.string(from: today), expiresAt: f.string(from: today.addingTimeInterval(7 * 86_400)))
    }
    static func card(_ t: Trip, owner: String) -> InviteTrip {
        InviteTrip(id: t.id, title: t.title, destinations: t.destinations, startDate: t.startDate, endDate: t.endDate, ownerName: owner, memberCount: nil)
    }
    static func summary(_ f: TripFull, me: User) -> TripSummary {
        wallet(TripSummary(id: f.trip.id, title: f.trip.title, destinations: f.trip.destinations, startDate: f.trip.startDate, endDate: f.trip.endDate, travelers: f.trip.travelers,
                           role: f.trip.role, itemCount: f.items.count, photoCount: 0, memberCount: f.members.count, cover: nil, docWarnings: nil, suggestions: 0), f, me: me)
    }
    /// The wallet pass fields the server works out (6088f05): names owner first, booked plans, open to-dos and the route.
    static func wallet(_ s: TripSummary, _ f: TripFull, me: User) -> TripSummary {
        var s = s
        let names = f.members.sorted { ($0.role == .owner ? 0 : 1) < ($1.role == .owner ? 0 : 1) }.map(\.name)
        s.members = Array((names.isEmpty ? [me.name] : names).prefix(4))
        let owners = f.members.sorted { ($0.role == .owner ? 0 : 1) < ($1.role == .owner ? 0 : 1) }
        s.people = Array((owners.isEmpty ? [Person(id: me.id, name: me.name, picture: me.picture)]
                          : owners.map { $0.id == me.id ? Person(id: me.id, name: me.name, picture: me.picture) : Person(id: $0.id, name: $0.name, picture: $0.picture) }).prefix(4))
        s.bookedCount = f.items.filter { $0.status == .booked || $0.status == .done }.count
        s.todoOpen = f.tasks.filter { $0.list == .todo && !$0.done }.count
        let flight = f.items.filter { $0.kind == .flight && $0.status != .cancelled }.sorted { ($0.startDate ?? "~") < ($1.startDate ?? "~") }.first
        let ends = (flight?.location ?? "").components(separatedBy: "→").map { $0.trimmingCharacters(in: .whitespaces).uppercased() }
        let guess = TripRoute.guess(destinations: s.destinations, title: s.title)
        if ends.count == 2, ends.allSatisfy({ $0.count == 3 }) {
            s.route = TripRoute(from: ends[0], to: ends[1], fromCity: TripRoute.city(ends[0]) ?? ends[0], toCity: TripRoute.city(ends[1]) ?? guess.toCity)
        } else {
            s.route = guess
        }
        return s
    }
    static let chapada = InviteTrip(id: 9, title: "Chapada dos Veadeiros", destinations: "Alto Paraíso de Goiás", startDate: "2027-07-09", endDate: "2027-07-12", ownerName: "Rosa", memberCount: 3)
    /// Waiting on the trips page: Rosa invited Alex by email.
    static let invite = PendingInvite(id: 500, role: .editor, createdAt: nil, invitedBy: "Rosa", trip: chapada)

    static func joinedTrip(_ i: PendingInvite, me: User) -> TripFull {
        let trip = Trip(id: i.trip.id, title: i.trip.title, destinations: i.trip.destinations, startDate: i.trip.startDate, endDate: i.trip.endDate, travelers: 3,
                        notes: "", coverPhotoId: nil, cover: nil, role: i.role, updatedAt: nil)
        let members = [Member(id: 3, email: "grandma@example.com", name: i.invitedBy.isEmpty ? "Rosa" : i.invitedBy, role: .owner, hasPassword: true, picture: DemoData.picture(3, i.invitedBy.isEmpty ? "Rosa" : i.invitedBy)),
                       Member(id: me.id, email: me.email, name: me.name, role: i.role, hasPassword: true, picture: me.picture)]
        return TripFull(trip: trip, members: members, items: [], photos: [], travellers: [], tasks: [], shopping: [], passes: [], fx: nil)
    }

    /// Maria's weekend in Rio, shared with Alex as view only: shared items plus Alex's own private ones.
    static let sharedTrip: TripFull = {
        let trip = Trip(id: 8, title: "Rio long weekend", destinations: "Rio de Janeiro", startDate: "2027-06-03", endDate: "2027-06-06", travelers: 4,
                        notes: "Maria's cousin's wedding on Saturday. Beach on Friday if it's sunny.", coverPhotoId: nil, cover: nil, role: .viewer, updatedAt: nil)
        var stay = item(80, .hotel, .booked, "Copacabana Flat", "2027-06-03", "14:00", end: "2027-06-06", endTime: "11:00", loc: "Copacabana", conf: "CF-2231", price: 2_640,
                        lat: -22.9711, lng: -43.1822)
        stay.tripId = 8
        var wedding = item(81, .activity, .planned, "Wedding", "2027-06-05", "16:00", loc: "Santa Teresa", lat: -22.9196, lng: -43.1886)
        wedding.tripId = 8
        let members = [Member(id: 2, email: "maria@example.com", name: "Maria", role: .owner, hasPassword: true, picture: DemoData.picture(2, "Maria")),
                       Member(id: 1, email: "alex@example.com", name: "Alex", role: .viewer, hasPassword: true, picture: DemoData.picture(1, "Alex")),
                       Member(id: 4, email: "bruno@example.com", name: "Bruno", role: .editor, hasPassword: true, picture: DemoData.picture(4, "Bruno"))]
        let tasks = [
            TripTask(id: 90, list: .packing, title: "Wedding outfits", done: true),
            TripTask(id: 91, list: .packing, title: "Beach towels", done: false),
            TripTask(id: 92, list: .packing, title: "Kids' sandals", done: false),
            TripTask(id: 93, list: .packing, title: "My running shoes", done: false, private: true),
            TripTask(id: 94, list: .todo, title: "Buy the wedding gift", dueDate: "2027-05-28", done: false),
            TripTask(id: 95, list: .todo, title: "Charge the camera", done: false, private: true),
        ]
        let shopping = [
            ShopItem(id: 96, title: "Wedding gift", url: nil, store: "Tok&Stok", price: 450, currency: "BRL", qty: 1, who: "Maria", notes: nil, bought: false),
            ShopItem(id: 97, title: "Sunscreen", url: nil, store: nil, price: 60, currency: "BRL", qty: 2, who: nil, notes: nil, bought: true),
            ShopItem(id: 98, title: "Havaianas for me", url: nil, store: nil, price: 70, currency: "BRL", qty: 1, who: nil, notes: nil, bought: false, private: true),
        ]
        return TripFull(trip: trip, members: members, items: [stay, wedding], photos: [], travellers: [], tasks: tasks, shopping: shopping, passes: [], fx: nil)
    }()

    static let pastTrip = TripSummary(id: 7, title: "Lisbon & Porto", destinations: "Lisbon, Porto", startDate: "2026-05-03", endDate: "2026-05-12", travelers: 4, role: .owner,
                                      itemCount: 18, photoCount: 42, memberCount: 2, cover: nil, docWarnings: DocWarnings(bad: 0, warn: 0), suggestions: 0,
                                      members: ["Alex", "Maria"], bookedCount: 14, todoOpen: 0,
                                      route: TripRoute(from: "BSB", to: "LIS", fromCity: "Brasília", toCity: "Lisbon"), reviewStatus: "ready")

    /// Proactive cards on the Miami trip: rain on the beach day (with an indoor swap) and the last night without a stay.
    static let cards: [ProactiveCard] = [
        ProactiveCard(id: "c_demo_rain", kind: "weather", day: "2027-04-25", title: "Rain likely on Sunday",
                      body: "Showers most of the day in Key Biscayne (80%). Swap the beach for something indoors?", createdAt: "2027-04-18T10:00:00Z",
                      weather: .init(condition: "rain", highC: 27, lowC: 22, precipPct: 80),
                      action: .init(label: "Swap to indoor plan", remove: [8],
                                    add: [.init(title: "Phillip and Patricia Frost Museum of Science", notes: "Planetarium shows every hour"),
                                          .init(title: "Miami Children's Museum", notes: "Good for toddlers, on Watson Island")])),
        ProactiveCard(id: "c_demo_gap", kind: "gaps", day: "2027-05-01", title: "No stay for 1 night",
                      body: "Nothing is booked for the night of 1 May, before the flight home. Add a hotel when you've picked one.",
                      createdAt: "2027-04-15T09:00:00Z", gaps: .init(nights: ["2027-05-01", "2027-05-02"], missing: "hotel", daysToGo: 98)),
    ]

    /// Only with -suggestions: a day with too much in it.
    static let fullDay = ProactiveCard(id: "c_demo_rest", kind: "rest", day: "2027-04-23", title: "A full day on Friday 23 April",
                                       body: "6 activities on the same day. No free hour between 12:00 and 16:00 for a rest.", createdAt: "2027-04-14T09:00:00Z")

    /// The demo's notifications: rain on a beach day an hour ago, a join yesterday, a countdown three days ago.
    static func inbox(trip: Int, title: String, now: Date) -> [InboxItem] {
        let iso = ISO8601DateFormatter()
        func at(_ hours: Double) -> (String, String) { (iso.string(from: now.addingTimeInterval(-hours * 3600)), iso.string(from: now.addingTimeInterval((168 - hours) * 3600))) }
        let (a, ae) = at(1), (b, be) = at(26), (c, ce) = at(74)
        return [
            InboxItem(id: 3, type: "proactive", title: "Rain likely on Sunday", body: "Showers most of the day in Key Biscayne (80%). Swap the beach for something indoors?",
                      tripId: trip, tripTitle: title, section: "days", arg: "2027-04-25", data: ["kind": "weather"], createdAt: a, expiresAt: ae),
            InboxItem(id: 2, type: "joined", title: "Marina joined \(title)", body: "Marina can now see the plan, bookings and budget.",
                      tripId: trip, tripTitle: title, section: "people", createdAt: b, expiresAt: be,
                      actor: Person(id: 6, name: "Marina", picture: picture(6, "Marina"))),
            InboxItem(id: 1, type: "countdown", title: "\(title) in 30 days", body: "Travel insurance is ready. 2 checklist items left.",
                      tripId: trip, tripTitle: title, section: "documents", createdAt: c, expiresAt: ce, read: true),
        ]
    }

    /// Five more trips for the -manyTrips UI test: four ahead, one past. Invented titles and dates.
    static let extraTrips: [TripSummary] = [
        ("Tokyo & Kyoto", "Tokyo, Kyoto", "2027-09-04", "2027-09-18", "NRT", "Tokyo"),
        ("Patagonia", "El Calafate, Ushuaia", "2027-11-12", "2027-11-24", "FTE", "El Calafate"),
        ("Paris weekend", "Paris", "2028-02-10", "2028-02-14", "CDG", "Paris"),
        ("Cape Town", "Cape Town", "2028-06-01", "2028-06-12", "CPT", "Cape Town"),
        ("Rio de Janeiro", "Rio de Janeiro", "2025-12-27", "2026-01-03", "GIG", "Rio de Janeiro"),
    ].enumerated().map { i, t in
        TripSummary(id: 501 + i, title: t.0, destinations: t.1, startDate: t.2, endDate: t.3, travelers: 2, role: .owner,
                    itemCount: 3, photoCount: 0, memberCount: 1, cover: nil, docWarnings: DocWarnings(bad: 0, warn: 0), suggestions: 0,
                    members: ["Alex"], bookedCount: 1, todoOpen: 2,
                    route: TripRoute(from: "BSB", to: t.4, fromCity: "Brasília", toCity: t.5))
    }

    /// The finished trip's review, as the server would have saved it (made-up trip, people and amounts).
    static let pastReview: TripReview = {
        typealias R = TripReview
        func day(_ d: String, _ place: String, _ title: String, _ more: [String] = [], photo: Int? = nil) -> R.Day {
            R.Day(date: d, place: place, title: title, highlights: title.isEmpty ? more : [title] + more, photoId: photo)
        }
        return R(status: "ready", ended: true, regenerationsLeft: 3, version: 1, generatedAt: "2026-05-13T11:02:00Z", lang: "en", error: nil,
                 trip: .init(title: "Lisbon & Porto", destinations: "Lisbon, Porto", startDate: "2026-05-03", endDate: "2026-05-12"),
                 stats: .init(days: 10, cities: 2, kmEst: 15620, flights: 2, nights: 9, places: 12, photos: 42),
                 route: [.init(name: "Lisbon", lat: 38.72, lng: -9.14, nights: 5, from: "2026-05-03", to: "2026-05-08"),
                         .init(name: "Porto", lat: 41.15, lng: -8.61, nights: 4, from: "2026-05-08", to: "2026-05-12")],
                 flightRoute: ["BSB–LIS", "OPO–BSB"],
                 days: [day("2026-05-03", "Lisbon", "BSB → LIS", ["Apartment in Alfama"]),
                        day("2026-05-04", "Lisbon", "Tram 28", ["Miradouro de Santa Luzia"], photo: 1),
                        day("2026-05-05", "Lisbon", "Belém", ["Pastéis de Belém", "Jerónimos Monastery"], photo: 3),
                        day("2026-05-06", "Lisbon", "Oceanário de Lisboa", photo: 2),
                        day("2026-05-07", "Lisbon", "Sintra", ["Pena Palace"], photo: 4),
                        day("2026-05-08", "Porto", "Lisbon → Porto", ["Train along the coast"]),
                        day("2026-05-09", "Porto", "Ribeira", ["Dom Luís I Bridge"], photo: 6),
                        day("2026-05-10", "Porto", "Livraria Lello", ["Port cellar in Gaia"], photo: 5),
                        day("2026-05-11", "Porto", "Foz do Douro", photo: 7),
                        day("2026-05-12", "Porto", "OPO → BSB")],
                 photos: .init(count: 42, top: [1, 2, 3, 4, 5, 6]),
                 money: .init(currency: "BRL", total: 18460, budget: 20000,
                              byCategory: [.init(id: "hotels", spent: 7900), .init(id: "food", spent: 4120), .init(id: "transport", spent: 2650),
                                           .init(id: "activities", spent: 2310), .init(id: "shopping", spent: 1480)],
                              perDay: 1846, topExpense: .init(title: "Apartment in Alfama", amount: 4350, date: "2026-05-03"),
                              split: true, topPayer: .init(name: "Alex", paid: 10240), settled: true, settlements: 1, transfers: []),
                 people: [.init(id: 1, name: "Alex", child: false), .init(id: 2, name: "Maria", child: false),
                          .init(id: 3, name: "Leo", child: true), .init(id: 4, name: "Bia", child: true)],
                 ai: .init(summary: "Ten days from the hills of Lisbon to the river in Porto, with Leo and Bia along for their first time in Europe. "
                              + "Lisbon was about trams, viewpoints and too many pastéis de nata, with the Oceanário as the kids' favourite morning. "
                              + "The rainy Thursday in Sintra cleared just in time for Pena Palace. The train north was calm, and Porto ended the trip "
                              + "slowly: Ribeira at sunset, a bookshop that looked like a castle, and a last afternoon by the sea in Foz.",
                           highlights: ["Pena Palace when the rain stopped", "The Oceanário", "Sunset at Ribeira"],
                           days: [], kids: [.init(name: "Leo", moments: ["Tram 28", "Oceanário de Lisboa", "Pena Palace"]),
                                            .init(name: "Bia", moments: ["Pastéis de Belém", "Livraria Lello"])]))
    }()

    static func item(_ id: Int, _ kind: ItemKind, _ status: ItemStatus, _ title: String, _ date: String, _ time: String? = nil, end: String? = nil, endTime: String? = nil,
                     loc: String, conf: String? = nil, price: Double? = nil, cur: String = "BRL", lat: Double, lng: Double, notes: String? = nil) -> Item {
        var i = Item(id: id, kind: kind, status: status, title: title, startDate: date, startTime: time, endDate: end, endTime: endTime, location: loc, confirmation: conf,
                     notes: notes, price: price, currency: price == nil ? nil : cur, lat: lat, lng: lng)
        i.tripId = 1
        return i
    }

    public static func trip(today: Date = Date()) -> TripFull {
        let items: [Item] = [
            item(1, .flight, .booked, "Flight to Miami", "2027-04-22", "08:15", endTime: "16:40", loc: "BSB → MIA", conf: "QX7P2D", price: 17_640, lat: 25.7959, lng: -80.2870),
            item(2, .car, .booked, "SUV · Sunshine Cars", "2027-04-22", "18:00", end: "2027-05-02", endTime: "10:00", loc: "MIA Rental Car Center", conf: "SC-48213", price: 4_280, lat: 25.7932, lng: -80.2626,
                 notes: "7 seats, two toddler seats to add"),
            item(3, .hotel, .booked, "Brickell Bay Suites", "2027-04-22", "15:00", end: "2027-04-28", endTime: "11:00", loc: "Brickell, Miami", conf: "HB-99120", price: 9_870, lat: 25.7617, lng: -80.1918),
            item(4, .activity, .planned, "Frost Museum of Science", "2027-04-23", "10:00", loc: "Museum Park", price: 160, cur: "USD", lat: 25.7853, lng: -80.1885),
            item(5, .food, .idea, "Lunch at Bayside", "2027-04-23", "12:30", loc: "Bayside Marketplace", lat: 25.7784, lng: -80.1868),
            item(6, .activity, .planned, "South Pointe Park", "2027-04-23", "16:30", loc: "Miami Beach", lat: 25.7651, lng: -80.1340),
            item(7, .activity, .booked, "Zoo Miami", "2027-04-24", "09:30", loc: "Zoo Miami", conf: "ZM-5521", price: 120, cur: "USD", lat: 25.6104, lng: -80.3982),
            item(8, .activity, .planned, "Bill Baggs Cape Florida", "2027-04-25", "09:00", loc: "Key Biscayne", lat: 25.6667, lng: -80.1571),
            item(9, .activity, .idea, "Miami Children's Museum", "2027-04-26", "10:00", loc: "Watson Island", lat: 25.7848, lng: -80.1735),
            item(10, .transport, .planned, "Drive to Orlando", "2027-04-28", "09:00", loc: "Florida's Turnpike", lat: 28.5383, lng: -81.3792),
            item(11, .hotel, .booked, "Lakeside Family Resort", "2027-04-28", "15:00", end: "2027-05-01", endTime: "11:00", loc: "Lake Buena Vista", conf: "LF-30417", price: 6_150, lat: 28.3852, lng: -81.5639),
            item(12, .activity, .booked, "Magic Kingdom", "2027-04-29", "08:30", loc: "Bay Lake", conf: "MK-77810", price: 2_890, lat: 28.4177, lng: -81.5812),
            item(13, .transport, .planned, "Drive back to Miami", "2027-05-01", "10:00", loc: "Orlando → Miami", lat: 25.7617, lng: -80.1918),
            item(14, .flight, .booked, "Flight home", "2027-05-02", "13:20", endTime: "22:05", loc: "MIA → BSB", conf: "QX7P2D", lat: 25.7959, lng: -80.2870),
            item(15, .note, .planned, "Arrival day: keep it light", "2027-04-22", loc: "", lat: 25.7617, lng: -80.1918),
        ]
        func docs(_ base: Int, have: Bool) -> [Document] {
            [Document(id: base + 2, travellerId: base / 10, kind: .insurance, label: "Travel insurance · Assist", status: have ? .have : .todo, expires: have ? "2027-05-03" : nil, notes: nil,
                      file: have ? DocFile(name: "insurance-policy.pdf", type: "application/pdf", size: 412_000, url: "/documents/\(base + 2)/file") : nil, warnings: []),
             Document(id: base + 3, travellerId: base / 10, kind: .other, label: "Car rental voucher", status: .have, expires: nil, notes: nil, file: nil, warnings: [])]
        }
        let travellers = [
            Traveller(id: 10, name: "Alex", sort: 0, userId: 1, documents: docs(100, have: true)),
            Traveller(id: 11, name: "Maria", sort: 1, userId: 2, documents: docs(110, have: true)),
            Traveller(id: 12, name: "Theo", sort: 2, userId: nil, age: 5, splitOut: true, documents: docs(120, have: false)),
            Traveller(id: 13, name: "Lia", sort: 3, userId: nil, age: 2, splitOut: true, documents: docs(130, have: false)),
        ]
        let tasks = [
            TripTask(id: 40, list: .todo, title: "Renew Theo's passport", dueDate: "2027-02-01", remindDate: "2027-01-20", remindTime: "09:00", done: false),
            TripTask(id: 41, list: .todo, title: "Book Frost Museum tickets", dueDate: "2027-04-01", done: false),
            TripTask(id: 42, list: .todo, title: "Buy travel insurance", done: true),
            TripTask(id: 43, list: .packing, title: "Stroller fan", done: false, category: "child"),
            TripTask(id: 44, list: .packing, title: "Swimsuits ×4", done: false, category: "clothing"),
            TripTask(id: 45, list: .packing, title: "Sunscreen SPF 50", done: true, category: "toiletries"),
            TripTask(id: 46, list: .packing, title: "Universal adapters", done: false, category: "electronics"),
        ]
        let shopping = [
            ShopItem(id: 60, title: "Travel stroller", url: nil, store: "Target", price: 189, currency: "USD", qty: 1, who: "Maria", notes: nil, bought: false),
            ShopItem(id: 61, title: "Kids' rain ponchos", url: nil, store: "Walmart", price: 12, currency: "USD", qty: 2, who: nil, notes: nil, bought: true),
            ShopItem(id: 62, title: "Mickey ears", url: nil, store: "Disney", price: 35, currency: "USD", qty: 2, who: nil, notes: nil, bought: false),
        ]
        var pass = Pass(id: 70)
        pass.travellerId = 10; pass.traveller = "Alex"; pass.kind = "flight"; pass.title = "Brasília → Miami"; pass.carrier = "Sky Atlântica"; pass.number = "SA 2104"
        pass.fromCode = "BSB"; pass.fromName = "Brasília"; pass.toCode = "MIA"; pass.toName = "Miami"; pass.date = "2027-04-22"; pass.time = "08:15"; pass.boarding = "07:35"
        pass.seat = "24C"; pass.gate = "12"; pass.terminal = "1"; pass.zone = "3"; pass.passenger = "ALEX SAMPLE"; pass.confirmation = "QX7P2D"
        pass.barcode = "M1SAMPLE/ALEX         EQX7P2D BSBMIASA 2104 112Y024C0001 100"; pass.barcodeFormat = .aztec
        var pass2 = pass; pass2.id = 71; pass2.travellerId = 11; pass2.traveller = "Maria"; pass2.passenger = "MARIA SAMPLE"; pass2.seat = "24D"
        pass2.barcode = "M1SAMPLE/MARIA        EQX7P2D BSBMIASA 2104 112Y024D0002 100"

        let trip = Trip(id: 1, title: "Miami & Orlando", destinations: "Miami, Orlando", startDate: "2027-04-22", endDate: "2027-05-02", travelers: 4,
                        notes: "Toddler-friendly pace: one big thing in the morning, nap after lunch, pool or park late afternoon.\n\nRental: ask for two car seats at the counter.",
                        coverPhotoId: nil, cover: nil, role: .owner, updatedAt: nil)
        var t = trip
        let o = autoHeader
        t.cover = PhotoURLs(thumb: o.preview, display: o.preview, original: o.preview); t.headerMode = "auto"
        t.headerCredit = HeaderCredit(file: o.file, title: o.title, artist: o.artist, license: o.license, page: o.page)
        // Two photos from the trip, so the trip photo picker has some of the family's own to offer.
        let photos = [Photo(id: 801, caption: "Beach morning", takenAt: "2027-04-23", width: 1280, height: 853, urls: PhotoURLs(thumb: "asset:cover-miami", display: "asset:cover-miami", original: nil)),
                      Photo(id: 802, caption: "The castle", takenAt: "2027-04-27", width: 1280, height: 853, urls: PhotoURLs(thumb: "asset:cover-orlando", display: "asset:cover-orlando", original: nil))]
        let members = [Member(id: 1, email: "alex@example.com", name: "Alex", role: .owner, hasPassword: true, picture: DemoData.picture(1, "Alex")),
                       Member(id: 2, email: "maria@example.com", name: "Maria", role: .editor, hasPassword: true, picture: DemoData.picture(2, "Maria")),
                       Member(id: 3, email: "grandma@example.com", name: "Rosa", role: .viewer, hasPassword: false, picture: DemoData.picture(3, "Rosa"))]
        return TripFull(trip: t, members: members, items: items, photos: photos, travellers: travellers, tasks: tasks, shopping: shopping, passes: [pass, pass2],
                        fx: FX(rate: 5.42, quoted: "2026-12-14"),
                        invites: [SentInvite(id: 501, userId: 5, email: "bruno@example.com", name: "Bruno", role: .editor, createdAt: nil)],
                        rates: rates)
    }

    /// Bundled covers dressed up as Wikimedia Commons results. "asset:" paths are drawn from the app's own images.
    public static let headerOptions = [
        HeaderOption(file: "File:Cinderella Castle (demo).jpg", title: "Cinderella Castle", artist: "Katie Rommel-Esham", license: "CC BY-SA 4.0",
                     page: "https://commons.wikimedia.org/wiki/Category:Cinderella_Castle", preview: "asset:cover-orlando", width: 1280, height: 853),
        HeaderOption(file: "File:Matheson Hammock Clouds (demo).jpg", title: "Matheson Hammock Clouds", artist: "Anish Patel", license: "CC BY-SA 4.0",
                     page: "https://commons.wikimedia.org/wiki/Category:Matheson_Hammock_Park", preview: "asset:cover-miami", width: 1280, height: 853),
        HeaderOption(file: "File:Le tram 28 (demo).jpg", title: "Le tram 28, Lisbon", artist: "Yvesdebxl", license: "CC BY-SA 4.0",
                     page: "https://commons.wikimedia.org/wiki/Category:Lisbon_tram_line_28", preview: "asset:cover-lisbon", width: 1280, height: 853),
    ]
    /// What the server would pick on its own for "Miami & Orlando".
    public static var autoHeader: HeaderOption { headerOptions[0] }

    public static let budget = BudgetData(
        categories: [BudgetCategory(id: "flights", budget: 18_000, spent: 17_640), BudgetCategory(id: "hotels", budget: 17_000, spent: 16_020),
                     BudgetCategory(id: "transport", budget: 5_000, spent: 4_280), BudgetCategory(id: "activities", budget: 5_000, spent: 3_590),
                     BudgetCategory(id: "food", budget: 6_000, spent: 840), BudgetCategory(id: "shopping", budget: 3_000, spent: 135), BudgetCategory(id: "other", budget: nil, spent: 0)],
        totalBudget: 54_000, totalSpent: 42_505,
        expenses: [Expense(id: 80, category: "food", title: "Groceries · Publix", date: "2026-12-10", amount: 155, currency: "USD", payment: "card", brl: 840, notes: nil, createdByName: "Maria", createdBy: 2),
                   Expense(id: 81, category: "shopping", title: "Kids' rain ponchos", date: "2026-12-08", amount: 24, currency: "USD", payment: "card", brl: 135, notes: nil, createdByName: "Alex", createdBy: 1)],
        overall: 54_000)
}


/// The demo planner: a scripted New York conversation that asks the same questions as the real one,
/// in the same order, and drafts made-up but real-world places. Costs are invented estimates.
public enum DemoPlanner {
    static func place(_ name: String, _ kind: String, _ area: String, _ time: String, _ min: Int, _ why: String, _ cost: Double, _ lat: Double, _ lng: Double) -> PlanPlace {
        // Food places say which meal they're for, as the server's drafts do since TestFlight round 1.
        let meal = kind == "food" ? (time < "11:00" ? "breakfast" : time < "16:00" ? "lunch" : "dinner") : nil
        return PlanPlace(name: name, kind: kind, area: area, time: time, durationMin: min, why: why, estCostBrl: cost, lat: lat, lng: lng, meal: meal)
    }

    static let alternates = [
        place("Bryant Park", "activity", "Midtown", "10:00", 90, "Carousel, open lawn and easy snacks", 60, 40.7536, -73.9832),
        place("Little Island", "activity", "Chelsea", "16:00", 60, "Free park on the river with playful paths", 0, 40.7420, -74.0103),
    ]

    static func days(start: Date) -> [PlanDay] {
        func date(_ n: Int) -> String { Fmt.ymd(start.addingTimeInterval(Double(n) * 86400)) }
        return [
            PlanDay(date: date(0), title: "Central Park and the zoo", places: [
                place("Central Park Zoo", "activity", "Central Park", "09:30", 120, "Small zoo, perfect for little legs; sea lions at feeding time", 290, 40.7678, -73.9718),
                place("Heckscher Playground", "activity", "Central Park", "12:00", 60, "Big playground with shade and restrooms", 0, 40.7681, -73.9785),
                place("Le Pain Quotidien", "food", "Central Park", "13:00", 60, "Relaxed lunch inside the park", 260, 40.7725, -73.9752),
            ]),
            PlanDay(date: date(1), title: "Museums on the Upper West Side", places: [
                place("American Museum of Natural History", "activity", "Upper West Side", "10:00", 150, "Dinosaurs and the blue whale; strollers welcome", 620, 40.7813, -73.9740),
                place("Shake Shack Upper West Side", "food", "Upper West Side", "13:00", 45, "Quick, kid-friendly lunch near the museum", 220, 40.7808, -73.9764),
                place("Riverside Park", "activity", "Upper West Side", "15:00", 90, "Playgrounds by the Hudson for a slow afternoon", 0, 40.8007, -73.9700),
            ]),
            PlanDay(date: date(2), title: "High Line and Chelsea", places: [
                place("The High Line", "activity", "Chelsea", "10:00", 90, "Elevated park walk with views, flat for strollers", 0, 40.7480, -74.0048),
                place("Chelsea Market", "food", "Chelsea", "12:00", 75, "Food hall where everyone picks their own lunch", 300, 40.7424, -74.0061),
                place("Hudson River Park Pier 25", "activity", "Tribeca", "15:00", 90, "Playground and mini golf by the water", 120, 40.7202, -74.0134),
            ]),
            PlanDay(date: date(3), title: "Brooklyn Bridge and the waterfront", places: [
                place("Statue of Liberty ferry views", "activity", "Battery Park", "09:30", 90, "Free Staten Island Ferry passes the statue", 0, 40.7013, -74.0132),
                place("Jane's Carousel", "activity", "DUMBO", "12:00", 45, "Vintage carousel under the bridge", 80, 40.7046, -73.9917),
                place("Juliana's Pizza", "food", "DUMBO", "13:00", 60, "Classic coal-oven pizza near the park", 280, 40.7027, -73.9934),
            ]),
        ]
    }

    /// What the who widget can plan around, the tiles and the rough per-dollar rates (the server sends these in the app's language).
    static let needs: [PlanUI.Option] = [("stroller", "Stroller"), ("naps", "Nap time"), ("early_dinners", "Early dinners"), ("rest_stops", "Rest stops"),
                                         ("accessibility", "Wheelchair access"), ("elderly", "Older travellers"), ("pregnancy", "Pregnancy"), ("dietary", "Dietary needs")].map { .init(id: $0.0, label: $0.1) }
    static let interestTiles: [PlanUI.Option] = [("sights", "Sights"), ("food", "Food"), ("shopping", "Shopping"), ("theme_parks", "Theme parks"), ("nature", "Nature"),
                                                 ("beaches", "Beaches"), ("museums", "Museums"), ("shows", "Shows"), ("nightlife", "Nightlife"), ("kids", "Kids' fun")].map { .init(id: $0.0, label: $0.1) }
    static let vibeTiles: [PlanUI.Option] = [("beach", "Beach and sun"), ("city", "Big city"), ("theme_parks", "Theme parks"), ("mountains", "Mountains and nature"),
                                             ("food_culture", "Food and culture"), ("snow", "Snow")].map { .init(id: $0.0, label: $0.1) }
    static let usdRates: [String: Double] = ["USD": 1, "EUR": 0.92, "BRL": 5.5, "GBP": 0.79, "JPY": 150, "CAD": 1.37, "MXN": 18, "ARS": 1000, "CLP": 930, "CHF": 0.88]

    /// The same fixed answer the server gives when a message isn't about the trip.
    public static let offTopic = (en: "I can only help plan this trip: places, days, food, shopping and what to bring. Let's get back to it!",
                                  pt: "Só posso ajudar a planejar esta viagem: lugares, dias, comida, compras e o que levar. Vamos voltar a ela!")
    static let offTopicWords = ["python", " code", "election", "president", "politic", "joke", "poem", "homework", "bitcoin",
                                "piada", "eleição", "eleicao", "política", "politica", "poema", "código", "codigo"]
    static let ptWords = [" uma ", " você", "voce", "piada", "me conta", " sobre ", "quero", "viagem", " não", "eleição", "política", "poema", "código"]

    /// The tick boxes for "what do you enjoy?" and what each one asks the AI Concierge to find.
    public static let interestChips = ["Shopping", "Attractions", "Parks and playgrounds", "Food", "Shows"]
    public static let shoppingChips = ["Kids' clothes", "My own clothes", "Outlets", "Toys", "Electronics"]

    static func goal(for pick: String, kids: Bool) -> PlanGoal? {
        switch pick.lowercased() {
        case "shopping": return PlanGoal(kind: "shopping", title: "Shopping")
        case "attractions": return PlanGoal(kind: "sights", title: "Attractions", prompt: kids ? "The must-sees that work with a toddler" : "The must-sees", types: ["attraction", "museum"])
        case "parks and playgrounds": return PlanGoal(kind: "kids", title: "Parks and playgrounds", prompt: "Playgrounds and green space for little legs", types: ["playground", "park"])
        case "food": return PlanGoal(kind: "food", title: "Food", prompt: kids ? "Easy, kid-friendly places to eat" : "Good local food", types: ["restaurant", "cafe"])
        case "shows": return PlanGoal(kind: "sights", title: "Shows", prompt: kids ? "Shows the kids will enjoy" : "Shows and theatre", types: ["shows"])
        default:
            let words = pick.trimmingCharacters(in: .whitespaces)
            guard !words.isEmpty else { return nil }
            let show = ["show", "theatre", "theater", "broadway", "musical", "teatro"].contains { words.lowercased().contains($0) }
            return PlanGoal(kind: "custom", title: words.prefix(1).uppercased() + words.dropFirst(), prompt: words, types: show ? ["shows"] : [])
        }
    }

    /// "Shopping, Attractions, Other: a Broadway show" → the picks, with Other's words as their own pick.
    static func picks(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .map { $0.lowercased().hasPrefix("other:") ? String($0.dropFirst(6)).trimmingCharacters(in: .whitespaces) : $0 }
            .filter { !$0.isEmpty && $0.lowercased() != "other" }
    }

    public static func turn(_ text: String, draft current: PlanDraft, today: Date) -> PlanReply {
        var d = current
        let q = text.lowercased()
        // Only the trip: anything else gets the fixed answer and changes nothing.
        if offTopicWords.contains(where: { " \(q) ".contains($0) }) {
            let pt = ptWords.contains { " \(q) ".contains($0) }
            return PlanReply(reply: pt ? offTopic.pt : offTopic.en, chips: [], multi: false, offTopic: true, draft: current)
        }
        if d.destination.isEmpty {
            d.destination = q.contains("york") || q.contains("nyc") ? "New York" : text.trimmingCharacters(in: .whitespacesAndNewlines).capitalized
            d.title = d.destination == "New York" ? "New York with the family" : "Trip to \(d.destination)"
            if q.contains("toddler") { d.kids = "a toddler" }
            return PlanReply(reply: "\(d.destination), great choice! When are you going, and for how long?", chips: ["In May, 4 days", "Next month, a week", "Not sure yet"], draft: d)
        }
        if d.startDate == nil && d.month == nil && d.nights == nil {
            let start = today.addingTimeInterval(150 * 86400)
            d.startDate = Fmt.ymd(start); d.endDate = Fmt.ymd(start.addingTimeInterval(3 * 86400))
            return PlanReply(reply: "Four days it is. Who's going?", chips: ["Two adults", "Two adults and a toddler", "Family of four"], draft: d)
        }
        if d.travelers == nil {
            d.travelers = q.contains("four") || q.contains("4") ? 4 : q.contains("toddler") || q.contains("kid") ? 3 : 2
            if q.contains("toddler") { d.kids = "a toddler" }
            return PlanReply(reply: "Got it. What budget do you have for activities and food, in R$?", chips: ["R$ 5.000", "R$ 10.000", "No fixed budget"], draft: d)
        }
        if d.pace == nil {
            if let p = ["relaxed", "balanced", "packed"].first(where: { q.contains($0) }) {
                d.pace = p
                let ask = d.kids.isEmpty ? "What would you like from \(d.destination)? Pick all that apply."
                    : "What would you like from \(d.destination) with \(d.kids)? Shopping, attractions, or both? Pick all that apply."
                return PlanReply(reply: ask, chips: interestChips, multi: true, draft: d)
            }
            let digits = text.filter(\.isNumber)
            if let n = Double(digits), n > 0 { d.budgetBrl = n }
            return PlanReply(reply: "What pace do you like?", chips: ["Relaxed", "Balanced", "Packed"], draft: d)
        }
        if d.interests.isEmpty {
            let p = picks(text)
            d.interests = p.map { $0.lowercased() }
            d.goals = Array(p.compactMap { goal(for: $0, kids: !d.kids.isEmpty) }.prefix(4))
            if d.goals.contains(where: { $0.kind == "shopping" }) {
                return PlanReply(reply: "Nice. What kind of shopping? Pick all that apply.", chips: shoppingChips, multi: true, draft: d)
            }
        } else if d.days.isEmpty, let i = d.goals.firstIndex(where: { $0.kind == "shopping" && $0.prompt.isEmpty }) {
            // The shopping follow-up: its picks become what the Shopping goal looks for.
            let p = picks(text)
            d.goals[i].prompt = p.isEmpty ? "Good prices on clothes" : p.joined(separator: ", ")
            var types: [String] = []
            for (word, t) in [("kids", ["kids", "clothes"]), ("own", ["clothes", "mall"]), ("outlet", ["outlet"]), ("toy", ["kids"]), ("electronic", ["electronics"])]
                where q.contains(word) { types += t.filter { !types.contains($0) } }
            d.goals[i].types = types
        }
        if d.days.isEmpty {
            d.days = days(start: Fmt.date(d.startDate) ?? today)
            let looks = d.goals.map(\.title).joined(separator: ", ")
            return PlanReply(reply: "Here's a first draft: \(d.days.count) easy days with three places each, grouped by area so you don't cross town."
                             + (looks.isEmpty ? "" : " When you create the trip, the AI Concierge starts looking for: \(looks).")
                             + " Swap or remove anything, then create the trip.",
                             chips: ["Make day 2 lighter", "Add more food spots", "Looks good"], draft: d)
        }
        if q.hasPrefix("swap"), let (di, pi) = find(q, in: d) {
            let old = d.days[di].places[pi]
            var alt = alternates.first { a in !d.days.contains { $0.places.contains { $0.name == a.name } } } ?? alternates[0]
            alt.time = old.time
            d.days[di].places[pi] = alt
            return PlanReply(reply: "Swapped \(old.name) for \(alt.name) on day \(di + 1).", chips: ["Looks good"], draft: d)
        }
        if q.contains("lighter"), d.days.count > 1, d.days[1].places.count > 2 {
            let gone = d.days[1].places.removeLast()
            return PlanReply(reply: "Day 2 is lighter now: I took out \(gone.name) so there's time for a nap.", chips: ["Looks good"], draft: d)
        }
        return PlanReply(reply: "Happy with it? Tap Create trip and the places are saved as ideas you can confirm later.", chips: [], draft: d)
    }

    /// A tap on a chip of the trip brief: ask that topic again, with its widget when it has one.
    public static func edit(_ topic: String, draft d: PlanDraft, today: Date) -> PlanReply {
        switch topic {
        case "who":
            let kids = d.kids.isEmpty ? 0 : 1
            return PlanReply(reply: "Who's coming along?", chips: ["Two adults", "Two adults and a toddler", "Family of four"], draft: d, ask: "who",
                             ui: .who(.init(adults: max(1, (d.travelers ?? 2) - kids), kids: kids, babies: 0, ages: kids > 0 ? [3] : [],
                                            needsTitle: "Anything we should plan around?", needOptions: needs)))
        case "when":
            let f = Fmt.formatter(template: "MMMyyyy")
            let months = (0..<12).compactMap { i -> PlanUI.When.Month? in
                guard let m = Fmt.calendar.date(byAdding: .month, value: i + 1, to: today) else { return nil }
                let ym = String(Fmt.ymd(m).prefix(7))
                return .init(value: ym, label: f.string(from: Fmt.date(ym + "-15") ?? m))
            }
            let nights = d.nights ?? max(1, Fmt.days(from: d.startDate, to: d.endDate).count - 1)
            return PlanReply(reply: "When could you go? A month is enough, or tap \"Flexible\".", chips: ["Next month", "Flexible"], draft: d, ask: "when",
                             ui: .when(.init(months: months, month: d.month ?? d.startDate.map { String($0.prefix(7)) }, multi: true, nights: nights == 0 ? 4 : nights, max: 180)))
        case "budget":
            let n = d.travelers ?? 2
            return PlanReply(reply: "What budget feels comfortable for the whole trip? A rough idea is fine.", chips: ["R$ 5.000", "R$ 10.000", "No fixed budget"], draft: d, ask: "budget",
                             ui: .budget(.init(currency: "BRL", amount: d.budgetBrl ?? 10_000, min: 2_000, max: 40_000, step: 500, travellers: n, nights: d.nights ?? 4,
                                               levels: .init(budget: 6_000, comfortable: 10_000, premium: 18_000), typical: .init(low: 7_000, high: 14_000),
                                               currencies: Array(usdRates.keys).sorted(), rates: usdRates)))
        case "interests", "vibe":
            let options = topic == "vibe" ? vibeTiles : interestTiles
            return PlanReply(reply: topic == "vibe" ? "What kind of trip are you dreaming of? Pick all that apply." : "What would you like to do there? Pick all that apply.",
                             chips: options.map(\.label), multi: true, draft: d, ask: topic,
                             ui: .tiles(.init(topic: topic, options: options, selected: [], choose: "You choose", inspire: topic == "vibe" ? "Inspire me" : nil)))
        case "pace": return PlanReply(reply: "What pace do you like?", chips: ["Relaxed", "Balanced", "Packed"], draft: d, ask: "pace")
        default: return PlanReply(reply: "What would you like to change?", chips: [], draft: d, ask: topic)
        }
    }

    /// A widget's answer changes the draft directly (the demo has no model to read the line).
    public static func answer(_ a: PlanAnswer, line: String, draft current: PlanDraft) -> PlanReply {
        var d = current
        let f = a.fields
        func int(_ k: String) -> Int? { f[k]?.number.map { Int($0) } }
        guard f["dontknow"] == nil else { return PlanReply(reply: "No problem, we'll leave that open.", chips: [], draft: d) }
        switch a.topic {
        case "who":
            let kids = (int("kids") ?? 0) + (int("babies") ?? 0)
            d.travelers = (int("adults") ?? 1) + kids
            d.kids = kids == 0 ? "" : kids == 1 ? "a child" : "\(kids) children"
        case "when" where f["months"] != nil:
            // Several months: compared (made-up estimates in the demo) before one is confirmed.
            let picks = f["months"]?.array?.compactMap(\.string) ?? []
            let nights = int("nights") ?? 5
            let rows = picks.enumerated().map { i, m in
                PlanUI.Compare.Row(value: m, label: Fmt.monthYear(m), weather: ["24°C, mostly sunny", "28°C, afternoon showers", "31°C, hot and humid"][i % 3],
                                   crowds: ["Fewer crowds", "Usual crowds", "Busier"][i % 3], price: ["Lower prices", "Usual prices", "Higher prices"][i % 3], suggested: i == 0)
            }
            d.nights = nights
            return PlanReply(reply: "Here's how those months compare. These are estimates. Which month should I plan?",
                             chips: rows.map(\.label) + ["You choose"], draft: d, ask: "confirm",
                             ui: .compare(.init(rows: rows, nights: nights, estimates: true, title: "How these months compare (estimates):")))
        case "interests", "vibe":
            let ids = f["ids"]?.array?.compactMap(\.string) ?? []
            let labels = (a.topic == "vibe" ? vibeTiles : interestTiles).filter { ids.contains($0.id) }.map(\.label)
            if a.topic == "interests" { d.interests = labels.map { $0.lowercased() } }
        case "when":
            if let s = f["start_date"]?.string, let e = f["end_date"]?.string {
                d.startDate = s; d.endDate = e; d.month = nil; d.nights = nil
            } else {
                d.month = f["month"]?.string; d.nights = int("nights"); d.startDate = nil; d.endDate = nil
                for i in d.days.indices { d.days[i].date = nil }
            }
        case "budget":
            if let amount = f["amount"]?.number {
                // The demo keeps reais: another currency is converted back with the same rough rates.
                let k = (usdRates["BRL"] ?? 5.5) / (usdRates[f["currency"]?.string ?? "BRL"] ?? 5.5)
                d.budgetBrl = (f["scope"]?.string == "person" ? amount * Double(d.travelers ?? 2) : amount) * k
            }
        default: break
        }
        return PlanReply(reply: "Updated: \(line). Anything else to change?", chips: d.days.isEmpty ? [] : ["Looks good"], draft: d)
    }

    // MARK: Must-see places (board 5)

    /// The must-see step as the server keeps it: new → ask → cards → done.
    public struct Must: Sendable {
        public var stage = "new"
        public var pins: [MustPlace] = []
        public var liked: [MustPlace] = []
        public var skipped: [MustPlace] = []
        public init() {}
    }

    static var pt: Bool { Fmt.locale.language.languageCode?.identifier == "pt" }

    /// The server's labels (src/mustsee.mjs) in English and Brazilian Portuguese.
    static func mustLabels(_ dest: String) -> MustLabels {
        let en = ["none": "Nothing in mind yet", "done": "Done · show me ideas", "search": "Search places in \(dest)", "title": "Your must-sees",
                  "addText": "Add “{text}”", "add": "Add {name}", "remove": "Remove {name}", "skip": "Skip", "interested": "Interested", "more": "Show 5 more spots",
                  "draft": "Draft my trip", "draftN": "Draft with {n} must-sees", "recap": "Great picks! Here's what I'll build your {n} days around:", "yours": "Yours",
                  "liked": "Liked", "skippedN": "{n} skipped", "undo": "undo", "moreIdeas": "+ I'll add a few more ideas around these.", "photo": "Photo",
                  "estimates": "Times and prices are estimates.", "searching": "Searching…", "noResults": "No places found.", "ofN": "{i} / {n}"]
        let ptBR = ["none": "Nada em mente ainda", "done": "Pronto · me dê ideias", "search": "Buscar lugares em \(dest)", "title": "Seus imperdíveis",
                    "addText": "Adicionar “{text}”", "add": "Adicionar {name}", "remove": "Remover {name}", "skip": "Pular", "interested": "Tenho interesse", "more": "Mostrar mais 5",
                    "draft": "Montar minha viagem", "draftN": "Montar com {n} imperdíveis", "recap": "Ótimas escolhas! Vou montar seus {n} dias em torno destes:", "yours": "Seu",
                    "liked": "Curtido", "skippedN": "{n} pulados", "undo": "desfazer", "moreIdeas": "+ Vou incluir mais algumas ideias em volta deles.", "photo": "Foto",
                    "estimates": "Horários e preços são estimativas.", "searching": "Buscando…", "noResults": "Nenhum lugar encontrado.", "ofN": "{i} / {n}"]
        return MustLabels(pt ? ptBR : en)
    }

    /// Real New York places with their real Commons photos and credits (as the server's Wikipedia check returns them),
    /// where the demo puts each one in the days, and the card's tag and bullets. Times and costs are made-up estimates.
    struct MustEntry { var place: MustPlace; var day: Int; var plan: PlanPlace }
    static func commons(_ path: String) -> String { "https://upload.wikimedia.org/wikipedia/commons/thumb/\(path)" }
    static var mustCatalog: [MustEntry] {
        func card(_ name: String, _ desc: String, _ photo: String, _ credit: String, _ license: String, tag: (String, String), bullets: ([String], [String])) -> MustPlace {
            MustPlace(key: "en:" + name, name: name, desc: desc, photo: commons(photo), credit: credit + " / Wikimedia Commons", license: license,
                      url: "https://en.wikipedia.org/wiki/" + name.replacingOccurrences(of: " ", with: "_"), tag: pt ? tag.1 : tag.0, bullets: pt ? bullets.1 : bullets.0)
        }
        return [
            MustEntry(place: card("Statue of Liberty", pt ? "Escultura colossal no porto de Nova York" : "Colossal sculpture in New York Harbor",
                                  "8/89/Front_view_of_Statue_of_Liberty_%28cropped%29.jpg/960px-Front_view_of_Statue_of_Liberty_%28cropped%29.jpg", "AskALotl", "CC0",
                                  tag: ("First visit", "Primeira visita"), bullets: (["🗽 Ferry to Liberty Island", "🛥️ Short ride, stroller-friendly", "⏱️ ~3 h · ~R$ 700 (estimate)"],
                                                                                    ["🗽 Balsa até a Liberty Island", "🛥️ Trajeto curto, dá para levar carrinho", "⏱️ ~3 h · ~R$ 700 (estimativa)"])),
                      day: 3, plan: place("Statue of Liberty", "activity", "Liberty Island", "09:00", 180, "Ferry from Battery Park; back by nap time", 700, 40.6892, -74.0445)),
            MustEntry(place: card("Central Park Zoo", pt ? "Zoológico em Manhattan, Nova York" : "Zoo in Manhattan, New York",
                                  "1/15/Central_Park_Zoo_area.jpg/960px-Central_Park_Zoo_area.jpg", "Tim Rodenberg", "CC BY 2.0",
                                  tag: ("Toddlers · animals", "Crianças · bichos"), bullets: (["🦭 Sea lions and penguins", "👶 Small and easy with a stroller", "⏱️ ~2 h · ~R$ 290 (estimate)"],
                                                                                           ["🦭 Leões-marinhos e pinguins", "👶 Pequeno e fácil com carrinho", "⏱️ ~2 h · ~R$ 290 (estimativa)"])),
                      day: 0, plan: place("Central Park Zoo", "activity", "Central Park", "09:30", 120, "Small zoo, perfect for little legs", 290, 40.7678, -73.9718)),
            MustEntry(place: card("American Museum of Natural History", pt ? "Museu de história natural em Manhattan" : "Natural history museum in Manhattan, New York",
                                  "e/ec/USA-NYC-American_Museum_of_Natural_History.JPG/960px-USA-NYC-American_Museum_of_Natural_History.JPG", "Ingfbruno", "CC BY-SA 3.0",
                                  tag: ("Rainy-day pick", "Para dia de chuva"), bullets: (["🦕 Dinosaurs and the blue whale", "🚼 Lifts and changing rooms", "⏱️ ~2.5 h · ~R$ 620 (estimate)"],
                                                                                         ["🦕 Dinossauros e a baleia-azul", "🚼 Elevadores e fraldários", "⏱️ ~2,5 h · ~R$ 620 (estimativa)"])),
                      day: 1, plan: place("American Museum of Natural History", "activity", "Upper West Side", "10:00", 150, "Dinosaurs and the blue whale", 620, 40.7813, -73.9740)),
            MustEntry(place: card("Brooklyn Bridge", pt ? "Ponte em Nova York" : "Bridge in New York City",
                                  "f/f0/Brooklyn_Bridge_and_the_Lower_Manhattan_skyline_from_Pebble_Beach%2C_New_York.jpg/960px-Brooklyn_Bridge_and_the_Lower_Manhattan_skyline_from_Pebble_Beach%2C_New_York.jpg",
                                  "Christian David", "CC BY-SA 4.0",
                                  tag: ("Iconic views", "Vista icônica"), bullets: (["🌉 Walk over to DUMBO", "🚶 Long walk, busy at midday", "⏱️ ~1.5 h · free"],
                                                                                    ["🌉 Travessia a pé até DUMBO", "🚶 Caminhada longa, cheia ao meio-dia", "⏱️ ~1,5 h · grátis"])),
                      day: 3, plan: place("Brooklyn Bridge", "activity", "DUMBO", "10:30", 90, "Walk over the bridge", 0, 40.7061, -73.9969)),
            MustEntry(place: card("Bryant Park", pt ? "Parque público em Manhattan" : "Public park in Manhattan, New York",
                                  "a/a6/New-York_-_Bryant_Park.jpg/960px-New-York_-_Bryant_Park.jpg", "Jean-Christophe BENOIST", "CC BY 3.0",
                                  tag: ("Easy break", "Pausa fácil"), bullets: (["🎠 Carousel and open lawn", "🧸 Shade and snacks for little ones", "⏱️ ~1 h · ~R$ 60 (estimate)"],
                                                                               ["🎠 Carrossel e gramado aberto", "🧸 Sombra e lanches para os pequenos", "⏱️ ~1 h · ~R$ 60 (estimativa)"])),
                      day: 2, plan: place("Bryant Park", "activity", "Midtown", "09:30", 60, "Carousel and open lawn", 60, 40.7536, -73.9832)),
            MustEntry(place: card("Empire State Building", pt ? "Arranha-céu em Manhattan" : "Office skyscraper in Manhattan, New York",
                                  "1/10/Empire_State_Building_%28aerial_view%29.jpg/960px-Empire_State_Building_%28aerial_view%29.jpg", "Sam Valadi", "Public domain",
                                  tag: ("City views", "Vista da cidade"), bullets: (["🏙️ The 86th-floor deck", "⏳ Queues; go early", "⏱️ ~1.5 h · ~R$ 900 (estimate)"],
                                                                                  ["🏙️ O mirante do 86º andar", "⏳ Filas; vá cedo", "⏱️ ~1,5 h · ~R$ 900 (estimativa)"])),
                      day: 2, plan: place("Empire State Building", "activity", "Midtown", "10:00", 90, "Views from the 86th floor", 900, 40.7484, -73.9857)),
        ]
    }

    /// W12a: "Anything you already want to see?"
    static func mustAsk(_ m: inout Must, draft d: PlanDraft) -> PlanReply {
        m.stage = "ask"
        let dest = d.destination.isEmpty ? "New York" : d.destination
        let l = mustLabels(dest)
        return PlanReply(reply: pt ? "Tem algo em \(dest) que você já sabe que quer ver? Eu garanto que vai estar no roteiro."
                                   : "Is there anything in \(dest) you already know you want to see? I'll make sure it's in the plan.",
                         chips: [l["done"], l["none"]], draft: d, ask: "mustsee", ui: .mustPick(.init(destination: dest, pins: m.pins, labels: l)))
    }

    /// A tap in W12a (pins or "Nothing in mind") shows the cards; one in W12b drafts the days (or has no more cards).
    static func mustAnswer(_ a: PlanAnswer, _ m: inout Must, draft current: PlanDraft, today: Date) -> PlanReply {
        var d = current
        let dest = d.destination.isEmpty ? "New York" : d.destination
        let l = mustLabels(dest)
        let catalog = mustCatalog
        let days = max(1, d.nights ?? 4)
        if m.stage == "ask" || m.stage == "new" {
            m.pins = a.fields["none"] != nil ? [] : (a.fields["pins"]?.array ?? []).compactMap { p -> MustPlace? in
                if let k = p["key"]?.string { return catalog.first { $0.place.key == k }.map { stripCard($0.place) } ?? m.pins.first { $0.key == k } }
                return p["text"]?.string.map { MustPlace(key: "wish:" + $0.lowercased(), name: $0, wish: true) }
            }
            m.stage = "cards"
            let cards = catalog.map(\.place).filter { c in !m.pins.contains { $0.key == c.key } }.prefix(5)
            return PlanReply(reply: pt ? "Estes são os lugares mais legais para a sua viagem. Tem interesse?" : "These are the hottest spots for your trip. Interested?",
                             chips: [l["draft"], l["more"]], draft: d, ask: "mustsee",
                             ui: .mustCards(.init(destination: dest, days: days, cards: Array(cards), pins: m.pins, liked: m.liked, skipped: m.skipped, labels: l)))
        }
        let liked = Set(a.fields["liked"]?.array?.compactMap(\.string) ?? []), skipped = Set(a.fields["skipped"]?.array?.compactMap(\.string) ?? [])
        m.liked = catalog.map(\.place).filter { liked.contains($0.key) }
        m.skipped = catalog.map(\.place).filter { skipped.contains($0.key) }
        if a.fields["more"] != nil {
            // The demo has no more places it can check: the recap straight away, as the server does then.
            return PlanReply(reply: pt ? "Não consegui conferir mais lugares agora, então vou planejar em torno das suas escolhas."
                                       : "I couldn't check any more places just now, so I'll plan around your picks.",
                             chips: [l["draft"]], draft: d, ask: "mustsee",
                             ui: .mustCards(.init(destination: dest, days: days, cards: [], pins: m.pins, liked: m.liked, skipped: m.skipped, labels: l)))
        }
        m.stage = "done"
        // The days: pins and likes on their day in the morning (marked 📌 / ♥); skipped places never in them.
        if d.days.isEmpty { d.days = Self.days(start: Fmt.date(d.startDate) ?? today) }
        let skipNames = Set(m.skipped.map(\.name))
        for i in d.days.indices { d.days[i].places.removeAll { skipNames.contains($0.name) } }
        let musts: [(MustPlace, String)] = m.pins.map { ($0, "pin") } + m.liked.map { ($0, "like") }
        for (p, kind) in musts {
            let spots: [(Int, Int)] = d.days.indices.flatMap { di in d.days[di].places.indices.map { (di, $0) } }
            if let at = spots.first(where: { d.days[$0.0].places[$0.1].name == p.name }) {
                d.days[at.0].places[at.1].must = kind
                continue
            }
            var plan: PlanPlace, day: Int
            if p.wish { plan = place("The Lion King on Broadway", "activity", "Theater District", "14:00", 150, "Matinee, so the evening stays calm", 1500, 40.7590, -73.9864); day = min(2, d.days.count - 1) }
            else if let e = catalog.first(where: { $0.place.key == p.key }) { plan = e.plan; day = min(e.day, d.days.count - 1) }
            else { continue }
            plan.must = kind
            if p.wish { plan.why = (pt ? "Para “\(p.name)”: " : "For “\(p.name)”: ") + plan.why }
            // The Statue replaces the ferry views it makes pointless.
            if p.key == "en:Statue of Liberty" { d.days[day].places.removeAll { $0.name == "Statue of Liberty ferry views" } }
            d.days[day].places.append(plan)
            d.days[day].places.sort { ($0.time ?? "") < ($1.time ?? "") }
        }
        if let i = d.days.firstIndex(where: { $0.title == "Brooklyn Bridge and the waterfront" }), skipNames.contains("Brooklyn Bridge") {
            d.days[i].title = "The Statue and DUMBO"
        }
        let n = m.pins.count + m.liked.count
        return PlanReply(reply: (pt ? "Aqui está o rascunho, com os seus \(n) imperdíveis nos dias." : "Here's a first draft, with your \(n) must-sees in the days.")
                         + (pt ? " Troque ou remova o que quiser e crie a viagem." : " Swap or remove anything, then create the trip."),
                         chips: ["Looks good"], draft: d)
    }

    static func stripCard(_ p: MustPlace) -> MustPlace { var p = p; p.tag = nil; p.bullets = []; return p }

    /// The trip brief the server would keep, made from the draft.
    public static func brief(_ d: PlanDraft, needs: [String] = [], must: Must = Must()) -> PlanBrief {
        func item(_ topic: String, _ title: String, _ label: String?) -> JSON {
            ["topic": .string(topic), "title": .string(title), "state": .string(label == nil ? "unknown" : "known"), "label": .string(label ?? "")]
        }
        let when: String? = d.startDate != nil ? Fmt.range(d.startDate, d.endDate)
            : d.month != nil ? [Fmt.monthYear(d.month), d.nights.map { "\($0) nights" }].compactMap { $0 }.joined(separator: " · ") : d.nights.map { "Flexible · \($0) nights" }
        let items: [JSON] = [
            item("vibe", "Trip", d.interests.isEmpty ? nil : PlanBrief.short(Array(d.interests.prefix(2).map { $0.capitalized }))),
            item("who", "Who", d.travelers.map { ["\($0) people", PlanBrief.short(needs)].filter { !$0.isEmpty }.joined(separator: " · ") }),
            item("where", "Where", d.destination.isEmpty ? nil : d.destination),
            item("when", "When", when),
            item("budget", "Budget", d.budgetBrl.map { Fmt.wholeMoney($0, "BRL") }),
            item("pace", "Pace", d.pace?.capitalized),
            item("interests", "Interests", d.interests.isEmpty ? nil : PlanBrief.short(d.interests.map { $0.capitalized })),
            mustItem(must),
        ]
        return PlanBrief(raw: ["v": 1, "items": .array(items)])
    }

    /// The brief's 📍 chip: ? until asked, "2 + picking…" during the cards, "✓ 5 must-sees" once drafted.
    static func mustItem(_ m: Must) -> JSON {
        let n = m.pins.count + m.liked.count
        let (state, label): (String, String) = switch m.stage {
        case "cards": ("picking", pt ? "\(n) + escolhendo…" : "\(n) + picking…")
        case "done" where n > 0: ("known", pt ? "\(n) imperdíveis" : "\(n) must-sees")
        case "done": ("skipped", "–")
        default: ("unknown", "")
        }
        return ["topic": "mustsee", "title": .string(pt ? "Imperdíveis" : "Must-see"), "state": .string(state), "label": .string(label)]
    }

    static func find(_ q: String, in d: PlanDraft) -> (Int, Int)? {
        for (di, day) in d.days.enumerated() {
            if let pi = day.places.firstIndex(where: { q.contains($0.name.lowercased()) }) { return (di, pi) }
        }
        return nil
    }
}

// MARK: AI-suggested checklist

extension DemoData {
    static let maxChecklistIdeas = 12

    /// A suggestion for the checklist: what, on which list, why, and how many days before the trip it's due.
    struct ChecklistIdea: Sendable, Hashable {
        var title: String
        var list: TaskList
        var why: String
        var daysBefore: Int?
    }

    /// The demo's suggestions for a trip from Brasília: made up, but true to the place and the month
    /// (passport and visa for the United States, a coat for New York in winter, sunscreen for Florida).
    static func checklistIdeas(for trip: Trip) -> [ChecklistIdea] {
        let place = (trip.title + " " + (trip.destinations ?? "")).lowercased()
        let has = { (words: [String]) in words.contains { place.contains($0) } }
        let north = has(["new york", "nyc", "chicago", "boston", "washington"])
        let south = has(["miami", "orlando", "florida"])
        let usa = north || south || has(["usa", "united states", "los angeles", "san francisco", "las vegas"])
        let city = (trip.destinations ?? trip.title).split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? trip.title
        let month = (trip.startDate ?? trip.month).flatMap { s -> Int? in
            let parts = s.split(separator: "-")
            return parts.count >= 2 ? Int(parts[1]) : nil
        }
        let monthName = month.flatMap { m -> String? in
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
            return (1...12).contains(m) ? f.monthSymbols[m - 1] : nil
        }
        var out: [ChecklistIdea] = []
        if usa {
            out.append(ChecklistIdea(title: "Check that passports are valid for the trip", list: .todo,
                                     why: "The United States asks for a passport valid for the whole stay", daysBefore: 60))
            out.append(ChecklistIdea(title: "Check the US visa or ESTA", list: .todo,
                                     why: "Brazilian passports need a US visa; a visa-waiver passport only needs an ESTA", daysBefore: 45))
            out.append(ChecklistIdea(title: "Buy travel insurance", list: .todo, why: "Medical care in the United States is expensive", daysBefore: 14))
        }
        if let m = month, let name = monthName {
            if north && [11, 12, 1, 2, 3].contains(m) {
                out.append(ChecklistIdea(title: "Pack warm coats, gloves and hats", list: .packing, why: "\(city) is around 0 °C in \(name)", daysBefore: nil))
            } else if south || (north && (6...8).contains(m)) {
                out.append(ChecklistIdea(title: "Pack sunscreen, hats and light clothes", list: .packing, why: "\(city) is usually around 30 °C in \(name)", daysBefore: nil))
            }
        }
        if usa {
            out.append(ChecklistIdea(title: "Pack a US plug adapter", list: .packing, why: "The United States uses type A and B plugs", daysBefore: nil))
            out.append(ChecklistIdea(title: "Tell the bank you're travelling", list: .todo, why: "So the cards work abroad", daysBefore: 7))
        }
        out.append(ChecklistIdea(title: "Download offline maps", list: .todo, why: "For \(city) without mobile data", daysBefore: 2))
        return out
    }

    /// `daysBefore` the trip starts, never before today; nil without dates or for a trip already over.
    static func dueDate(start: String?, daysBefore: Int?, today: Date) -> String? {
        guard let start, let daysBefore else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
        guard let s = f.date(from: start) else { return nil }
        let now = f.string(from: today)
        if start < now { return nil }
        let due = f.string(from: s.addingTimeInterval(Double(-daysBefore) * 86_400))
        return max(due, now)
    }
}
