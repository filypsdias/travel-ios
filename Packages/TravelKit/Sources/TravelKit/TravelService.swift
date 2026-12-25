import Foundation

public typealias Body = [String: JSON]

/// Everything the app asks of the server. `LiveService` talks to the real Travel server;
/// `DemoService` keeps a made-up trip in memory for the demo mode and UI tests.
public protocol TravelService: Sendable {
    var isDemo: Bool { get }
    func me() async throws -> Me
    func trips() async throws -> [TripSummary]
    /// The person's plans and what's for sale (Billing.swift).
    func billing() async throws -> Billing
    /// Puts an unused Trip Pass on a trip.
    /// What buying a plan means for this person before they pay. Nil from a server that can't say yet.
    func billingQuote(product: String, trip: Int?) async throws -> PlanQuote?
    func usePass(_ purchase: Int, trip: Int) async throws -> Billing
    func appleIntent(product: String, trip: Int?, environment: String) async throws -> UUID
    func applePurchase(transaction: String, renewal: String?) async throws -> Billing
    func trip(_ id: Int) async throws -> TripFull
    /// The trip as the server has it now, never the copy saved on the phone.
    func freshTrip(_ id: Int) async throws -> TripFull
    func createTrip(_ body: Body) async throws -> Int
    /// A post shared from another app: what it's about and the trip it fits. Saves nothing; `useAI: false` skips the AI.
    func readPost(url: String, text: String?, note: String?, useAI: Bool) async throws -> PostReading
    /// Adds the confirmed places as ideas. The same `key` sent again returns the first result.
    func savePost(url: String, places: [PostPlace], to target: PostTarget, key: String) async throws -> PostSaved
    func updateTrip(_ id: Int, _ body: Body) async throws
    func deleteTrip(_ id: Int) async throws

    func addItem(trip: Int, _ body: Body) async throws -> Item
    func updateItem(_ id: Int, _ body: Body) async throws -> Item
    func deleteItem(_ id: Int) async throws

    func budget(trip: Int) async throws -> BudgetData
    /// Replaces the trip's limits, all of them: see `BudgetData.limits(total:)`. Owners and editors only.
    func setBudget(trip: Int, _ body: Body) async throws -> BudgetData
    func addExpense(trip: Int, _ body: Body) async throws -> BudgetData
    func deleteExpense(_ id: Int) async throws -> BudgetData
    func updateExpense(_ id: Int, _ body: Body) async throws -> BudgetData
    /// Writes down that one traveller paid another back; no money moves.
    func addSettlement(trip: Int, _ body: Body) async throws -> BudgetData
    func deleteSettlement(_ id: Int) async throws -> BudgetData
    /// My own Pix key, nil when there's none. Never kept on the phone.
    func pixKey() async throws -> PixKey?
    func savePixKey(_ key: PixKey) async throws -> PixKey?
    func deletePixKey() async throws
    /// How to pay one balance with Pix. Refused with "balance_changed" when it's no longer owed.
    func pixPay(trip: Int, from: Int, to: Int) async throws -> PixPay

    func addTask(trip: Int, _ body: Body) async throws -> [TripTask]
    func updateTask(_ id: Int, _ body: Body) async throws -> [TripTask]
    func deleteTask(_ id: Int) async throws -> [TripTask]
    /// AI-suggested to-dos and packing for the trip (owner and editors): pending rows with a why, replacing the
    /// earlier pending ones; dismissed suggestions never come back.
    func suggestTasks(trip: Int) async throws -> TaskSuggestions

    /// Name, store and price from a shop's page. Saves nothing.
    func previewLink(_ url: String) async throws -> ShopLink
    func addShopping(trip: Int, _ body: Body) async throws -> [ShopItem]
    func updateShopping(_ id: Int, _ body: Body) async throws -> [ShopItem]
    func deleteShopping(_ id: Int) async throws -> [ShopItem]
    /// The suggestions somebody picked, on their lists together or not at all.
    func addPicks(trip: Int, _ items: [JSON]) async throws -> PicksAdded
    /// Takes that batch back, except what was ticked, bought or changed since.
    func undoPicks(trip: Int, _ added: [Picked]) async throws -> PicksUndone
    /// The forecast for the trip days it reaches, and what to pack for it. Needs no AI.
    func forecast(trip: Int) async throws -> TripForecast

