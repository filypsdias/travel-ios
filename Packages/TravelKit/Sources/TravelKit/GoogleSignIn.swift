import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Sign in with Google without Google's SDK: the app opens Google's sign-in page in the system's web sign-in sheet,
/// Google sends the sheet back to the reversed client ID with a one-time code, and the app trades that code (with its
/// PKCE verifier; an iPhone client has no secret) for Google's ID token, which the server checks. Only openid, email
/// and profile are asked for. The hashing (PKCE challenge, nonce) happens in the app, where CryptoKit is.
public struct GoogleSignIn: Sendable, Equatable {
    /// The "Tripola iOS" OAuth client in the Tripola Google Cloud project (bundle com.filypsdias.tripola).
    public static let tripolaClientID = "704512523269-n9gljil5gcmg70bigvktlgne7o2bt10e.apps.googleusercontent.com"
    public static let authURL = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
    public static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!

    public let clientID: String
    public init(clientID: String = Self.tripolaClientID) { self.clientID = clientID }

    /// The reversed client ID (com.googleusercontent.apps.…): the URL scheme Google sends the sheet back to.
    public var callbackScheme: String { clientID.split(separator: ".").reversed().joined(separator: ".") }
    public var redirectURI: String { "\(callbackScheme):/oauth2redirect" }

    /// Google's sign-in page. `codeChallenge` is the base64url SHA-256 of the PKCE verifier; `hashedNonce` the hex
    /// SHA-256 of the raw nonce the server is later given (as with Sign in with Apple).
    public func authorizationURL(state: String, codeChallenge: String, hashedNonce: String) -> URL {
        var c = URLComponents(url: Self.authURL, resolvingAgainstBaseURL: false)!
        c.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: "openid email profile"),
            .init(name: "state", value: state),
            .init(name: "nonce", value: hashedNonce),
            .init(name: "code_challenge", value: codeChallenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "prompt", value: "select_account"),
        ]
        return c.url!
    }

    /// What Google's answer said.
    public enum Callback: Equatable, Sendable {
        case code(String)
        /// The person closed the page or said no: not an error to show.
        case cancelled
        case failed
    }

    /// Reads the URL Google sent the sheet back to; it only counts with our scheme and the state we sent.
    public func callback(_ url: URL, state: String) -> Callback {
        guard url.scheme?.lowercased() == callbackScheme.lowercased(),
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return .failed }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let error = value("error") { return error == "access_denied" ? .cancelled : .failed }
        guard value("state") == state, let code = value("code"), !code.isEmpty else { return .failed }
        return .code(code)
    }

    /// The request that trades the code for Google's tokens (form-encoded, no secret: an iPhone client has none).
    public func tokenRequest(code: String, verifier: String) -> URLRequest {
        var req = URLRequest(url: Self.tokenURL)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let fields = [("client_id", clientID), ("code", code), ("code_verifier", verifier), ("redirect_uri", redirectURI), ("grant_type", "authorization_code")]
        req.httpBody = Data(fields.map { "\($0)=\(Self.formEncode($1))" }.joined(separator: "&").utf8)
        return req
    }

    /// Trade the code for Google's ID token. The access token Google also returns is dropped.
    public func idToken(code: String, verifier: String, session: URLSession = .shared) async throws -> String {
        let (data, response) = try await session.data(for: tokenRequest(code: code, verifier: verifier))
        guard (response as? HTTPURLResponse)?.statusCode == 200, let token = Self.idToken(in: data) else { throw GoogleSignInError.noToken }
        return token
    }

    static func idToken(in data: Data) -> String? {
        struct Reply: Decodable { var id_token: String? }
        return (try? JSONDecoder().decode(Reply.self, from: data))?.id_token.flatMap { $0.isEmpty ? nil : $0 }
    }

    static func formEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}

public enum GoogleSignInError: Error, Equatable { case noToken }

extension LiveService {
    /// Sign in (or make an account) with the ID token Google gave the app. `nonce` is the raw value; Google got its
    /// SHA-256, and the server checks the token carries it.
    public static func signInWithGoogle(server: URL, idToken: String, nonce: String, deviceName: String, lang: String? = nil,
                                        session: URLSession = .shared) async throws -> PairResult {
        try await auth(server, "auth/google", ["id_token": .string(idToken), "nonce": .string(nonce), "device_name": .string(deviceName), "lang": .string(lang ?? language)], session: session)
    }
}
