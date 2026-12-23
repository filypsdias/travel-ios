import Foundation
import Observation

/// Sharing a post to Tripola, step by step: read it, let the person check the places and the trip, then save.
/// Nothing is saved before `save()`. The screen (SharePostView) only shows what's here.
@MainActor @Observable
public final class SharePostFlow {
    public enum Phase: Equatable, Sendable {
        case reading, signedOut, noLink
        /// Sharing posts is switched off on the server.
        case notAvailable
        /// The app lock is on: Face ID first, because this shows the person's trips.
        case locked
        /// AI features aren't on yet: ask, as everywhere else in the app.
        case consent
        case choose, saving
        case done(PostSaved)
        case failed(String)
    }

    /// What the link becomes: ideas for the trip, or one thing on its shopping list.
    public enum Purpose: Hashable, Sendable { case places, shopping }

    public private(set) var phase: Phase = .reading
    public private(set) var post: SharedPost?
    public private(set) var status: PostReading.Status = .ok
    public private(set) var places: [PostPlace] = []
    public private(set) var picked: Set<UUID> = []
    /// The post itself, offered while no place is known. The first real place takes its row.
    private var placeholder: UUID?
    public private(set) var trips: [PostTrip] = []
    /// The trip the server suggests; nil when none fits.
    public private(set) var suggested: Int?
    /// The trip picked; nil is a new trip.
    public private(set) var tripId: Int?
    public var newTitle = ""
    public var newDestinations = ""
    /// Reading again with what the person typed.
    public private(set) var lookingUp = false
    public var error: String?

    public private(set) var purpose: Purpose = .places
    /// The thing to buy, as the shop's page says, for the person to correct.
    public var buyTitle = ""
    public var buyPrice = ""
    public var buyCurrency = Fmt.currency
    public var buyQuantity = 1
    public private(set) var store = ""

    let service: (any TravelService)?
    let link: String?
    let text: String?
    let unlock: (@Sendable () async -> Bool)?
    private var unlocked = false
    private var useAI = true
    /// The person chose the trip: a second reading leaves it alone.
    private var tripChosen = false
    private var note: String?
    private var sent: (content: [String], key: String)?
    /// The new trip already made for a thing to buy, when adding the thing itself failed.
    private var made: (title: String, destinations: String, id: Int)?
    /// The last try to add the thing had no answer: it may be on the list.
    private var unsure = false

    /// The most places one post can add (the server's limit too).
    public static let maxPlaces = 12

    /// `service` is nil when nobody is signed in; `unlock` is there when the app lock is on.
    public init(service: (any TravelService)?, shared: [String?], unlock: (@Sendable () async -> Bool)? = nil) {
        self.service = service
        let found = SharedPost.link(in: shared)
        link = found
        text = shared.compactMap { $0 }.first { $0 != found && !$0.isEmpty }
        self.unlock = unlock
    }

    public func start() async {
        guard service != nil else { phase = .signedOut; return }
        guard link != nil else { phase = .noLink; return }
        if let unlock, !unlocked {
            phase = .locked
            guard await unlock() else { return }
            unlocked = true
        }
        await read()
    }

    private func read() async {
        guard let service, let link else { return }
        // Reading again keeps the screen; the first time there's nothing to show yet.
        if post == nil { phase = .reading } else { phase = .choose; lookingUp = true }
        error = nil
        defer { lookingUp = false }
        do {
            show(try await service.readPost(url: link, text: text, note: note, useAI: useAI))
        } catch let e as APIError where e.needsAIConsent {
            phase = .consent
        } catch let e as APIError where e.isSignedOut {
            phase = .signedOut
        } catch let e as APIError where e.reason == "no_link" {
            phase = .noLink
        } catch let e as APIError where e.reason == "feature_off" {
            phase = .notAvailable
        } catch {
            if post == nil { phase = .failed(error.localizedDescription) } else { self.error = error.localizedDescription }
        }
    }

    private func show(_ r: PostReading) {
        let first = post == nil
        post = r.post
        status = r.status
        // What was typed or found before stays; new places come after, ticked.
        let known = Set(places.map { $0.title.lowercased() })
        let new = r.places.filter { !known.contains($0.title.lowercased()) }.prefix(Self.maxPlaces - places.count)
        places += new
        picked.formUnion(new.map(\.id))
        if status != .ok, places.count == 1, places[0].kind == .note { placeholder = places[0].id } else if places.count > 1 { dropPlaceholder() }
        trips = r.trips
        suggested = r.tripId
        if first, let p = r.product {
            buyTitle = p.title ?? ""
            buyPrice = Amount.input(p.price)
            if let c = p.currency, Currencies.codes.contains(c) { buyCurrency = c }
            store = p.store ?? ""
            // A tour or a hotel can be sold like a product too: then the places it names come first.
            if noPlaceYet { purpose = .shopping }
        }
        suggestTrip()
        if newTitle.isEmpty { newTitle = r.newTrip?.title ?? "" }
        if newDestinations.isEmpty { newDestinations = r.newTrip?.destinations ?? "" }
        phase = .choose
    }