    // AI Concierge (owner and editors change; everyone sees).
    /// A new goal; the server starts its search at once (status "working"). Poll `goal` until it's done.
    func addGoal(trip: Int, _ body: Body) async throws -> Goal
    func goal(_ id: Int) async throws -> Goal
    func updateGoal(_ id: Int, _ body: Body) async throws -> Goal
    func deleteGoal(_ id: Int) async throws -> GoalsLeft
    /// Search again; `widen` looks twice as far.
    func searchGoal(_ id: Int, widen: Bool) async throws -> Goal
    func setGoalPlace(goal: Int, place: Int, dismissed: Bool) async throws -> GoalChange
    /// Add to day: the place becomes an idea on that day, with its map position.
    func scheduleGoalPlace(goal: Int, place: Int, date: String?, time: String?) async throws -> GoalScheduled
    func addShopList(trip: Int, name: String) async throws -> [ShopList]
    func renameShopList(_ id: Int, name: String) async throws -> [ShopList]
    /// Its items go back to the general list.
    func deleteShopList(_ id: Int) async throws -> ShopListsChange

    func addTraveller(trip: Int, name: String?, isSelf: Bool) async throws -> [Traveller]
    func renameTraveller(_ id: Int, name: String) async throws -> [Traveller]
    func removeTraveller(_ id: Int) async throws -> [Traveller]
    func addDocument(traveller: Int, _ body: Body) async throws -> [Traveller]
    func updateDocument(_ id: Int, _ body: Body) async throws -> [Traveller]
    func deleteDocument(_ id: Int) async throws -> [Traveller]
    func setDocumentFile(_ id: Int, data: Data, name: String, type: String) async throws -> [Traveller]
    func removeDocumentFile(_ id: Int) async throws -> [Traveller]

    func deletePass(_ id: Int) async throws -> [Pass]

    // Sharing (owner only, except leaving, joining and answering invites).
    /// Invite an existing Travel account by email; they see it on their trips page. Returns the invites still waiting.
    func inviteMember(trip: Int, email: String, role: Role) async throws -> [SentInvite]
    func cancelInvite(trip: Int, invite: Int) async throws -> [SentInvite]
    func setRole(trip: Int, member: Int, role: Role) async throws -> [Member]
    /// Remove someone, or leave the trip when `member` is you.
    func removeMember(trip: Int, member: Int) async throws
    /// The trip's invite code, or nil when there is none (never made, expired or turned off).
    func shareCode(trip: Int) async throws -> ShareCode?
    /// A new code that works for 7 days, any number of times; the old one stops working.
    func newShareCode(trip: Int, role: Role) async throws -> ShareCode
    /// Change whether the current code joins as view only or can edit, keeping the same code.
    func setShareRole(trip: Int, role: Role) async throws -> ShareCode
    func revokeShareCode(trip: Int) async throws
    func pendingInvites() async throws -> [PendingInvite]
    func acceptInvite(_ id: Int) async throws -> JoinResult
    func declineInvite(_ id: Int) async throws -> [PendingInvite]
    /// What a code opens, before joining.
    func joinPreview(code: String) async throws -> JoinPreview
    func join(code: String) async throws -> JoinResult

