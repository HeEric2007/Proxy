import Foundation
import Testing
@testable import ProxyCore

/// Replies with `reply`, or never if it is nil.
private struct StubAI: AIProvider {
    let name = "Stub"
    var reply: String?
    func account() async throws -> String { "Stub" }
    func start(systemPrompt: String) async throws {}
    func stop() async {}
    func send(_ message: String) async -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { stream in
            guard let reply else { return }
            stream.yield(reply)
            stream.finish()
        }
    }
}

@Test func aConnectionTestNeedsARealReply() async throws {
    let time = try await timeReply(from: StubAI(reply: "ready"))
    #expect(time < .seconds(5))
    await #expect(throws: ConnectionProblem.noReply) { try await timeReply(from: StubAI(reply: "")) }
    await #expect(throws: ConnectionProblem.noReply) {
        try await timeReply(from: StubAI(reply: nil), patience: .milliseconds(100))
    }
}

/// Uses the real logins on this Mac.
@Test(.enabled(if: ProcessInfo.processInfo.environment["PROXY_LIVE"] == "1"), .timeLimit(.minutes(1)),
      arguments: ["claude", "chatgpt"])
func liveLoginsAnswer(which: String) async throws {
    let provider: any AIProvider = which == "claude" ? ClaudeCodeProvider() : CodexProvider()
    print(which, try await provider.account(), try await timeReply(from: provider))
}
