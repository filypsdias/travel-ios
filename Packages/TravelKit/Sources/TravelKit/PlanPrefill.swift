import Foundation

/// Fills a new plan's form from a social media post. What the person typed or picked always stays;
/// what an earlier place filled in makes room for the next one.
public struct PlanPrefill: Sendable {
    /// The form's fields a post can fill in.
    public struct Fields: Equatable, Sendable {
        public var kind: ItemKind
        public var status: ItemStatus
        public var title: String
        public var location: String
        public init(kind: ItemKind, status: ItemStatus, title: String = "", location: String = "") {
            self.kind = kind; self.status = status; self.title = title; self.location = location
        }
    }

    /// The type and status always have a value, so only a pick by hand tells a choice from a default.
    public var kindPicked = false
    public var statusPicked = false
    /// The form before the post, and what the post put in it.
    private var before: Fields?
    private var filled: Fields?

    public init() {}

    /// Type, title, status (an idea, like other places saved from posts) and where.
    public mutating func fill(_ form: Fields, with place: PostPlace) -> Fields {
        let clean = takeBack(form)
        var f = clean
        if !kindPicked { f.kind = place.kind }
        if !statusPicked { f.status = .idea }
        if f.title.isBlank { f.title = String(place.title.prefix(SocialImportFlow.maxName)) }
        if f.location.isBlank { f.location = place.location ?? "" }
        before = clean
        filled = f
        return f
    }

    /// Takes back what the post filled in, except what was changed since.
    public mutating func takeBack(_ form: Fields) -> Fields {
        guard let before, let filled else { return form }
        var f = form
        if !kindPicked, f.kind == filled.kind { f.kind = before.kind }
        if !statusPicked, f.status == filled.status { f.status = before.status }
        if f.title == filled.title { f.title = before.title }
        if f.location == filled.location { f.location = before.location }
        self.before = nil
        self.filled = nil
        return f
    }
}

private extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
