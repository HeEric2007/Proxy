import Foundation
import Testing
@testable import ProxyCore

@Test func readsStreamedTextAndErrors() {
    typealias Provider = ClaudeCodeProvider
    #expect(Provider.event(from: #"{"type":"stream_event","event":{"delta":{"type":"text_delta","text":"SAY"}}}"#) == .text("SAY"))
    #expect(Provider.event(from: #"{"type":"stream_event","event":{"delta":{"type":"thinking_delta","thinking":"x"}}}"#) == nil)
    #expect(Provider.event(from: #"{"type":"result","is_error":false}"#) == .done)
    #expect(Provider.event(from: #"{"type":"result","is_error":true,"result":"Limit reached"}"#) == .failed("Limit reached"))
}

@Test func neverUsesAPaidKey() {
    #expect(ClaudeCodeProvider.event(from: #"{"type":"system","subtype":"init","apiKeySource":"none"}"#) == nil)
    #expect(ClaudeCodeProvider.event(from: #"{"type":"system","subtype":"init","apiKeySource":"user"}"#) == .billsAPIKey)
    let kept = ClaudeCodeProvider.planOnlyEnvironment(["ANTHROPIC_API_KEY": "x", "CLAUDE_CODE_USE_BEDROCK": "1", "HOME": "/h"])
    #expect(kept == ["HOME": "/h"])
}

/// Uses the real Claude login, so it only runs when asked: PROXY_LIVE=1 scripts/test.sh --filter livePlan
@Test(.enabled(if: ProcessInfo.processInfo.environment["PROXY_LIVE"] == "1"), .timeLimit(.minutes(1)))
func livePlanAnswersTwoTurns() async throws {
    let provider = ClaudeCodeProvider()
    let setup = InterviewSetup(role: "Investment banking analyst", questions: ["What is WACC?", "Walk me through a DCF."])
    try await provider.start(systemPrompt: InterviewPrompt.system(for: setup))
    var replies: [Guidance] = []
    for turn in [
        "Interviewer: What is WACC?\nCandidate: It's the blended return for debt and equity, and you use it to discount levered free cash flow.",
        "Interviewer: Can you walk me through a DCF?\nCandidate: Sure, you project free cash flows, add a terminal value, and discount them back.",
    ] {
        var text = ""
        for try await piece in await provider.send(turn) { text += piece }
        print(text, "\n")
        replies.append(Guidance(reply: text))
    }
    await provider.stop()
    #expect(replies[0].incorrect.lowercased().contains("unlevered"))
    #expect(!replies[0].sayNext.isEmpty && !replies[0].meaning.isEmpty)
    #expect(replies[1].covered == [1, 2])
}