    // Relatives who follow a trip without joining it (owner only), and the trips I follow.
    func guests(trip: Int) async throws -> GuestList
    /// Exactly what they would see. Nothing is saved or sent.
    func previewGuest(trip: Int, _ access: GuestAccess) async throws -> GuestView
    /// Saves it and emails the invitation.
    func addGuest(trip: Int, _ access: GuestAccess) async throws -> [Guest]
    func updateGuest(trip: Int, guest: Int, _ access: GuestAccess) async throws -> [Guest]
    func removeGuest(trip: Int, guest: Int) async throws -> [Guest]
    /// Trips shared with me, view only. Call it after `trips()`: they come in the same answer.
    func sharedTrips() async -> [SharedTrip]
    func sharedTrip(_ id: Int) async throws -> GuestView
    func leaveSharedTrip(_ id: Int) async throws

    // Trip photo (owner only). Using one of the trip's own photos is `updateTrip` with "cover_photo_id".
    /// Landscape photos for the cover: of the trip's place and sights, or of `query` when the owner typed something.
    func headerOptions(trip: Int, query: String) async throws -> HeaderOptions
    /// Put this Wikimedia Commons file ("File:…") on the trip; the server downloads and keeps it.
    func setHeader(trip: Int, file: String) async throws
    /// Go back to the photo picked automatically from the trip's name.
    func autoHeader(trip: Int) async throws

    func uploadPhoto(trip: Int, data: Data, name: String, takenAt: Date?) async throws -> Photo
    func putPhotoVariant(_ id: Int, variant: String, jpeg: Data) async throws
    func deletePhoto(_ id: Int) async throws

    func ask(trip: Int, messages: [ChatMessage]) async throws -> AskReply
    func aiSettings() async throws -> AISettings
    func saveAI(provider: String, model: String, key: String?) async throws -> AISettings
    func aiModels(provider: String, key: String?) async throws -> [String]
    func forgetAI() async throws -> AISettings

    /// The trip planner on New trip: one chat turn, with the draft so far. Nothing is saved.
    /// `brief` goes back exactly as the server sent it; `answer` is a widget tap's value for the last message;
    /// `edit` re-opens a topic of the brief (a tap on its chip).
    func plannerChat(messages: [ChatMessage], draft: PlanDraft?, brief: PlanBrief?, answer: PlanAnswer?, edit: String?) async throws -> PlanReply
    /// Make the trip from the draft (places become ideas); returns its id.
    /// `requestId` stays the same across retries of one draft, so the server makes the trip only once.
    /// Destination ideas from an origin (travel#242). No fares are searched.
    func explore(_ query: ExploreQuery) async throws -> [ExploreIdea]
    func plannerCreate(draft: PlanDraft, requestId: String) async throws -> Int
    /// The same turn as a job on the server (travel #120): returns at once, still running or already done.
    /// Drafting keeps going if the app leaves or loses its connection; `plannerJob` picks it up again.
    func plannerStart(messages: [ChatMessage], draft: PlanDraft?, brief: PlanBrief?, answer: PlanAnswer?, edit: String?) async throws -> PlanJob
    /// A job started with `plannerStart`. 404 when the server no longer has it (restarted, or over an hour old).
    func plannerJob(_ id: String) async throws -> PlanJob
    /// W12a's search box: real places in the destination, checked on Wikipedia (up to 6).
    func plannerMustSeeSearch(destination: String, query: String) async throws -> [MustPlace]

    /// The end-of-trip review, saved once on the server (status "none" until it's made).
    func review(trip: Int) async throws -> TripReview
    /// Make the review, or remake it (editors only, once the trip has ended; a few times at most).
    /// The trip's notes and the children's moments go to the AI only when asked for here.
    func makeReview(trip: Int, notes: Bool, family: Bool) async throws -> TripReview
    /// Where a review photo's small picture lives (demo trips point at bundled pictures).
    func reviewPhoto(_ id: Int) -> String

    /// A file behind sign-in: photo variants, document files, pass pictures (paths from the server).
    func file(_ path: String) async throws -> Data

