import Foundation

/// Answers web requests inside a test, so no key or money is used. Each test uses its own host key.
final class FakeServer: URLProtocol, @unchecked Sendable {
    struct Script { var replies: [(Int, String)]; var bodies: [[String: Any]] = [] }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var scripts: [String: Script] = [:]

    /// `key` is the API key the test's provider sends, which tells tests running together apart.
    static func session(key: String, replies: [(Int, String)]) -> URLSession {
        lock.withLock { scripts[key] = Script(replies: replies) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeServer.self]
        return URLSession(configuration: configuration)
    }

    static func bodies(key: String) -> [[String: Any]] { lock.withLock { scripts[key]?.bodies ?? [] } }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var data = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[..<count]) }
        }
        let key = request.value(forHTTPHeaderField: "x-api-key") ?? request.value(forHTTPHeaderField: "x-goog-api-key") ?? ""
        let (status, body) = Self.lock.withLock {
            Self.scripts[key]?.bodies.append((try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:])
            return Self.scripts[key]?.replies.removeFirst() ?? (500, "")
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
