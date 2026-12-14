import Foundation

/// A made-up family trip kept in memory: the app's demo mode, the simulator walkthrough and previews.
/// Names, prices and codes are invented; nothing here comes from a real account.
public actor DemoService: TravelService {
    public nonisolated var isDemo: Bool { true }
    var full: TripFull
    var budgetData: BudgetData
    var settings: AISettings
    var nextId = 1000
    let user = User(id: 1, email: "alex@example.com", name: "Alex", isAdmin: true, hasPassword: true)

    public init(today: Date = Date()) {
        full = DemoData.trip(today: today)
        budgetData = DemoData.budget
        settings = AISettings(provider: "builtin", model: "demo", hasKey: false, keyHint: nil, providers: DemoData.providers)
    }

    func newId() -> Int { nextId += 1; return nextId }

    public func me() async throws -> Me { Me(user: user, timezone: "America/Sao_Paulo") }
    public func trips() async throws -> [TripSummary] {
        let t = full.trip
        return [TripSummary(id: t.id, title: t.title, destinations: t.destinations, startDate: t.startDate, endDate: t.endDate, travelers: 4, role: .owner,
                            itemCount: full.items.count, photoCount: full.photos.count, memberCount: full.members.count, cover: nil,
                            docWarnings: DocWarnings(bad: 0, warn: full.warningCount), suggestions: 0),
                DemoData.pastTrip]
    }
    public func trip(_ id: Int) async throws -> TripFull { full }
    public func createTrip(_ body: Body) async throws -> Int { full.trip.id }
    public func updateTrip(_ id: Int, _ body: Body) async throws {
        if let n = body["notes"]?.string { full.trip.notes = n }
        if let t = body["title"]?.string { full.trip.title = t }
    }
    public func deleteTrip(_ id: Int) async throws {}

    public func addItem(trip: Int, _ body: Body) async throws -> Item {
        let item = Item(id: newId(), kind: ItemKind(rawValue: body["kind"]?.string ?? "") ?? .activity, status: ItemStatus(rawValue: body["status"]?.string ?? "") ?? .idea,
                        title: body["title"]?.string ?? "New plan", startDate: body["start_date"]?.string, startTime: body["start_time"]?.string,
                        location: body["location"]?.string, notes: body["notes"]?.string, price: body["price"]?.number, currency: body["currency"]?.string)
        full.items.append(item)
        return item
    }
    public func updateItem(_ id: Int, _ body: Body) async throws -> Item {
        guard let i = full.items.firstIndex(where: { $0.id == id }) else { throw APIError(status: 404, message: "Not found") }
        var it = full.items[i]
        if let v = body["title"]?.string { it.title = v }
        if let v = body["status"]?.string, let s = ItemStatus(rawValue: v) { it.status = s }
        if let v = body["start_date"]?.string { it.startDate = v }
        if let v = body["start_time"]?.string { it.startTime = v }
        if let v = body["location"]?.string { it.location = v }
        if let v = body["notes"]?.string { it.notes = v }
        if let v = body["confirmation"]?.string { it.confirmation = v }
        if let v = body["price"]?.number { it.price = v }
        full.items[i] = it
        return it
    }
    public func deleteItem(_ id: Int) async throws { full.items.removeAll { $0.id == id } }

    public func budget(trip: Int) async throws -> BudgetData { budgetData }
    public func addExpense(trip: Int, _ body: Body) async throws -> BudgetData {
        let amount = body["amount"]?.number ?? 0, cur = body["currency"]?.string ?? "BRL"
        let brl = cur == "USD" ? amount * (full.fx?.rate ?? 5.4) * 1.035 : amount
        let cat = body["category"]?.string ?? "other"
        budgetData.expenses.insert(Expense(id: newId(), category: cat, title: body["title"]?.string ?? "Expense", date: body["date"]?.string, amount: amount, currency: cur, payment: "card", brl: brl, notes: nil, createdByName: "Alex"), at: 0)
        if let i = budgetData.categories.firstIndex(where: { $0.id == cat }) { budgetData.categories[i].spent += brl }
        budgetData.totalSpent = (budgetData.totalSpent ?? 0) + brl
        return budgetData
    }
    public func deleteExpense(_ id: Int) async throws -> BudgetData { budgetData.expenses.removeAll { $0.id == id }; return budgetData }

    public func addTask(trip: Int, _ body: Body) async throws -> [TripTask] {
        full.tasks.append(TripTask(id: newId(), list: TaskList(rawValue: body["list"]?.string ?? "") ?? .todo, title: body["title"]?.string ?? "To-do",
                                   notes: body["notes"]?.string, dueDate: body["due_date"]?.string, remindDate: body["remind_date"]?.string, remindTime: body["remind_time"]?.string, done: false))
        return full.tasks
    }
    public func updateTask(_ id: Int, _ body: Body) async throws -> [TripTask] {
        if let i = full.tasks.firstIndex(where: { $0.id == id }) {
            if case .bool(let d)? = body["done"] { full.tasks[i].done = d }
            if let t = body["title"]?.string { full.tasks[i].title = t }
        }
        return full.tasks
    }
    public func deleteTask(_ id: Int) async throws -> [TripTask] { full.tasks.removeAll { $0.id == id }; return full.tasks }

    public func addShopping(trip: Int, _ body: Body) async throws -> [ShopItem] {
        full.shopping = (full.shopping ?? []) + [ShopItem(id: newId(), title: body["title"]?.string ?? "Item", url: body["url"]?.string, store: nil, price: body["price"]?.number,
                                                          currency: body["currency"]?.string ?? "USD", qty: Int(body["qty"]?.number ?? 1), who: nil, notes: body["notes"]?.string, bought: false)]
        return full.shopping ?? []
    }
    public func updateShopping(_ id: Int, _ body: Body) async throws -> [ShopItem] {
        if let i = full.shopping?.firstIndex(where: { $0.id == id }), case .bool(let b)? = body["bought"] { full.shopping?[i].bought = b }
        return full.shopping ?? []
    }
    public func deleteShopping(_ id: Int) async throws -> [ShopItem] { full.shopping?.removeAll { $0.id == id }; return full.shopping ?? [] }

    public func addTraveller(trip: Int, name: String?, isSelf: Bool) async throws -> [Traveller] {
        full.travellers.append(Traveller(id: newId(), name: isSelf ? "Alex" : (name ?? "Traveller"), sort: full.travellers.count, userId: isSelf ? 1 : nil,
                                         documents: DocKind.allCases.dropLast().map { Document(id: newId(), kind: $0, status: .todo) }))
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

    public func addMember(trip: Int, email: String, role: Role) async throws -> String? {
        full.members.append(Member(id: newId(), email: email, name: email.components(separatedBy: "@").first?.capitalized ?? email, role: role, hasPassword: false))
        return "https://example.com/#setup=demo"
    }
    public func setRole(trip: Int, member: Int, role: Role) async throws -> [Member] {
        if let i = full.members.firstIndex(where: { $0.id == member }) { full.members[i].role = role }
        return full.members
    }
    public func removeMember(trip: Int, member: Int) async throws { full.members.removeAll { $0.id == member } }

    public func uploadPhoto(trip: Int, data: Data, name: String, takenAt: Date?) async throws -> Photo {
        let p = Photo(id: newId(), caption: "", takenAt: nil, width: nil, height: nil, urls: nil)
        full.photos.append(p)
        return p
    }
    public func putPhotoVariant(_ id: Int, variant: String, jpeg: Data) async throws {}
    public func deletePhoto(_ id: Int) async throws { full.photos.removeAll { $0.id == id } }

    public func ask(trip: Int, messages: [ChatMessage]) async throws -> AskReply {
        try? await Task.sleep(nanoseconds: 900_000_000)
        let q = messages.last?.content.lowercased() ?? ""
        if q.contains("car seat") || q.contains("to-do") || q.contains("todo") {
            return AskReply(reply: "You rented the SUV from Sunshine Cars for R$ 4.280,00, picked up on 22 Apr at MIA. I can add a to-do to book two toddler car seats with the rental.",
                            actions: [AIAction(type: "add_task", task: ["title": "Book two toddler car seats with the rental", "list": "todo", "due_date": "2027-03-15"])])
        }
        return AskReply(reply: "Day 3 is Zoo Miami in the morning, with lunch nearby and a nap back at the hotel. Plan indoor time after 2 pm: April afternoons often bring rain.", actions: [])
    }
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
    public func file(_ path: String) async throws -> Data { throw APIError(status: 404, message: "Demo files aren't available.") }
    public func signOut() async {}
}

public enum DemoData {
    static let providers = [
        AIProviderInfo(id: "builtin", label: "Built-in (free)", needsKey: false, defaultModel: "demo", keyUrl: nil),
        AIProviderInfo(id: "anthropic", label: "Claude (Anthropic)", needsKey: true, defaultModel: "claude-sonnet-5-5", keyUrl: "https://console.anthropic.com/settings/keys"),
        AIProviderInfo(id: "openai", label: "ChatGPT (OpenAI)", needsKey: true, defaultModel: "gpt-5-mini", keyUrl: "https://platform.openai.com/api-keys"),
        AIProviderInfo(id: "gemini", label: "Gemini (Google)", needsKey: true, defaultModel: "gemini-2.5-flash", keyUrl: "https://aistudio.google.com/apikey"),
    ]

    static let pastTrip = TripSummary(id: 7, title: "Lisbon & Porto", destinations: "Lisbon, Porto", startDate: "2026-05-03", endDate: "2026-05-12", travelers: 4, role: .owner,
                                      itemCount: 18, photoCount: 42, memberCount: 2, cover: nil, docWarnings: DocWarnings(bad: 0, warn: 0), suggestions: 0)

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
        let warn = [DocWarning(level: "warn", text: "Passport: add the expiry date.")]
        func docs(_ base: Int, have: Bool) -> [Document] {
            [Document(id: base, travellerId: base / 10, kind: .passport, label: nil, status: have ? .have : .todo, expires: have ? "2031-08-17" : nil, notes: nil, file: nil, warnings: have ? [] : warn),
             Document(id: base + 1, travellerId: base / 10, kind: .visa, label: nil, status: have ? .have : .applied, expires: have ? "2035-02-10" : nil, notes: nil, file: nil, warnings: []),
             Document(id: base + 2, travellerId: base / 10, kind: .insurance, label: "Travel insurance · Assist", status: .have, expires: "2027-05-03", notes: nil,
                      file: DocFile(name: "insurance-policy.pdf", type: "application/pdf", size: 412_000, url: "/documents/\(base + 2)/file"), warnings: [])]
        }
        let travellers = [
            Traveller(id: 10, name: "Alex", sort: 0, userId: 1, documents: docs(100, have: true)),
            Traveller(id: 11, name: "Maria", sort: 1, userId: 2, documents: docs(110, have: true)),
            Traveller(id: 12, name: "Theo", sort: 2, userId: nil, documents: docs(120, have: false)),
            Traveller(id: 13, name: "Lia", sort: 3, userId: nil, documents: docs(130, have: false)),
        ]
        let tasks = [
            TripTask(id: 40, list: .todo, title: "Renew Theo's passport", dueDate: "2027-02-01", remindDate: "2027-01-20", remindTime: "09:00", done: false),
            TripTask(id: 41, list: .todo, title: "Book Frost Museum tickets", dueDate: "2027-04-01", done: false),
            TripTask(id: 42, list: .todo, title: "Buy travel insurance", done: true),
            TripTask(id: 43, list: .packing, title: "Stroller fan", done: false),
            TripTask(id: 44, list: .packing, title: "Swimsuits ×4", done: false),
            TripTask(id: 45, list: .packing, title: "Sunscreen SPF 50", done: true),
            TripTask(id: 46, list: .packing, title: "Universal adapters", done: false),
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
        let members = [Member(id: 1, email: "alex@example.com", name: "Alex", role: .owner, hasPassword: true),
                       Member(id: 2, email: "maria@example.com", name: "Maria", role: .editor, hasPassword: true),
                       Member(id: 3, email: "grandma@example.com", name: "Rosa", role: .viewer, hasPassword: false)]
        return TripFull(trip: trip, members: members, items: items, photos: [], travellers: travellers, tasks: tasks, shopping: shopping, passes: [pass, pass2],
                        fx: FX(rate: 5.42, quoted: "2026-12-14"))
    }

    public static let budget = BudgetData(
        categories: [BudgetCategory(id: "flights", budget: 18_000, spent: 17_640), BudgetCategory(id: "hotels", budget: 17_000, spent: 16_020),
                     BudgetCategory(id: "transport", budget: 5_000, spent: 4_280), BudgetCategory(id: "activities", budget: 5_000, spent: 3_590),
                     BudgetCategory(id: "food", budget: 6_000, spent: 840), BudgetCategory(id: "shopping", budget: 3_000, spent: 135), BudgetCategory(id: "other", budget: nil, spent: 0)],
        totalBudget: 54_000, totalSpent: 42_505,
        expenses: [Expense(id: 80, category: "food", title: "Groceries · Publix", date: "2026-12-10", amount: 155, currency: "USD", payment: "card", brl: 840, notes: nil, createdByName: "Maria"),
                   Expense(id: 81, category: "shopping", title: "Kids' rain ponchos", date: "2026-12-08", amount: 24, currency: "USD", payment: "card", brl: 135, notes: nil, createdByName: "Alex")])
}