    // The trip wardrobe (Wardrobe.swift): private to the person signed in.
    func wardrobe(trip: Int) async throws -> Wardrobe
    /// `image` is a JPEG data URL; `use_ai` lets the AI look at it once.
    func addClothes(trip: Int, _ body: Body) async throws -> WardrobeItem
    func updateClothes(_ id: Int, _ body: Body) async throws -> WardrobeItem
    func removeClothes(_ id: Int) async throws
    /// Every piece, photo and outfit, from every trip.
    func clearWardrobe() async throws
    func readClothes(_ id: Int) async throws -> WardrobeItem
    /// A photo of a piece, never saved on the phone.
    func clothesPhoto(_ path: String) async throws -> Data
    func planOutfits(trip: Int, _ body: Body) async throws -> OutfitPlan
    func anotherOutfit(trip: Int, plan: Int, date: String) async throws -> OutfitPlan
    /// `items` are positions in the plan's `pack`.
    func packOutfits(trip: Int, plan: Int, items: [Int]) async throws -> OutfitPacked
    func unpackOutfits(trip: Int, plan: Int) async throws -> OutfitPacked

    // Price Watch (PriceWatch.swift): the person's own, not a trip's.
    func priceWatches() async throws -> PriceWatches
    /// One route with its price history.
    func priceWatch(_ id: Int) async throws -> PriceWatch
    /// Beyond the limit of active routes it comes back as a draft.
    func addPriceWatch(_ body: Body) async throws -> PriceWatch
    func savePriceWatch(_ id: Int, _ body: Body) async throws -> PriceWatch
    func stopPriceWatch(_ id: Int) async throws -> PriceWatch
    func startPriceWatch(_ id: Int) async throws -> PriceWatch
    /// No alerts for 24 hours.
    func mutePriceWatch(_ id: Int, on: Bool) async throws -> PriceWatch
    func deletePriceWatch(_ id: Int) async throws
    /// 0–17, or nil for an adult.
    func setTravellerAge(_ id: Int, age: Int?) async throws -> [Traveller]

    // Rest times and family places (Family.swift).
    /// One rest per traveller and one for everyone: traveller_id (null = everyone), from, to, protect.
    func setRest(trip: Int, _ body: Body) async throws -> FamilyTimes
    func removeRest(trip: Int, id: Int) async throws -> FamilyTimes
    /// New times somebody approved. Returns the moves that undo them. Bookings are refused.
    func movePlans(trip: Int, _ moves: [PlanMove]) async throws -> [PlanMove]
    /// Near the stay, or near a plan of the trip.
    func familyPlaces(trip: Int, kind: FamilyKind, needs: [PlaceNeed], date: String?, near: Int?) async throws -> FamilyPlaces
    /// Added to a day as an idea.
    /// A stop near a plan: by kind and name, open at the free time, further out.
    func findPlaces(trip: Int, _ search: PlaceSearch) async throws -> FamilyPlaces
    func addFamilyPlace(trip: Int, _ body: Body) async throws -> Item

    // Plan a similar trip once one has ended (PlanAgain.swift).
    /// What the old trip offers: how many people, what they liked, the pace and the budget. Nothing is copied yet.
    func again(trip: Int) async throws -> AgainChoices
    /// Makes the separate new trip and returns it. The old one doesn't change and nobody is told.
    func planAgain(trip: Int, _ draft: AgainDraft) async throws -> Trip

    // Packing for a child (Packing.swift).
    /// The quantities to look over, with what's on the list already. Nothing is added.
    func previewPacking(trip: Int, _ details: PackingDetails) async throws -> PackingPreview
    func addPacking(trip: Int, _ details: PackingDetails, items: [PackingPick]) async throws -> PackingAdded
    /// Takes the additions back, except what somebody packed or edited since.
    func undoPacking(trip: Int, _ undo: PackingUndo) async throws -> PackingUndone
    /// Whether a traveller shares the trip's costs.
    func setTravellerSplitOut(_ id: Int, _ out: Bool) async throws -> [Traveller]

    func signOut() async

