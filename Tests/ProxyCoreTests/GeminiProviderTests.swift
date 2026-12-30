import Foundation
import Testing
@testable import ProxyCore

private typealias Provider = GeminiProvider

@Test func geminiRemembersWholeExchangesAndExplainsErrors() async throws {
    func reply(_ text: String) -> (Int, String) {
        (200, "data: {\"candidates\":[{\"content\":{\"parts\":[{\"text\":\"hmm\",\"thought\":true},{\"text\":\"\(text)\"}]}}]}\n\n")
    }
    let server = FakeServer.session(key: "gemini-test", replies: [
        (200, "{}"), reply("One"), (429, #"{"error":{"code":429,"message":"Quota"}}"#), reply("Two"),
        (200, "data: {\"promptFeedback\":{\"blockReason\":\"SAFETY\"}}\n\n"),
    ])
    let provider = Provider(key: "gemini-test", session: server)
    #expect(try await provider.account() == "Google accepted this key")
    try await provider.start(systemPrompt: "Help.")
    func ask(_ text: String) async throws -> String {
        var answer = ""
        for try await piece in await provider.send(text) { answer += piece }
        return answer
    }
    #expect(try await ask("first") == "One")
    await #expect(throws: Provider.Failure.server(status: 429, message: "Quota")) { try await ask("lost") }
    #expect(try await ask("second") == "Two")
    await #expect(throws: Provider.Failure.declined) { try await ask("third") }

    let sent = try #require(FakeServer.bodies(key: "gemini-test")[3]["contents"] as? [[String: Any]])
    #expect(sent.map { $0["role"] as? String } == ["user", "model", "user"])
    await #expect(throws: Provider.Failure.missingKey) { try await Provider(key: " ").start(systemPrompt: "") }
}

/// Google answers a made-up key without charge, which checks the address and error format are right.
@Test(.enabled(if: ProcessInfo.processInfo.environment["PROXY_LIVE"] == "1"), .timeLimit(.minutes(1)))
func liveGeminiExplainsABadKey() async throws {
    await #expect(throws: Provider.Failure.server(status: 400, message: "API key not valid. Please pass a valid API key.")) {
        try await Provider(key: "not-a-real-key").account()
    }
    let provider = Provider(key: "not-a-real-key")
    try await provider.start(systemPrompt: "Help.")
    await #expect(throws: Provider.Failure.server(status: 400, message: "API key not valid. Please pass a valid API key.")) {
        for try await _ in await provider.send("Hi") {}
    }
}
