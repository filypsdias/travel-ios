import Foundation
import Observation

/// The server's switch for reading social posts, as `me()` last answered: kept on the phone, so the entry is there offline too.
/// Off until a server says it's on.
public enum SocialImportSwitch {
    static let key = "sharedPosts"
    public static var on: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// What the in-app import field accepts: one public post link from Instagram, TikTok or X. The server reads the link again.
public enum PostLink {
    private static let posts: [(host: String, path: String)] = [
        (#"^(www\.)?instagram\.com$"#, #"^/(([^/]+/)?(p|reel|reels|tv)/[A-Za-z0-9_-]+|share/([A-Za-z0-9_-]+/)?[A-Za-z0-9_-]+)/?$"#),
        (#"^((www|m)\.)?tiktok\.com$"#, #"^/(@[^/]*/(video|photo)/[0-9]+|t/[A-Za-z0-9_]+)/?$"#),
        (#"^(vm|vt)\.tiktok\.com$"#, #"^/[A-Za-z0-9_]+/?$"#),
        (#"^((www|mobile)\.)?(x|twitter)\.com$"#, #"^/(i/(web/)?|[A-Za-z0-9_]+/)status(es)?/[0-9]+(/(photo|video)/[0-9]+)?/?$"#),
    ]

    /// The link to read, or nil when the text isn't exactly one post's link.
    public static func check(_ text: String) -> String? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count <= 1000, s.range(of: #"^https?://\S+$"#, options: [.regularExpression, .caseInsensitive]) != nil,
              s.components(separatedBy: "://").count == 2,
              let c = URLComponents(string: s), c.user == nil, c.password == nil, c.port == nil, let host = c.host?.lowercased()
        else { return nil }
        let path = c.percentEncodedPath
        return posts.contains { host.range(of: $0.host, options: .regularExpression) != nil && path.range(of: $0.path, options: .regularExpression) != nil } ? s : nil
    }

    /// The link without what the app it was shared from adds to it (who shared it, from where).
    public static func plain(_ link: String) -> String { String(link.prefix { $0 != "?" && $0 != "#" }) }
}

/// "Import from social media" inside a trip: paste a link, check the places, save them as ideas.
/// Nothing is saved before `save()`, and it never makes a trip. The screen (SocialImportView) only shows what's here.
@MainActor @Observable
public final class SocialImportFlow {
    public enum Step: Equatable, Sendable { case link, reading, review, problem(Problem), manual, saving, saved(PostSaved) }
    /// Why a read gave no places to choose from.
    public enum Problem: Equatable, Sendable { case unreadable, noPlaces, aiLimit, aiUnavailable, aiOff, featureOff, failed }
    /// What to say under the Save button.
    public enum SaveError: Equatable, Sendable { case unsure, chooseTrip, featureOff, other(String) }

    public private(set) var step: Step = .link
    /// The field's text. Changing it forgets what was read.
    public var input = "" {
        didSet { if input != oldValue { reading = nil; picked = []; saveError = nil } }
    }
    public private(set) var reading: PostReading?
    public private(set) var picked: Set<UUID> = []
    public var name = ""
    /// Trips this person can edit.
    public private(set) var trips: [TripSummary] = []
    public private(set) var tripsLoaded = false
    /// The trip the import started from is the default, whatever the server suggests.
    public private(set) var tripId: Int?
    public private(set) var saveError: SaveError?
    /// The titles sent in the last save.
    public private(set) var sentTitles: [String] = []

    public let source: Int
    private let service: any TravelService
    /// Counts reads, so a cancelled or older one is ignored.
    private var turn = 0
    private var sent: (content: [String], key: String)?
    /// The step Save was pressed on, to go back to.
    private var from: Step = .review

    public static let maxPlaces = 12
    public nonisolated static let maxName = 200

    public init(service: any TravelService, trip: Int) {
        self.service = service
        source = trip
        tripId = trip
    }

    public var link: String? { PostLink.check(input) }
    public var trip: TripSummary? { trips.first { $0.id == tripId } }
    /// The country of a place the chosen trip doesn't go to.
    public func otherCountry(_ p: PostPlace) -> String? { p.otherCountry(than: reading?.trips.first { $0.id == tripId }) }
    /// The places the post names; the post itself, offered when none is known, isn't one.
    public var places: [PostPlace] { Array((reading?.places ?? []).filter { $0.kind != .note }.prefix(Self.maxPlaces)) }
    private var chosen: [PostPlace] {
        if isManual {
            let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? [] : [PostPlace(title: String(t.prefix(Self.maxName)))]
        }
        return places.filter { picked.contains($0.id) }
    }
    /// Typing a place by hand, with or without a failed read behind it.
    private var isManual: Bool {
        switch step == .saving ? from : step {
        case .manual: true
        case .problem(let p): p != .featureOff
        default: false
        }
    }
    public var count: Int { chosen.count }
    public var canSave: Bool { step != .saving && saveError != .featureOff && link != nil && trip != nil && !chosen.isEmpty }

    public func loadTrips() async {
        guard let all = try? await service.trips() else { return }
        trips = all.filter { $0.role != .viewer }
        tripsLoaded = true
        if trip == nil { tripId = nil }
    }

    public func choose(trip id: Int) {
        tripId = id
        if saveError == .chooseTrip { saveError = nil }
    }

    public func read() async {
        guard let link, step != .reading else { return }
        // Unchanged since the last read: show it again, with the same ticks.
        if reading != nil { show(); return }
        turn += 1
        let mine = turn
        step = .reading
        saveError = nil
        do {
            let r = try await service.readPost(url: link, text: nil, note: nil, useAI: true)
            guard mine == turn else { return }
            reading = r
            picked = Set(places.map(\.id))
            show()
        } catch {
            guard mine == turn else { return }
            let e = error as? APIError
            step = .problem(e?.needsAIConsent == true ? .aiOff : e?.reason == "feature_off" ? .featureOff : .failed)
        }
    }

    private func show() {
        guard let reading else { return }
        switch reading.status {
        case .ok: step = places.isEmpty ? .problem(.noPlaces) : .review
        case .unreadable: step = .problem(.unreadable)
        case .noPlaces: step = .problem(.noPlaces)
        case .aiLimit: step = .problem(.aiLimit)
        case .aiUnavailable: step = .problem(.aiUnavailable)
        }
    }

    /// After a read that failed for a passing reason.
    public func readAgain() async {
        reading = nil
        step = .link
        await read()
    }

    public func enterByHand() {
        guard link != nil else { return }
        saveError = nil
        step = .manual
    }

    /// To the link field; what was read stays while the link does.
    public func back() {
        guard step != .saving else { return }
        turn += 1
        saveError = nil
        step = .link
    }

    public func toggle(_ p: PostPlace) { if picked.contains(p.id) { picked.remove(p.id) } else { picked.insert(p.id) } }

    public func save() async {
        guard canSave, let link, let id = tripId else { return }
        let chosen = chosen
        from = step
        step = .saving
        saveError = nil
        sentTitles = chosen.map(\.title)
        do {
            let url = reading?.post.url ?? link
            step = .saved(try await service.savePost(url: url, places: chosen, to: .trip(id), key: key([String(id), url] + sentTitles)))
        } catch let e as APIError where e.reason == "feature_off" {
            step = from
            saveError = .featureOff
        } catch let e as APIError where e.status == 403 || e.status == 404 {
            tripId = nil
            await loadTrips()
            step = from
            saveError = .chooseTrip
        } catch let e as APIError where (400..<500).contains(e.status) {
            step = from
            saveError = .other(e.message)
        } catch {
            step = from
            saveError = .unsure
        }
    }

    public func another() {
        name = ""
        input = ""
        sentTitles = []
        step = .link
    }

    /// The same choice sent again after a lost answer has the same key, so the server doesn't add it twice.
    private func key(_ content: [String]) -> String {
        if let sent, sent.content == content { return sent.key }
        let k = UUID().uuidString
        sent = (content, k)
        return k
    }
}
