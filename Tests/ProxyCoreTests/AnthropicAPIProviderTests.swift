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
