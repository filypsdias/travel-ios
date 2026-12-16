import Foundation

/// UI tests only (launch argument -mockAuth): answers the signed-out account calls without the network,
/// with the server's real replies, so screenshots don't depend on (or write to) the live server.
final class UITestServer: URLProtocol {
    static func install() { URLProtocol.registerClass(UITestServer.self) }

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.path.hasSuffix("auth/forgot") == true
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        // src/server.mjs, action "forgot": always 200 {"ok":true}, whether or not the account exists.
        let res = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                  headerFields: ["Content-Type": "application/json"])!
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in
            client?.urlProtocol(self, didReceive: res, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(#"{"ok":true}"#.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}