    private func dropPlaceholder() {
        guard let id = placeholder else { return }
        places.removeAll { $0.id == id }
        picked.remove(id)
        placeholder = nil
    }

    // MARK: Something to buy

    /// Any web page may be a shop's, also one that refuses to be read. A social post isn't.
    public var canBuy: Bool { post?.network == "web" }

    public func choose(_ p: Purpose) { purpose = p; suggestTrip() }

    /// Until the person picks one: the trip that goes there, and for a thing to buy otherwise the next trip.
    private func suggestTrip() {
        guard !tripChosen else { return }
        tripId = suggested ?? (purpose == .shopping ? trips.first { $0.past != true }?.id : nil)
    }

    public var badPrice: Bool { !buyPrice.trimmingCharacters(in: .whitespaces).isEmpty && Amount.parse(buyPrice) == nil }
    private var thing: String { buyTitle.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func buy(_ service: any TravelService, _ post: SharedPost) async throws -> PostSaved {
        let id: Int, name: String
        if let tripId {
            id = tripId
            name = trip?.title ?? ""
        } else {
            let places = newDestinations.trimmingCharacters(in: .whitespacesAndNewlines)
            name = title
            if let made, made.title == title, made.destinations == places { id = made.id } else {
                id = try await service.createTrip(["title": .string(title), "destinations": .text(places)])
                made = (title, places, id)
            }
        }
        let saved = PostSaved(tripId: id, title: name, created: tripId == nil, added: 1, already: 0)
        // The answer to the last try got lost: don't add it twice.
        if unsure, let list = try await service.trip(id).shopping, list.contains(where: { $0.title == thing && !$0.bought }) { return saved }
        unsure = false
        do {
            _ = try await service.addShopping(trip: id, ["title": .string(thing), "store": .text(store), "url": .string(post.url), "price": .num(Amount.parse(buyPrice)),
                                                         "currency": .string(buyCurrency), "qty": .number(Double(buyQuantity))])
        } catch {
            unsure = true
            throw error
        }
        return saved
    }

    // MARK: AI consent

    public func agreeToAI() async {
        guard let service else { return }
        phase = .reading
        do {
            _ = try await service.setAIConsent(true)
            await read()
        } catch { phase = .failed(error.localizedDescription) }
    }

    /// "Not now": the person types the place, and nothing goes to the AI.
    public func skipAI() async { useAI = false; await read() }

    // MARK: Choosing

    /// No place is known: there's nothing, or only the post itself.
    public var noPlaceYet: Bool { places.allSatisfy { $0.id == placeholder } }
    /// Nothing found, and the AI can still look up what the person types.
    public var asksWhatItIs: Bool { noPlaceYet && useAI && (status == .unreadable || status == .noPlaces) }
    public var canAddPlace: Bool { places.count < Self.maxPlaces }

    /// A typed place: looked up (its name, area and trip) when the post itself gave nothing, otherwise added as typed.
    public func add(_ typed: String) async {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, canAddPlace, !lookingUp else { return }
        if asksWhatItIs {
            note = t
            await read()
            if !noPlaceYet || phase != .choose || error != nil { return }
        }
        guard !places.contains(where: { $0.title.lowercased() == t.lowercased() }) else { return }
        let p = PostPlace(title: String(t.prefix(200)))
        dropPlaceholder()
        places.append(p)
        picked.insert(p.id)
    }

    public func toggle(_ p: PostPlace) { if picked.contains(p.id) { picked.remove(p.id) } else { picked.insert(p.id) } }

    /// nil: a new trip.
    public func choose(trip id: Int?) { tripId = id; tripChosen = true }
    public var trip: PostTrip? { trips.first { $0.id == tripId } }

    var title: String { newTitle.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var canSave: Bool {
        phase == .choose && !lookingUp && (tripId != nil || !title.isEmpty) && (purpose == .shopping ? !thing.isEmpty && !badPrice : !picked.isEmpty)
    }

    // MARK: Saving

    public func save() async {
        guard canSave, let service, let post else { return }
        let chosen = places.filter { picked.contains($0.id) }
        let target: PostTarget = tripId.map { .trip($0) } ?? .new(title: title, destinations: newDestinations.trimmingCharacters(in: .whitespacesAndNewlines))
        phase = .saving
        error = nil
        do {
            if purpose == .shopping { phase = .done(try await buy(service, post)) }
            else { phase = .done(try await service.savePost(url: post.url, places: chosen, to: target, key: key(for: target, chosen))) }
        } catch let e as APIError where e.isSignedOut {
            phase = .signedOut
        } catch let e as APIError where e.reason == "feature_off" {
            phase = .notAvailable
        } catch {
            phase = .choose
            self.error = error.localizedDescription
        }
    }

    /// The same choice sent again after a lost answer has the same key, so the server doesn't add it twice.
    private func key(for target: PostTarget, _ chosen: [PostPlace]) -> String {
        let content = ["\(target)"] + chosen.map(\.title)
        if let sent, sent.content == content { return sent.key }
        let k = UUID().uuidString
        sent = (content, k)
        return k
    }
}