    /// Flight alert choices (shared with the website) and the alerts for this phone to schedule and show.
    func notifySettings() async throws -> NotifySettings
    func saveNotify(_ prefs: NotifyPrefs) async throws -> NotifySettings
    func alertFeed() async throws -> AlertFeed
    /// When check-in opens for a flight and when to leave for it, for this person only (FlightReminders.swift).
    func flightReminders(item: Int) async throws -> FlightReminders
    func saveFlightReminders(item: Int, _ body: Body) async throws -> FlightReminders
    /// "I've already checked in": no more check-in reminders for this flight. It can be taken back.
    func flightCheckedIn(item: Int, _ done: Bool) async throws -> FlightReminders
    /// Today's spending against its target, open balances and this person's money alerts (MoneyAlerts.swift). Any member.
    func moneyAlerts(trip: Int) async throws -> MoneyAlerts
    func moneyRate(trip: Int) async throws -> MoneyRate
    /// This person's choices, for all their trips.
    func saveMoneyAlerts(_ body: Body) async throws -> MoneyAlerts.Prefs
    /// Plans on a day their place may be closed, and the trip's public holidays (Closures.swift). Any member.
    func closures(trip: Int) async throws -> Closures
    /// Moves a plan that isn't booked, or says why it can't be there. Editors only.
    func moveForClosure(trip: Int, _ move: ClosureMove, undo: Bool) async throws -> ClosureMoved
    /// Hides a warning for this person only, or shows it again.
    func hideClosure(trip: Int, _ w: ClosureWarning, _ on: Bool) async throws

    /// Trip notifications the server pushes (countdown, joins and invites, changes, travel day): this account's switches.
    func pushSettings() async throws -> PushSettings
    func savePush(_ prefs: PushPrefs) async throws -> PushSettings
    /// This iPhone's push token, with where it is (time zone) and the app's language, so pushes arrive at local times in it.
    /// `sandbox` for builds from Xcode; TestFlight and the App Store use Apple's production service.
    func registerPush(token: String, sandbox: Bool, timeZone: String) async throws

    /// The trip's suggestions, what matters first, without dismissed ones, and whether the person wants them for this trip.
    func cards(trip: Int) async throws -> TripCards
    /// Suggestions about this trip on or off, for this person only. Returns what was kept.
    func setCards(trip: Int, on: Bool) async throws -> Bool
    /// Apply a weather card's swap: outdoor plans to the trip's ideas, indoor ones in. Returns the card, now applied.
    /// With the card's `stamp`, a day that changed since moves nothing (409 "plans_changed").
    func applyCard(trip: Int, card: String, stamp: String?) async throws -> ProactiveCard
    /// Puts an applied swap back; what somebody changed since stays as they left it.
    func undoCard(trip: Int, card: String) async throws -> ProactiveCard
    func dismissCard(trip: Int, card: String) async throws
    /// Account → AI features: weather alerts, missing bookings, morning brief.
    func proactiveSettings() async throws -> ProactivePrefs
    func saveProactive(_ prefs: ProactivePrefs) async throws -> ProactivePrefs

    /// Notifications from the last 7 days, newest first, with the unread count.
    func inbox() async throws -> InboxList
    /// One notification (a tapped push); 404 once it expired or was deleted.
    func inboxItem(_ id: Int) async throws -> InboxItem
    /// Mark one read; returns the unread count left.
    func readInbox(_ id: Int) async throws -> Int
    func readAllInbox() async throws -> InboxList
    /// Delete one; returns the unread count left.
    func deleteInbox(_ id: Int) async throws -> Int

