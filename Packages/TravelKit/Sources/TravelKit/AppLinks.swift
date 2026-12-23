import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A link from one of Tripola's emails that opened the app instead of Safari (universal links, listed in the
/// server's apple-app-site-association): "Confirm your email" (/verify?token=…) and "Choose a new password" (/reset?token=…).
public enum AppLink: Equatable, Sendable, Identifiable {
    case verify(token: String)
    case reset(token: String)

    /// The hosts the server sends these links from: the app's host (TRAVEL_APP_URL) and the public site.
    public static let hosts: Set<String> = ["console.tripola.app", "tripola.app"]

    public init?(url: URL) {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), Self.hosts.contains(host),
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let token = parts.queryItems?.first(where: { $0.name == "token" })?.value,
              !token.isEmpty, token.count <= 256 else { return nil }
        var path = parts.path.lowercased()
        while path.hasSuffix("/") { path.removeLast() }
        switch path {
        case "/verify": self = .verify(token: token)
        case "/reset": self = .reset(token: token)
        default: return nil
        }
    }

    /// The invite code in a "/j/CODE" link from one of those hosts, or nil.
    public static func joinCode(in url: URL) -> String? {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), hosts.contains(host) else { return nil }
        let parts = url.pathComponents
        guard parts.count == 3, parts[1].lowercased() == "j" else { return nil }
        let code = String(ShareCodes.clean(parts[2]).prefix(8))
        return ShareCodes.looksValid(code) ? code : nil
    }

    public var token: String {
        switch self { case .verify(let t), .reset(let t): t }
    }
    public var id: String { token }
}

/// What opening a "Confirm your email" link did.
public enum EmailConfirmation: Equatable, Sendable {
    case confirmed(email: String)
    /// The link was opened before and the address is confirmed: nothing to do.
    case alreadyConfirmed(email: String)
}

/// An email link the server refused: `reason` is "invalid", "expired" or "used".
public struct LinkError: LocalizedError, Sendable, Equatable {
    public var reason: String
    public var message: String
    public init(reason: String, message: String) { self.reason = reason; self.message = message }
    public var errorDescription: String? { message }
}

extension LiveService {
    /// Sign in (or make an account) with the identity token Sign in with Apple gave the app.
    /// `nonce` is the raw value; Apple got its SHA-256, and the server checks the token carries it.
    /// `name` only comes the first time someone uses Sign in with Apple for Tripola.
    public static func signInWithApple(server: URL, identityToken: String, authorizationCode: String?, nonce: String, name: String?,
                                       deviceName: String, lang: String? = nil, session: URLSession = .shared) async throws -> PairResult {
        var body: Body = ["identity_token": .string(identityToken), "nonce": .string(nonce), "device_name": .string(deviceName), "lang": .string(lang ?? language)]
        if let authorizationCode, !authorizationCode.isEmpty { body["authorization_code"] = .string(authorizationCode) }
        if let name = name?.trimmingCharacters(in: .whitespaces), !name.isEmpty { body["name"] = .string(name) }
        return try await auth(server, "auth/apple", body, session: session)
    }

    /// Confirm the address from a "Confirm your email" link. Works signed in or out, like the /verify page.
    public static func confirmEmail(server: URL, token: String, session: URLSession = .shared) async throws -> EmailConfirmation {
        struct Reply: Decodable { var email: String?; var already: Bool? }
        var req = URLRequest(url: server.appendingPathComponent("auth/verify"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "X-Trips-CSRF")
        req.httpBody = try Coders.encoder.encode(["token": token])
        let r = try Coders.decoder.decode(Reply.self, from: try await linkCall(req, session: session))
        return r.already == true ? .alreadyConfirmed(email: r.email ?? "") : .confirmed(email: r.email ?? "")
    }

    /// "Send a new link" for an expired or used confirmation link, signed in or not: the old link says which account.
    public static func resendConfirmation(server: URL, token: String, lang: String? = nil, session: URLSession = .shared) async throws {
        _ = try await post(server, "auth/verify-resend", ["token": .string(token), "lang": .string(lang ?? language)], session: session)
    }

    /// Check a "Choose a new password" link before asking for the password: the account's email, or a `LinkError`.
    public static func resetLinkEmail(server: URL, token: String, session: URLSession = .shared) async throws -> String {
        struct Reply: Decodable { var email: String }
        var parts = URLComponents(url: server.appendingPathComponent("auth/reset"), resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "token", value: token)]
        return try Coders.decoder.decode(Reply.self, from: try await linkCall(URLRequest(url: parts.url!), session: session)).email
    }

    /// Like `check`, but a refused link (400 with a reason) becomes a `LinkError` the screen can explain.
    static func linkCall(_ req: URLRequest, session: URLSession) async throws -> Data {
        struct Refused: Decodable { var error: String?; var reason: String? }
        let (data, res) = try await send(req, session: session)
        if res.statusCode == 400, let r = try? Coders.decoder.decode(Refused.self, from: data), let reason = r.reason {
            throw LinkError(reason: reason, message: r.error ?? "")
        }
        try check(data, res)
        return data
    }
}
