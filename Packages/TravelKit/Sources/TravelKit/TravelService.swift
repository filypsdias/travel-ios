import Foundation

public typealias Body = [String: JSON]

/// Everything the app asks of the server. `LiveService` talks to the real Travel server;
/// `DemoService` keeps a made-up trip in memory for the demo mode and UI tests.
public protocol TravelService: Sendable {
    var isDemo: Bool { get }
    func me() async throws -> Me
    func trips() async throws -> [TripSummary]
    func trip(_ id: Int) async throws -> TripFull
    func createTrip(_ body: Body) async throws -> Int
    func updateTrip(_ id: Int, _ body: Body) async throws
    func deleteTrip(_ id: Int) async throws

    func addItem(trip: Int, _ body: Body) async throws -> Item
    func updateItem(_ id: Int, _ body: Body) async throws -> Item
    func deleteItem(_ id: Int) async throws

    func budget(trip: Int) async throws -> BudgetData
    func addExpense(trip: Int, _ body: Body) async throws -> BudgetData
    func deleteExpense(_ id: Int) async throws -> BudgetData

    func addTask(trip: Int, _ body: Body) async throws -> [TripTask]
    func updateTask(_ id: Int, _ body: Body) async throws -> [TripTask]
    func deleteTask(_ id: Int) async throws -> [TripTask]

    func addShopping(trip: Int, _ body: Body) async throws -> [ShopItem]
    func updateShopping(_ id: Int, _ body: Body) async throws -> [ShopItem]
    func deleteShopping(_ id: Int) async throws -> [ShopItem]

    func addTraveller(trip: Int, name: String?, isSelf: Bool) async throws -> [Traveller]
    func renameTraveller(_ id: Int, name: String) async throws -> [Traveller]
    func removeTraveller(_ id: Int) async throws -> [Traveller]
    func addDocument(traveller: Int, _ body: Body) async throws -> [Traveller]
    func updateDocument(_ id: Int, _ body: Body) async throws -> [Traveller]
    func deleteDocument(_ id: Int) async throws -> [Traveller]
    func setDocumentFile(_ id: Int, data: Data, name: String, type: String) async throws -> [Traveller]
    func removeDocumentFile(_ id: Int) async throws -> [Traveller]

    func deletePass(_ id: Int) async throws -> [Pass]

    func addMember(trip: Int, email: String, role: Role) async throws -> String?
    func setRole(trip: Int, member: Int, role: Role) async throws -> [Member]
    func removeMember(trip: Int, member: Int) async throws

    func uploadPhoto(trip: Int, data: Data, name: String, takenAt: Date?) async throws -> Photo
    func putPhotoVariant(_ id: Int, variant: String, jpeg: Data) async throws
    func deletePhoto(_ id: Int) async throws

    func ask(trip: Int, messages: [ChatMessage]) async throws -> AskReply
    func aiSettings() async throws -> AISettings
    func saveAI(provider: String, model: String, key: String?) async throws -> AISettings
    func aiModels(provider: String, key: String?) async throws -> [String]
    func forgetAI() async throws -> AISettings

    /// The trip planner on New trip: one chat turn, with the draft so far. Nothing is saved.
    func plannerChat(messages: [ChatMessage], draft: PlanDraft?) async throws -> PlanReply
    /// Make the trip from the draft (places become ideas); returns its id.
    func plannerCreate(draft: PlanDraft) async throws -> Int

    /// A file behind sign-in: photo variants, document files, pass pictures (paths from the server).
    func file(_ path: String) async throws -> Data
    func signOut() async

    /// Everything the account holds, as the JSON file the server offers for download.
    func exportAccount() async throws -> Data
    /// Delete the account. Accounts made without a password send `nil` (the server then wants "confirm": "DELETE").
    /// Trips only you own go with their photos and documents; shared trips pass to another member.
    func deleteAccount(password: String?) async throws -> DeleteAccountResult
    /// Ask for a link to choose a new password. The server answers the same whether or not the email has an account.
    func forgotPassword(email: String) async throws
    /// Choose a new password with the token from the emailed link and sign this iPhone in.
    func resetPassword(token: String, password: String, deviceName: String) async throws -> PairResult
}

public struct APIError: LocalizedError, Sendable, Equatable {
    public var status: Int
    public var message: String
    public init(status: Int, message: String) { self.status = status; self.message = message }
    public var errorDescription: String? { message }
    public var isSignedOut: Bool { status == 401 }
    public static let offline = APIError(status: -1, message: "You're offline. This change needs a connection.")
}

public extension TravelService {
    /// Apply one Ask AI proposal through the normal endpoints.
    func apply(_ action: AIAction, trip: Int) async throws {
        switch action.type {
        case "add_plan": _ = try await addItem(trip: trip, action.plan?.object ?? [:])
        case "update_plan": if let id = action.id { _ = try await updateItem(id, action.changes?.object ?? [:]) }
        case "add_task": _ = try await addTask(trip: trip, action.task?.object ?? [:])
        case "add_shopping": _ = try await addShopping(trip: trip, action.item?.object ?? [:])
        default: throw APIError(status: 400, message: "This suggestion can't be applied.")
        }
    }
}

public enum Coders {
    nonisolated(unsafe) public static let decoder: JSONDecoder = { let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase; return d }()
    nonisolated(unsafe) public static let encoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; return e }()
}
