import Foundation

/// UI tests only (launch argument -mockAuth): answers the signed-out account calls without the network,
/// with the server's real replies, so screenshots don't depend on (or write to) the live server.
final class UITestServer: URLProtocol {
    static func install() { URLProtocol.registerClass(UITestServer.self) }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let path = request.url?.path else { return false }
        // -signupClosed: the server says new people can't make an account.
        if path.hasSuffix("auth/status") { return ProcessInfo.processInfo.arguments.contains("-signupClosed") }
        return ["auth/forgot", "auth/verify", "auth/reset"].contains { path.hasSuffix($0) }
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        // src/server.mjs, action "forgot": always 200 {"ok":true}, whether or not the account exists.
        // "verify" (an email link opened in the app): the confirmed address. GET "reset": the link's account.
        let path = request.url?.path ?? ""
        let body = path.hasSuffix("auth/status") ? #"{"signup":false}"#
            : path.hasSuffix("auth/verify") ? #"{"ok":true,"email":"alex@example.com"}"#
            : path.hasSuffix("auth/reset") && request.httpMethod == "GET" ? #"{"email":"alex@example.com","name":"Alex"}"# : #"{"ok":true}"#
        let res = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                  headerFields: ["Content-Type": "application/json"])!
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in
            client?.urlProtocol(self, didReceive: res, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}
