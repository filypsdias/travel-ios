import Foundation

/// A place to open in a maps app: its coordinate, or its address when there is none.
public struct MapStop: Equatable, Sendable {
    public var name: String
    public var lat: Double?
    public var lng: Double?
    public var address: String?

    public init(name: String, lat: Double? = nil, lng: Double? = nil, address: String? = nil) {
        self.name = name; self.lat = lat; self.lng = lng; self.address = address
    }

    /// What a maps link looks for: "lat,lng", or the address.
    public var query: String? {
        if let lat, let lng { return "\(lat),\(lng)" }
        if let a = address?.trimmingCharacters(in: .whitespaces), !a.isEmpty { return a }
        return nil
    }
}

/// Links that open directions (from where you are, by car) or a single place in Apple Maps or Google Maps.
public enum MapLinks {
    /// Apple Maps takes one destination by link; with coordinates the app opens all the stops through MapKit instead.
    public static func appleDirections(_ stop: MapStop) -> URL? {
        guard let to = stop.query else { return nil }
        var c = URLComponents(string: "https://maps.apple.com/")
        c?.queryItems = [URLQueryItem(name: "daddr", value: to), URLQueryItem(name: "dirflg", value: "d")]
        return c?.url
    }

    public static func applePlace(_ stop: MapStop) -> URL? {
        var c = URLComponents(string: "https://maps.apple.com/")
        var q = [URLQueryItem(name: "q", value: stop.name)]
        if let lat = stop.lat, let lng = stop.lng { q.append(URLQueryItem(name: "ll", value: "\(lat),\(lng)")) }
        else if let a = stop.address, !a.isEmpty { q.append(URLQueryItem(name: "address", value: a)) }
        c?.queryItems = q
        return c?.url
    }

    /// Google's Maps URLs: the last stop is the destination and the others are waypoints, in order.
    public static func googleDirections(_ stops: [MapStop]) -> URL? {
        let qs = stops.compactMap(\.query)
        guard let to = qs.last else { return nil }
        var c = URLComponents(string: "https://www.google.com/maps/dir/")
        var q = [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "destination", value: to),
                 URLQueryItem(name: "travelmode", value: "driving")]
        if qs.count > 1 { q.append(URLQueryItem(name: "waypoints", value: qs.dropLast().joined(separator: "|"))) }
        c?.queryItems = q
        return c?.url
    }

    /// Searches by name and address so Google shows the place's own card, falling back to the coordinate.
    public static func googlePlace(_ stop: MapStop) -> URL? {
        let text = [stop.name, stop.address ?? ""].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ", ")
        guard let query = text.isEmpty ? stop.query : text else { return nil }
        var c = URLComponents(string: "https://www.google.com/maps/search/")
        c?.queryItems = [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "query", value: query)]
        return c?.url
    }

    /// The same link for the Google Maps app's comgooglemapsurl scheme, used when the app is installed.
    public static func googleApp(_ url: URL) -> URL? {
        guard url.scheme == "https" else { return nil }
        return URL(string: "comgooglemapsurl://" + url.absoluteString.dropFirst("https://".count))
    }
}
