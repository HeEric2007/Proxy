import Foundation
import Testing
@testable import ProxyCore

private typealias Provider = AnthropicAPIProvider

@Test func buildsAStreamingRequest() throws {
    let request = try Provider.request(
        key: "test-key", model: "claude-sonnet-5-6", systemPrompt: "Help.", messages: [["role": "user", "content": "Hi"]])
    let data = try #require(request.httpBody)
    let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(request.value(forHTTPHeaderField: "x-api-key") == "test-key")
    #expect(body["stream"] as? Bool == true)
    #expect(body["fallbacks"] as? String == "default")
    #expect(body["system"] as? String == "Help.")
}

@Test func readsStreamEvents() throws {
    #expect(try Provider.event(from: #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"Hi"}}"#) == .text("Hi"))
    #expect(try Provider.event(from: "event: content_block_delta") == nil)
    #expect(try Provider.event(from: #"data: {"type":"message_delta","delta":{"stop_reason":"refusal"}}"#) == .declined)
    #expect(throws: Provider.Failure.server(status: 529, message: "Overloaded")) {
        try Provider.event(from: #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#)
    }
}

/// Answers requests inside the test, so no key or money is used.
private final class FakeServer: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var replies: [(Int, String)] = []
    nonisolated(unsafe) static var bodies: [[String: Any]] = []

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
        Self.bodies.append((try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:])
        let (status, body) = Self.replies.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Test func remembersWholeExchangesAndExplainsErrors() async throws {
    func reply(_ text: String) -> (Int, String) {
        (200, "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"\(text)\"}}\n\n")
    }
    FakeServer.replies = [reply("One"), (529, #"{"error":{"type":"overloaded_error","message":"Busy"}}"#), reply("Two"),
                          (401, #"{"error":{"type":"authentication_error","message":"bad key"}}"#)]
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [FakeServer.self]
    let provider = AnthropicAPIProvider(key: "test-key", session: URLSession(configuration: configuration))
    try await provider.start(systemPrompt: "Help.")
    func ask(_ text: String) async throws -> String {
        var answer = ""
        for try await piece in await provider.send(text) { answer += piece }
        return answer
    }

    #expect(try await ask("first") == "One")
    await #expect(throws: Provider.Failure.server(status: 529, message: "Busy")) { try await ask("lost") }
    #expect(try await ask("second") == "Two")
    let sent = try #require(FakeServer.bodies[2]["messages"] as? [[String: String]])
    #expect(sent.map { $0["content"] } == ["first", "One", "second"])
    await #expect(throws: Provider.Failure.server(status: 401, message: "bad key")) { try await ask("third") }
}