    /// Everything the account holds, as the JSON file the server offers for download.
    func exportAccount() async throws -> Data
    /// Delete the account. Accounts made without a password send `nil` (the server then wants "confirm": "DELETE").
    /// Trips only you own go with their photos and documents; shared trips pass to another member.
    func deleteAccount(password: String?) async throws -> DeleteAccountResult
    /// Ask for a link to choose a new password. The server answers the same whether or not the email has an account.
    func forgotPassword(email: String) async throws
    /// Choose a new password with the token from the emailed link and sign this iPhone in.
    func resetPassword(token: String, password: String, deviceName: String) async throws -> PairResult
    /// Send the "Confirm your email" link again (the server allows 1 a minute and 5 a day). Signing in never waits on it.
    func sendVerifyEmail() async throws -> VerifySend
    /// AI features on or off (consent): nothing goes to an AI provider until the person agrees.
    func setAIConsent(_ on: Bool) async throws -> User
    /// AI Concierge search (ConciergeSearch.swift): read a typed request, and search with a checked one.
    func conciergeParse(trip: Int, text: String) async throws -> ConciergeReading
    func conciergeSearch(trip: Int, request: ConciergeRequest) async throws -> ConciergeResult

    /// The profile screen: the account's fields and its travel numbers.
    func profile() async throws -> ProfileInfo
    /// Change some fields (name, home_city, home_airport, currency, birthday); null clears an optional one.
    func saveProfile(_ body: Body) async throws -> ProfileInfo
    /// A square JPEG (about 512 px) the app cropped; the server removes its metadata and keeps it in storage.
    func uploadPicture(jpeg: Data) async throws -> ProfileInfo
    /// One of the 18 avatars on one of the 8 colours.
    func pickAvatar(_ avatar: String, bg: String) async throws -> ProfileInfo
    /// Back to initials; a photo is deleted from storage.
    func useInitials() async throws -> ProfileInfo

    /// The language picked in the app ("" for Automatic), saved on the account for emails, notifications and AI replies.
    func setLanguage(_ code: String) async throws
    /// Photos, ratings and links for places (up to 20 at a time), in the same order; unknown fields are nil.
    func searchDestinations(_ query: String) async throws -> [String]
    /// Airports by city, name or code, and places with their region (Places.swift).
    func airports(_ query: String) async throws -> AirportSearch
    func places(_ query: String) async throws -> [PlaceHit]
    /// Explore flights with a destination: the Concierge's flight search, before there is a trip.
    func flightSearch(_ request: ConciergeRequest) async throws -> ConciergeResult
    func placesInfo(destination: String, places: [PlaceQuery]) async throws -> PlacesInfo
}

/// What asking for a new confirmation link did.
public enum VerifySend: Sendable, Equatable {
    case sent
    /// The address was confirmed already (on another device, say).
    case verified
    /// Too soon: the next link may go after this many seconds.
    case wait(seconds: Int)
}

public struct APIError: LocalizedError, Sendable, Equatable {
    public var status: Int
    public var message: String
    /// The server's short code for some refusals (for example "no_email"), so the app can say it in the phone's language.
    public var reason: String?
    /// Refused for want of a plan (402): what was refused and what would help.
    public var plan: PlanNeed?
    /// The field the server didn't accept, by its name there (Price Watch).
    public var field: String?
    /// What's really owed, when the balance changed since it was shown ("balance_changed").
    public var amount: Double?
    public init(status: Int, message: String, reason: String? = nil, plan: PlanNeed? = nil, field: String? = nil, amount: Double? = nil) { self.status = status; self.message = message; self.reason = reason; self.plan = plan; self.field = field; self.amount = amount }
    public var errorDescription: String? { message }
    public var isSignedOut: Bool { status == 401 }
    /// An AI feature was refused because the person hasn't turned on AI features yet.
    public var needsAIConsent: Bool { reason == "ai_consent_required" }
    public static let offline = APIError(status: -1, message: Fmt.text("You're offline. This change needs a connection."))
}

/// Asks the person before anything goes to an AI provider. The app sets `ask` (it shows the consent sheet);
/// when an AI feature answers ai_consent_required, LiveService asks, saves the yes and tries once more.
public final class AIConsentGate: @unchecked Sendable {
    public static let shared = AIConsentGate()
    private let lock = NSLock()
    private var _ask: (@Sendable () async -> Bool)?
    public var ask: (@Sendable () async -> Bool)? {
        get { lock.lock(); defer { lock.unlock() }; return _ask }
        set { lock.lock(); _ask = newValue; lock.unlock() }
    }
}

