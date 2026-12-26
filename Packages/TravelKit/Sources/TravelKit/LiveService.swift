import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The real Travel server. Signs every request with the device token from pairing (Bearer), so no
/// cookie or CSRF dance is needed. Reads are saved to `OfflineCache` and served from it when offline.
public final class LiveService: TravelService, @unchecked Sendable {
    public let server: URL
    let token: String
    let session: URLSession
    public let cache: OfflineCache
    public let status = NetworkStatus()
    public var isDemo: Bool { false }

    public init(server: URL, token: String, cache: OfflineCache, session: URLSession = .shared) {
        self.server = server; self.token = token; self.cache = cache; self.session = session
    }

    /// Trade the one-time code shown in Account → iPhone app for this device's token.
    public static func pair(server: URL, code: String, deviceName: String, session: URLSession = .shared) async throws -> PairResult {
        var req = URLRequest(url: server.appendingPathComponent("auth/device"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "X-Trips-CSRF")
        req.httpBody = try Coders.encoder.encode(["code": code, "name": deviceName])
        let (data, res) = try await Self.send(req, session: session)
        try Self.check(data, res)
        return try Coders.decoder.decode(PairResult.self, from: data)
    }

    /// Make an account (sign-up is open to anyone with the link) and sign this iPhone in with it.
    /// `lang` picks the language of the "Confirm your email" message the server sends.
    public static func register(server: URL, name: String, email: String, password: String, deviceName: String, lang: String? = nil, session: URLSession = .shared) async throws -> PairResult {
        try await auth(server, "auth/register", ["name": .string(name), "email": .string(email), "password": .string(password), "device": .bool(true), "device_name": .string(deviceName), "lang": .string(lang ?? language)], session: session)
    }

    /// Sign this iPhone in with the email and password of an existing account.
    public static func signIn(server: URL, email: String, password: String, deviceName: String, session: URLSession = .shared) async throws -> PairResult {
        try await auth(server, "auth/device", ["email": .string(email), "password": .string(password), "name": .string(deviceName)], session: session)
    }

    /// Whether the server lets new people make an account.
    public static func signupOpen(server: URL, session: URLSession = .shared) async -> Bool {
        struct Status: Decodable { var signup: Bool? }
        guard let (data, res) = try? await send(URLRequest(url: server.appendingPathComponent("auth/status")), session: session), res.statusCode == 200 else { return true }
        return (try? Coders.decoder.decode(Status.self, from: data))?.signup ?? true
    }

    /// Ask for an email with a link to choose a new password. Always answers ok, so it never tells who has an account.
    /// The phone's time zone lets the email say when it was asked for in the person's own time ("requested from").
    public static func forgotPassword(server: URL, email: String, tz: String = TimeZone.current.identifier, lang: String? = nil, session: URLSession = .shared) async throws {
        _ = try await post(server, "auth/forgot", ["email": .string(email), "tz": .string(tz), "lang": .string(lang ?? language)], session: session)
    }

    /// Set a new password with the token from the emailed link, and sign this iPhone in with it.
    public static func resetPassword(server: URL, token: String, password: String, deviceName: String, session: URLSession = .shared) async throws -> PairResult {
        try await auth(server, "auth/reset", ["token": .string(token), "password": .string(password), "device": .bool(true), "device_name": .string(deviceName)], session: session)
    }

    static func auth(_ server: URL, _ path: String, _ body: Body, session: URLSession) async throws -> PairResult {
        try Coders.decoder.decode(PairResult.self, from: try await post(server, path, body, session: session))
    }

    /// The signed-out /auth calls: JSON body plus the CSRF header the server asks of them.
    static func post(_ server: URL, _ path: String, _ body: Body, session: URLSession) async throws -> Data {
        var req = URLRequest(url: server.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "X-Trips-CSRF")
        req.httpBody = try Coders.encoder.encode(body)
        let (data, res) = try await Self.send(req, session: session)
        try Self.check(data, res)
        return data
    }

    // MARK: transport

    static func send(_ req: URLRequest, session: URLSession) async throws -> (Data, HTTPURLResponse) {
        try await withCheckedThrowingContinuation { cont in
            session.dataTask(with: req) { data, res, err in
                if let err { cont.resume(throwing: err); return }
                guard let http = res as? HTTPURLResponse else { cont.resume(throwing: APIError(status: 0, message: Fmt.text("No answer from the server."))); return }
                cont.resume(returning: (data ?? Data(), http))
            }.resume()
        }
    }

    static func check(_ data: Data, _ res: HTTPURLResponse) throws {
        guard !(200..<300).contains(res.statusCode) else { return }
        struct Refused: Decodable { var error: String?; var reason: String?; var code: String?; var field: String?; var place: String?; var amount: Double? }
        let r = try? JSONDecoder().decode(Refused.self, from: data)
        // AI features answer 403 { code: "ai_consent_required" } until the person agrees.
        // Profile checks answer 400 { code: "bad_airport" } and the like.
        let reason = r?.reason ?? r?.code
        let need = PlanNeed.read(data, status: res.statusCode)
        let place: String? = switch reason {
        case "concierge_place": r?.place.map { String(format: Fmt.text("We couldn't find “%@”. Check the spelling, or choose a place from the list."), $0) }
        case "concierge_same_place": Fmt.text("Choose two different places.")
        case "concierge_unclear": Fmt.text("I can search flights, hotels and attractions. Say which one you want.")
        case "concierge_field": conciergeField(r?.field)
        default: nil
        }
        let words = need.flatMap(PlanNeed.words) ?? place ?? (reason == "ai_off" ? Fmt.text("AI features are switched off for now. Everything else works, and so does your own AI if you connect one in Trip settings → AI settings.") : nil)
        throw APIError(status: res.statusCode, message: words ?? r?.error ?? String(format: Fmt.text("The server answered %d."), res.statusCode), reason: reason, plan: need, field: r?.field, amount: r?.amount)
    }

    /// What to correct in a search the server refused, by the field it names.
    static func conciergeField(_ field: String?) -> String {
        switch field {
        case "depart", "checkin", "date": Fmt.text("That date has passed.")
        case "return": Fmt.text("The return is before the departure.")
        case "checkout": Fmt.text("Check-out has to be after check-in.")
        case "children": Fmt.text("Children’s ages go up to 17. Count anyone older as an adult.")
        default: Fmt.text("Some details are still missing.")
        }
    }

    func request(_ method: String, _ path: String, body: Data? = nil, contentType: String = "application/json") -> URLRequest {
        var req = URLRequest(url: URL(string: path, relativeTo: server)!)
        req.httpMethod = method
        req.timeoutInterval = method == "GET" ? 20 : 120
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(Self.language, forHTTPHeaderField: "Accept-Language")
        if let body { req.httpBody = body; req.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        return req
    }

    func raw(_ req: URLRequest) async throws -> Data {
        var asked = Set<String>()
        while true {
            do { return try await rawOnce(req) }
            catch let e as APIError where e.needsAIConsent && asked.insert("consent").inserted {
                // The first AI feature used: ask (the consent sheet), save the yes, then do what was asked.
                guard let ask = AIConsentGate.shared.ask, await ask() else { throw e }
                _ = try await setAIConsent(true)
            } catch let e as APIError where e.plan != nil && req.httpMethod != "GET" && asked.insert("plan").inserted {
                // Something the person did needs a plan: offer it, and do it if they get one. Never for what loads by itself.
                guard let need = e.plan, let ask = PlanGate.shared.ask, await ask(need) else { throw e }
            }
        }
    }

    func rawOnce(_ req: URLRequest) async throws -> Data {
        do {
            let (data, res) = try await Self.send(req, session: session)
            try Self.check(data, res)
            status.set(offline: false)
            return data
        } catch let e as URLError {
            status.set(offline: true)
            throw req.httpMethod == "GET" ? e : APIError.offline
        }
    }

    /// GET with the offline cache: a fresh answer is saved; without a connection the saved one is used.
    func get<T: Decodable>(_ path: String, _ type: T.Type, key: String) async throws -> T {
        do {
            let data = try await raw(request("GET", path))
            cache.save(data, key: key)
            return try Coders.decoder.decode(T.self, from: data)
        } catch is URLError {
            guard let data = cache.load(key: key) else { throw APIError(status: -1, message: Fmt.text("You're offline, and this isn't saved on the phone yet.")) }
            return try Coders.decoder.decode(T.self, from: data)
        }
    }

    func write<T: Decodable>(_ method: String, _ path: String, _ body: Body? = [:], as type: T.Type) async throws -> T {
        let data = try await raw(request(method, path, body: try body.map { try Coders.encoder.encode($0) }))
        return try Coders.decoder.decode(T.self, from: data)
    }
    func write(_ method: String, _ path: String, _ body: Body? = [:]) async throws {
        _ = try await raw(request(method, path, body: try body.map { try Coders.encoder.encode($0) }))
    }

    /// The app's language, so what the server writes (review summaries, AI replies, errors) comes back in it.
    /// The language picked in the app (AppLanguage) wins over the iPhone's.
    static var language: String { AppLanguage.chosen ?? Bundle.main.preferredLocalizations.first.map { $0 == "Base" ? "en" : $0 } ?? "en" }

    struct Trips: Decodable { var trips: [TripSummary] }
    struct Tasks: Decodable { var tasks: [TripTask] }
    struct Shopping: Decodable { var shopping: [ShopItem] }
    struct Travellers: Decodable { var travellers: [Traveller] }
    struct Passes: Decodable { var passes: [Pass] }
    struct Members: Decodable { var members: [Member] }
    struct ItemBox: Decodable { var item: Item }
    struct PhotoBox: Decodable { var photo: Photo }
    struct Created: Decodable { var trip: Trip }
    struct SentInvites: Decodable { var invites: [SentInvite] }
    struct Pending: Decodable { var invites: [PendingInvite] }
    struct CodeBox: Decodable { var code: ShareCode? }
    struct Models: Decodable { var models: [String] }

    // MARK: endpoints (src/server.mjs)

    public func me() async throws -> Me {
        let me = try await get("/api/me", Me.self, key: "me")
        IdentityDocs.on = me.identityDocuments == true
        SocialImportSwitch.on = me.sharedPosts == true
        ConciergeSearchSwitch.on = me.conciergeSearch == true
        return me
    }
    public func trips() async throws -> [TripSummary] { try await get("/api/trips", Trips.self, key: "trips").trips }
    /// Keeps a copy for offline use, unless the trip's plan doesn't include it: then the copy goes, and offline it says why.
    public func trip(_ id: Int) async throws -> TripFull {
        let key = "trip-\(id)", locked = "locked-\(id)"
        do {
            let t = try await get("/api/trips/\(id)", TripFull.self, key: key)
            if t.plan?.features.offline == false { cache.remove(key: key); cache.save(Data(), key: locked) }
            else { cache.remove(key: locked) }
            return t
        } catch let e as APIError where e.status == -1 && cache.load(key: locked) != nil {
            let need = PlanNeed(code: "plan_required", feature: "offline", tripId: id)
            throw APIError(status: -1, message: PlanNeed.words(need) ?? e.message, plan: need)
        }
    }
    public func freshTrip(_ id: Int) async throws -> TripFull {
        do { return try await write("GET", "/api/trips/\(id)", nil, as: TripFull.self) }
        catch is URLError { throw APIError.offline }
    }
    public func createTrip(_ body: Body) async throws -> Int { try await write("POST", "/api/trips", body, as: Created.self).trip.id }
    public func updateTrip(_ id: Int, _ body: Body) async throws { try await write("PATCH", "/api/trips/\(id)", body) }
    public func deleteTrip(_ id: Int) async throws { try await write("DELETE", "/api/trips/\(id)", nil) }

    public func addItem(trip: Int, _ body: Body) async throws -> Item { try await write("POST", "/api/trips/\(trip)/items", body, as: ItemBox.self).item }
    public func updateItem(_ id: Int, _ body: Body) async throws -> Item { try await write("PATCH", "/api/items/\(id)", body, as: ItemBox.self).item }
    public func deleteItem(_ id: Int) async throws { try await write("DELETE", "/api/items/\(id)", nil) }

    public func review(trip: Int) async throws -> TripReview { try await get("/api/trips/\(trip)/review", TripReview.self, key: "review-\(trip)") }
    public func makeReview(trip: Int, notes: Bool, family: Bool) async throws -> TripReview {
        try await write("POST", "/api/trips/\(trip)/review", ["notes": .bool(notes), "family": .bool(family)], as: TripReview.self)
    }
    public func budget(trip: Int) async throws -> BudgetData { try await get("/api/trips/\(trip)/budget", BudgetData.self, key: "budget-\(trip)") }
    public func setBudget(trip: Int, _ body: Body) async throws -> BudgetData { try await write("PUT", "/api/trips/\(trip)/budget", body, as: BudgetData.self) }
    public func addExpense(trip: Int, _ body: Body) async throws -> BudgetData { try await write("POST", "/api/trips/\(trip)/expenses", body, as: BudgetData.self) }
    public func deleteExpense(_ id: Int) async throws -> BudgetData { try await write("DELETE", "/api/expenses/\(id)", nil, as: BudgetData.self) }

    public func addTask(trip: Int, _ body: Body) async throws -> [TripTask] { try await write("POST", "/api/trips/\(trip)/tasks", body, as: Tasks.self).tasks }
    public func updateTask(_ id: Int, _ body: Body) async throws -> [TripTask] { try await write("PATCH", "/api/tasks/\(id)", body, as: Tasks.self).tasks }
    public func deleteTask(_ id: Int) async throws -> [TripTask] { try await write("DELETE", "/api/tasks/\(id)", nil, as: Tasks.self).tasks }
    public func suggestTasks(trip: Int) async throws -> TaskSuggestions { try await write("POST", "/api/trips/\(trip)/tasks/suggest", [:], as: TaskSuggestions.self) }

    struct Goals: Decodable { let goal: Goal }
    struct Lists: Decodable { let shopLists: [ShopList] }
    public func addGoal(trip: Int, _ body: Body) async throws -> Goal { try await write("POST", "/api/trips/\(trip)/goals", body, as: Goals.self).goal }
    public func goal(_ id: Int) async throws -> Goal { try await write("GET", "/api/goals/\(id)", nil, as: Goals.self).goal }
    public func updateGoal(_ id: Int, _ body: Body) async throws -> Goal { try await write("PATCH", "/api/goals/\(id)", body, as: Goals.self).goal }
    public func deleteGoal(_ id: Int) async throws -> GoalsLeft { try await write("DELETE", "/api/goals/\(id)", nil, as: GoalsLeft.self) }
    public func searchGoal(_ id: Int, widen: Bool) async throws -> Goal { try await write("POST", "/api/goals/\(id)/search", ["widen": .bool(widen)], as: Goals.self).goal }
    public func setGoalPlace(goal: Int, place: Int, dismissed: Bool) async throws -> GoalChange {
        try await write("PATCH", "/api/goals/\(goal)/places/\(place)", ["dismissed": .bool(dismissed)], as: GoalChange.self)
    }
    public func scheduleGoalPlace(goal: Int, place: Int, date: String?, time: String?) async throws -> GoalScheduled {
        try await write("POST", "/api/goals/\(goal)/places/\(place)/schedule", ["date": .text(date), "time": .text(time)], as: GoalScheduled.self)
    }
    public func addShopList(trip: Int, name: String) async throws -> [ShopList] { try await write("POST", "/api/trips/\(trip)/lists", ["name": .string(name)], as: Lists.self).shopLists }
    public func renameShopList(_ id: Int, name: String) async throws -> [ShopList] { try await write("PATCH", "/api/lists/\(id)", ["name": .string(name)], as: Lists.self).shopLists }
    public func deleteShopList(_ id: Int) async throws -> ShopListsChange { try await write("DELETE", "/api/lists/\(id)", nil, as: ShopListsChange.self) }
    public func addShopping(trip: Int, _ body: Body) async throws -> [ShopItem] { try await write("POST", "/api/trips/\(trip)/shopping", body, as: Shopping.self).shopping }
    public func updateShopping(_ id: Int, _ body: Body) async throws -> [ShopItem] { try await write("PATCH", "/api/shopping/\(id)", body, as: Shopping.self).shopping }
    public func deleteShopping(_ id: Int) async throws -> [ShopItem] { try await write("DELETE", "/api/shopping/\(id)", nil, as: Shopping.self).shopping }

    public func addTraveller(trip: Int, name: String?, isSelf: Bool) async throws -> [Traveller] {
        try await write("POST", "/api/trips/\(trip)/travellers", ["name": .text(name), "self": .bool(isSelf)], as: Travellers.self).travellers
    }
    public func renameTraveller(_ id: Int, name: String) async throws -> [Traveller] { try await write("PATCH", "/api/travellers/\(id)", ["name": .string(name)], as: Travellers.self).travellers }
    public func removeTraveller(_ id: Int) async throws -> [Traveller] { try await write("DELETE", "/api/travellers/\(id)", nil, as: Travellers.self).travellers }
    public func addDocument(traveller: Int, _ body: Body) async throws -> [Traveller] { try await write("POST", "/api/travellers/\(traveller)/documents", body, as: Travellers.self).travellers }
    public func updateDocument(_ id: Int, _ body: Body) async throws -> [Traveller] { try await write("PATCH", "/api/documents/\(id)", body, as: Travellers.self).travellers }
    public func deleteDocument(_ id: Int) async throws -> [Traveller] { try await write("DELETE", "/api/documents/\(id)", nil, as: Travellers.self).travellers }
    public func setDocumentFile(_ id: Int, data: Data, name: String, type: String) async throws -> [Traveller] {
        try await write("PUT", "/api/documents/\(id)/file", ["data": .string(data.base64EncodedString()), "name": .string(name), "type": .string(type)], as: Travellers.self).travellers
    }
    public func removeDocumentFile(_ id: Int) async throws -> [Traveller] { try await write("DELETE", "/api/documents/\(id)/file", nil, as: Travellers.self).travellers }

    public func deletePass(_ id: Int) async throws -> [Pass] { try await write("DELETE", "/api/passes/\(id)", nil, as: Passes.self).passes }

    public func inviteMember(trip: Int, email: String, role: Role) async throws -> [SentInvite] {
        try await write("POST", "/api/trips/\(trip)/members", ["email": .string(email), "role": .string(role.rawValue)], as: SentInvites.self).invites
    }
    public func cancelInvite(trip: Int, invite: Int) async throws -> [SentInvite] {
        try await write("DELETE", "/api/trips/\(trip)/invites/\(invite)", nil, as: SentInvites.self).invites
    }
    public func setRole(trip: Int, member: Int, role: Role) async throws -> [Member] {
        try await write("PATCH", "/api/trips/\(trip)/members/\(member)", ["role": .string(role.rawValue)], as: Members.self).members
    }
    public func removeMember(trip: Int, member: Int) async throws { try await write("DELETE", "/api/trips/\(trip)/members/\(member)", nil) }

    public func shareCode(trip: Int) async throws -> ShareCode? { try await write("GET", "/api/trips/\(trip)/share", nil, as: CodeBox.self).code }
    public func newShareCode(trip: Int, role: Role) async throws -> ShareCode {
        guard let c = try await write("POST", "/api/trips/\(trip)/share", ["role": .string(role.rawValue)], as: CodeBox.self).code else { throw APIError(status: 500, message: Fmt.text("No code came back. Try again.")) }
        return c
    }
    public func setShareRole(trip: Int, role: Role) async throws -> ShareCode {
        guard let c = try await write("PATCH", "/api/trips/\(trip)/share", ["role": .string(role.rawValue)], as: CodeBox.self).code else { throw APIError(status: 404, message: Fmt.text("There's no invite code. Make one first.")) }
        return c
    }
    public func revokeShareCode(trip: Int) async throws { try await write("DELETE", "/api/trips/\(trip)/share", nil) }
    public func pendingInvites() async throws -> [PendingInvite] { try await write("GET", "/api/invites", nil, as: Pending.self).invites }
    public func acceptInvite(_ id: Int) async throws -> JoinResult { try await write("POST", "/api/invites/\(id)/accept", [:], as: JoinResult.self) }
    public func declineInvite(_ id: Int) async throws -> [PendingInvite] { try await write("POST", "/api/invites/\(id)/decline", [:], as: Pending.self).invites }
    public func joinPreview(code: String) async throws -> JoinPreview {
        try await write("GET", "/api/join/\(ShareCodes.clean(code))", nil, as: JoinPreview.self)
    }
    public func join(code: String) async throws -> JoinResult { try await write("POST", "/api/join", ["code": .string(ShareCodes.clean(code))], as: JoinResult.self) }

    public func headerOptions(trip: Int, query: String) async throws -> HeaderOptions {
        var q = URLComponents(); q.path = "/api/trips/\(trip)/header"
        if !query.trimmingCharacters(in: .whitespaces).isEmpty { q.queryItems = [URLQueryItem(name: "q", value: query)] }
        // A search, never kept for offline. The photo library can be slow, so it gets longer than other reads.
        var req = request("GET", q.string!)
        req.timeoutInterval = 40
        return try Coders.decoder.decode(HeaderOptions.self, from: try await raw(req))
    }
    public func setHeader(trip: Int, file: String) async throws { try await write("PUT", "/api/trips/\(trip)/header", ["file": .string(file)]) }
    public func autoHeader(trip: Int) async throws { try await write("PUT", "/api/trips/\(trip)/header", ["auto": .bool(true)]) }

    public func uploadPhoto(trip: Int, data: Data, name: String, takenAt: Date?) async throws -> Photo {
        var q = URLComponents(); q.path = "/api/trips/\(trip)/photos"
        q.queryItems = [URLQueryItem(name: "name", value: name)] + (takenAt.map { [URLQueryItem(name: "taken_at", value: ISO8601DateFormatter().string(from: $0))] } ?? [])
        var req = request("POST", q.string!, body: data, contentType: "image/jpeg")
        req.timeoutInterval = 600
        return try Coders.decoder.decode(PhotoBox.self, from: try await raw(req)).photo
    }
    public func putPhotoVariant(_ id: Int, variant: String, jpeg: Data) async throws {
        _ = try await raw(request("PUT", "/api/photos/\(id)/\(variant)", body: jpeg, contentType: "image/jpeg"))
    }
    public func deletePhoto(_ id: Int) async throws { try await write("DELETE", "/api/photos/\(id)", nil) }

    public func ask(trip: Int, messages: [ChatMessage]) async throws -> AskReply {
        let msgs = JSON.array(messages.suffix(20).map { .object(["role": .string($0.role), "content": .string($0.content)]) })
        return try await write("POST", "/api/trips/\(trip)/ask", ["messages": msgs], as: AskReply.self)
    }
    public func conciergeParse(trip: Int, text: String) async throws -> ConciergeReading {
        try await write("POST", "/api/trips/\(trip)/concierge-search/parse", ["text": .string(text), "today": .string(Fmt.today())], as: ConciergeReading.self)
    }
    public func conciergeSearch(trip: Int, request: ConciergeRequest) async throws -> ConciergeResult {
        try await write("POST", "/api/trips/\(trip)/concierge-search", request.body, as: ConciergeResult.self)
    }
    public func flightSearch(_ request: ConciergeRequest) async throws -> ConciergeResult {
        try await write("POST", "/api/flight-search", request.body, as: ConciergeResult.self)
    }
    public func notifySettings() async throws -> NotifySettings { try await get("/api/notifications", NotifySettings.self, key: "notify") }
    public func saveNotify(_ prefs: NotifyPrefs) async throws -> NotifySettings {
        let body = try Coders.decoder.decode(Body.self, from: Coders.encoder.encode(["prefs": prefs]))
        return try await write("PUT", "/api/notifications", body, as: NotifySettings.self)
    }
    /// Never from the offline copy: an old list would bring back alerts already shown.
    public func alertFeed() async throws -> AlertFeed { try await write("GET", "/api/notifications/feed", nil, as: AlertFeed.self) }
    public func pushSettings() async throws -> PushSettings { try await get("/api/notifications/push", PushSettings.self, key: "push") }
    public func savePush(_ prefs: PushPrefs) async throws -> PushSettings {
        let body = try Coders.decoder.decode(Body.self, from: Coders.encoder.encode(["prefs": prefs]))
        return try await write("PUT", "/api/notifications/push", body, as: PushSettings.self)
    }
    public func registerPush(token: String, sandbox: Bool, timeZone: String) async throws {
        try await write("POST", "/api/notifications/apns", ["token": .string(token), "env": .string(sandbox ? "sandbox" : "production"),
                                                             "tz": .string(timeZone), "lang": .string(Self.language)])
    }
    public func aiSettings() async throws -> AISettings { try await get("/api/me/ai", AISettings.self, key: "ai") }
    public func saveAI(provider: String, model: String, key: String?) async throws -> AISettings {
        var body: Body = ["provider": .string(provider), "model": .string(model)]
        if let key, !key.isEmpty { body["key"] = .string(key) }
        return try await write("PUT", "/api/me/ai", body, as: AISettings.self)
    }
    public func aiModels(provider: String, key: String?) async throws -> [String] {
        var body: Body = ["provider": .string(provider)]
        if let key, !key.isEmpty { body["key"] = .string(key) }
        return try await write("POST", "/api/me/ai/models", body, as: Models.self).models
    }
    public func forgetAI() async throws -> AISettings { try await write("DELETE", "/api/me/ai", nil, as: AISettings.self) }

    struct Made: Decodable { var id: Int }
    public func plannerChat(messages: [ChatMessage], draft: PlanDraft?, brief: PlanBrief?, answer: PlanAnswer?, edit: String?) async throws -> PlanReply {
        let msgs = JSON.array(messages.suffix(30).map { .object(["role": .string($0.role), "content": .string($0.content)]) })
        // "brief" always goes, null on the first turn: that's how the server knows this app draws the brief and widgets.
        var body: Body = ["messages": msgs, "draft": draft?.json ?? .null, "brief": brief?.raw ?? .null, "caps": Self.caps]
        if let answer { body["answer"] = answer.json }
        if let edit { body["edit"] = .string(edit) }
        let data = try await raw(request("POST", "/api/planner", body: try Coders.encoder.encode(body)))
        var r = try Coders.decoder.decode(PlanReply.self, from: data)
        // The brief is the server's: read it again without the snake_case key conversion, so it goes back exactly as it came.
        struct Raw: Decodable { var brief: PlanBrief? }
        r.brief = (try? JSONDecoder().decode(Raw.self, from: data))?.brief
        return r
    }
    public func plannerStart(messages: [ChatMessage], draft: PlanDraft?, brief: PlanBrief?, answer: PlanAnswer?, edit: String?) async throws -> PlanJob {
        let msgs = JSON.array(messages.suffix(30).map { .object(["role": .string($0.role), "content": .string($0.content)]) })
        var body: Body = ["messages": msgs, "draft": draft?.json ?? .null, "brief": brief?.raw ?? .null, "async": true, "caps": Self.caps]
        if let answer { body["answer"] = answer.json }
        if let edit { body["edit"] = .string(edit) }
        let data = try await raw(request("POST", "/api/planner", body: try Coders.encoder.encode(body)))
        return Self.job(data)
    }

    /// What this app can draw beyond the basic widgets: the server only asks the must-see step (board 5) when it's here.
    static let caps: JSON = .array([.string("mustsee")])

    struct MustFound: Decodable { var places: [MustPlace] }
    public func explore(_ query: ExploreQuery) async throws -> [ExploreIdea] {
        let data = try await raw(request("POST", "/api/explore", body: try Coders.encoder.encode(query)))
        return try Coders.decoder.decode(ExploreReply.self, from: data).ideas
    }
    public func plannerMustSeeSearch(destination: String, query: String) async throws -> [MustPlace] {
        try await write("POST", "/api/planner/mustsee/search", ["destination": .string(destination), "q": .string(query)], as: MustFound.self).places
    }

    /// Asking for a job never marks the app offline: a poll that fails while the app goes to the background
    /// (or loses the connection for a moment) is simply asked again later.
    public func plannerJob(_ id: String) async throws -> PlanJob {
        let path = "/api/planner/jobs/" + (id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)
        let (data, res) = try await Self.send(request("GET", path), session: session)
        try Self.check(data, res)
        return Self.job(data)
    }

    /// A job's JSON; its reply's brief is read again without the snake_case conversion, so it goes back exactly as it came.
    static func job(_ data: Data) -> PlanJob {
        guard var j = try? Coders.decoder.decode(PlanJob.self, from: data) else { return PlanJob(job: "", status: "failed", error: Fmt.text("No answer from the server.")) }
        struct Raw: Decodable { struct R: Decodable { var brief: PlanBrief? }; var result: R?; var brief: PlanBrief? }
        let raw = try? JSONDecoder().decode(Raw.self, from: data)
        if j.result != nil { j.result?.brief = raw?.result?.brief }
        j.brief = raw?.brief
        j.need = PlanNeed.read(data, status: j.http ?? 0)
        return j
    }
    public func plannerCreate(draft: PlanDraft, requestId: String) async throws -> Int { try await write("POST", "/api/planner/create", ["draft": draft.json, "request_id": .string(requestId)], as: Made.self).id }

    struct CardsOn: Decodable { var on: Bool }
    struct CardBox: Decodable { var card: ProactiveCard }
    public func cards(trip: Int) async throws -> TripCards { try await get("/api/trips/\(trip)/cards", TripCards.self, key: "cards-\(trip)") }
    public func setCards(trip: Int, on: Bool) async throws -> Bool { try await write("PUT", "/api/trips/\(trip)/cards", ["on": .bool(on)], as: CardsOn.self).on }
    public func applyCard(trip: Int, card: String, stamp: String?) async throws -> ProactiveCard {
        try await write("POST", "/api/trips/\(trip)/cards/\(Self.segment(card))/apply", stamp.map { ["stamp": .string($0)] } ?? [:], as: CardBox.self).card
    }
    public func undoCard(trip: Int, card: String) async throws -> ProactiveCard {
        try await write("POST", "/api/trips/\(trip)/cards/\(Self.segment(card))/undo", [:], as: CardBox.self).card
    }
    public func dismissCard(trip: Int, card: String) async throws { try await write("POST", "/api/trips/\(trip)/cards/\(Self.segment(card))/dismiss", [:]) }
    public func proactiveSettings() async throws -> ProactivePrefs { try await get("/api/me/proactive", ProactivePrefs.self, key: "proactive") }
    public func saveProactive(_ prefs: ProactivePrefs) async throws -> ProactivePrefs {
        try await write("PUT", "/api/me/proactive", ["weather": .bool(prefs.weather), "gaps": .bool(prefs.gaps), "morning": .bool(prefs.morning), "closures": .bool(prefs.closures), "rest": .bool(prefs.rest),
                                                    "quiet_from": .number(Double(prefs.quietFrom)), "quiet_to": .number(Double(prefs.quietTo))], as: ProactivePrefs.self)
    }
    struct InboxBox: Decodable { var item: InboxItem }
    struct Unread: Decodable { var unread: Int }
    public func inbox() async throws -> InboxList { try await get("/api/inbox", InboxList.self, key: "inbox") }
    public func inboxItem(_ id: Int) async throws -> InboxItem { try await get("/api/inbox/\(id)", InboxBox.self, key: "inbox-\(id)").item }
    public func readInbox(_ id: Int) async throws -> Int { try await write("POST", "/api/inbox/\(id)/read", [:], as: Unread.self).unread }
    public func readAllInbox() async throws -> InboxList { try await write("POST", "/api/inbox/read-all", [:], as: InboxList.self) }
    public func deleteInbox(_ id: Int) async throws -> Int { try await write("DELETE", "/api/inbox/\(id)", nil, as: Unread.self).unread }
    /// A card id as one path segment.
    static func segment(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_."))) ?? s }

    public func file(_ path: String) async throws -> Data {
        let key = "file-" + path.replacingOccurrences(of: "/", with: "_")
        do {
            let data = try await raw(request("GET", path))
            cache.save(data, key: key)
            return data
        } catch is URLError {
            if let data = cache.load(key: key) { return data }
            throw APIError(status: -1, message: Fmt.text("You're offline, and this file isn't saved on the phone yet."))
        }
    }

    public func signOut() async {
        _ = try? await raw(request("DELETE", "/api/me/devices/current"))
        cache.clear()
    }

    // MARK: account

    public func exportAccount() async throws -> Data {
        var req = request("GET", "/api/me/export")
        req.timeoutInterval = 120
        return try await raw(req)
    }
    public func deleteAccount(password: String?) async throws -> DeleteAccountResult {
        let body: Body = password.map { ["password": .string($0)] } ?? ["confirm": "DELETE"]
        let result = try await write("DELETE", "/api/me", body, as: DeleteAccountResult.self)
        cache.clear()
        return result
    }
    public func forgotPassword(email: String) async throws { try await Self.forgotPassword(server: server, email: email, session: session) }
    public func sendVerifyEmail() async throws -> VerifySend {
        struct Sent: Decodable { var verified: Bool?; var retryAfter: Int? }
        let req = request("POST", "/api/me/verify-email", body: try Coders.encoder.encode(["lang": Self.language]))
        do {
            let (data, res) = try await Self.send(req, session: session)
            status.set(offline: false)
            let sent = try? Coders.decoder.decode(Sent.self, from: data)
            // 1 a minute and 5 a day: the server says how long until the next one may go.
            if res.statusCode == 429 {
                let header = res.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
                return .wait(seconds: max(1, sent?.retryAfter ?? header ?? 60))
            }
            try Self.check(data, res)
            return sent?.verified == true ? .verified : .sent
        } catch is URLError {
            status.set(offline: true)
            throw APIError.offline
        }
    }
    public func setLanguage(_ code: String) async throws {
        try await write("PATCH", "/api/me", ["lang": .string(code)])
    }

    public func searchDestinations(_ query: String) async throws -> [String] {
        struct Results: Decodable {
            struct Place: Decodable { var name: String }
            var places: [Place]
        }
        var url = URLComponents()
        url.path = "/api/places"
        url.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let path = url.string else { return [] }
        let response = try await write("GET", path, nil, as: Results.self)
        var seen = Set<String>()
        return response.places.map(\.name).filter { seen.insert($0.lowercased()).inserted }
    }

    public func placesInfo(destination: String, places: [PlaceQuery]) async throws -> PlacesInfo {
        let list = JSON.array(places.prefix(20).map { p in
            var o: [String: JSON] = ["name": .string(p.name), "area": .string(p.area)]
            if let lat = p.lat, let lng = p.lng { o["lat"] = .number(lat); o["lng"] = .number(lng) }
            return .object(o)
        })
        return try await write("POST", "/api/places/info", ["destination": .string(destination), "lang": .string(Self.language), "places": list], as: PlacesInfo.self)
    }

    public func setAIConsent(_ on: Bool) async throws -> User {
        struct Box: Decodable { var user: User }
        // Every yes comes from AIConsentSheet, which shows the text of version 3 (what a social post and Explore flights send).
        return try await write(on ? "POST" : "DELETE", "/api/me/ai-consent", on ? ["version": .number(3)] : nil, as: Box.self).user
    }
    public func resetPassword(token: String, password: String, deviceName: String) async throws -> PairResult {
        try await Self.resetPassword(server: server, token: token, password: password, deviceName: deviceName, session: session)
    }

    // MARK: profile (src/profile.mjs)

    public func profile() async throws -> ProfileInfo { try await get("/api/me/profile", ProfileInfo.self, key: "profile") }
    public func saveProfile(_ body: Body) async throws -> ProfileInfo { try await write("PATCH", "/api/me/profile", body, as: ProfileInfo.self) }
    public func uploadPicture(jpeg: Data) async throws -> ProfileInfo {
        try Coders.decoder.decode(ProfileInfo.self, from: try await raw(request("PUT", "/api/me/picture", body: jpeg, contentType: "image/jpeg")))
    }
    public func pickAvatar(_ avatar: String, bg: String) async throws -> ProfileInfo {
        try await write("PUT", "/api/me/picture", ["kind": "avatar", "avatar": .string(avatar), "bg": .string(bg)], as: ProfileInfo.self)
    }
    public func useInitials() async throws -> ProfileInfo { try await write("DELETE", "/api/me/picture", nil, as: ProfileInfo.self) }
}

/// Whether the last request reached the server.
public final class NetworkStatus: @unchecked Sendable {
    private let lock = NSLock()
    private var _offline = false
    public var offline: Bool { lock.lock(); defer { lock.unlock() }; return _offline }
    func set(offline: Bool) { lock.lock(); _offline = offline; lock.unlock() }
}