public extension TravelService {
    func reviewPhoto(_ id: Int) -> String { "/photos/\(id)/thumb" }

    /// Only `LiveService` saves copies.
    func freshTrip(_ id: Int) async throws -> TripFull { try await trip(id) }

    /// Test fakes don't read shops or posts.
    func previewLink(_ url: String) async throws -> ShopLink { throw APIError(status: 404, message: "Not found") }
    func readPost(url: String, text: String?, note: String?, useAI: Bool) async throws -> PostReading { throw APIError(status: 404, message: "Not found") }
    func savePost(url: String, places: [PostPlace], to target: PostTarget, key: String) async throws -> PostSaved { throw APIError(status: 404, message: "Not found") }

    /// Without jobs (the demo, test fakes): the turn runs right away and comes back done.
    func plannerStart(messages: [ChatMessage], draft: PlanDraft?, brief: PlanBrief?, answer: PlanAnswer?, edit: String?) async throws -> PlanJob {
        let r = try await plannerChat(messages: messages, draft: draft, brief: brief, answer: answer, edit: edit)
        return PlanJob(job: "local", status: "done", result: r)
    }
    func explore(_ query: ExploreQuery) async throws -> [ExploreIdea] { throw APIError(status: 404, message: "Not found") }
    func plannerJob(_ id: String) async throws -> PlanJob { throw APIError(status: 404, message: "Not found") }
    func plannerMustSeeSearch(destination: String, query: String) async throws -> [MustPlace] { [] }
    func setLanguage(_ code: String) async throws {}
    func conciergeParse(trip: Int, text: String) async throws -> ConciergeReading { throw APIError(status: 404, message: "Not found") }
    func conciergeSearch(trip: Int, request: ConciergeRequest) async throws -> ConciergeResult { throw APIError(status: 404, message: "Not found") }
    func searchDestinations(_ query: String) async throws -> [String] { [] }
    func airports(_ query: String) async throws -> AirportSearch { AirportSearch(airports: []) }
    func places(_ query: String) async throws -> [PlaceHit] { [] }
    func flightSearch(_ request: ConciergeRequest) async throws -> ConciergeResult { throw APIError(status: 404, message: "Not found") }
    func placesInfo(destination: String, places: [PlaceQuery]) async throws -> PlacesInfo { PlacesInfo(source: nil, places: []) }

    /// A plain chat turn, as before the trip brief.
    func plannerChat(messages: [ChatMessage], draft: PlanDraft?) async throws -> PlanReply {
        try await plannerChat(messages: messages, draft: draft, brief: nil, answer: nil, edit: nil)
    }

    /// Apply one Ask AI proposal through the normal endpoints. Returns the plan it added or changed.
    @discardableResult
    func apply(_ action: AIAction, trip: Int) async throws -> Item? {
        switch action.type {
        case "add_plan": return try await addItem(trip: trip, action.plan?.object ?? [:])
        case "update_plan": if let id = action.id { return try await updateItem(id, action.changes?.object ?? [:]) }
        case "add_task": _ = try await addTask(trip: trip, action.task?.object ?? [:])
        case "add_shopping": _ = try await addShopping(trip: trip, action.item?.object ?? [:])
        default: throw APIError(status: 400, message: Fmt.text("This suggestion can't be applied."))
        }
        return nil
    }
}

public enum Coders {
    nonisolated(unsafe) public static let decoder: JSONDecoder = { let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase; return d }()
    nonisolated(unsafe) public static let encoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; return e }()
}

public extension TravelService {
    func plannerCreate(draft: PlanDraft) async throws -> Int { try await plannerCreate(draft: draft, requestId: UUID().uuidString) }
}
