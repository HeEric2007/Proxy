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

/// Runs a stand-in for Claude Code so failures can be tested without the real one.
private func withFakeClaude(
    login: String = #"{"loggedIn":true,"authMethod":"claude.ai","subscriptionType":"pro"}"#, session: String = "cat > /dev/null",
    _ body: (ClaudeCodeProvider) async throws -> Void
) async throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "fake-claude-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: file) }
    let script = "#!/bin/bash\nif [ \"$1\" = auth ]; then echo '\(login)'; exit; fi\n\(session)\n"
    try script.write(to: file, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    let provider = ClaudeCodeProvider(executable: file)
    try await body(provider)
    await provider.stop()
}

private func collect(_ stream: AsyncThrowingStream<String, Error>) async throws -> String {
    var text = ""
    for try await piece in stream { text += piece }
    return text
}

@Test func explainsLoginProblemsBeforeTheCall() async throws {
    await #expect(throws: ClaudeCodeProvider.Failure.notInstalled) {
        try await ClaudeCodeProvider(executable: nil).start(systemPrompt: "")
    }
    try await withFakeClaude(login: #"{"loggedIn":false}"#) { provider in
        await #expect(throws: ClaudeCodeProvider.Failure.notLoggedIn) { try await provider.start(systemPrompt: "") }
    }
    try await withFakeClaude(login: #"{"loggedIn":true,"authMethod":"api_key"}"#) { provider in
        await #expect(throws: ClaudeCodeProvider.Failure.wouldBillAPIKey) { try await provider.start(systemPrompt: "") }
    }
}

@Test func namesTheClaudePlan() async throws {
    try await withFakeClaude { provider in
        let account = try await provider.account()
        #expect(account == "Logged in with a Claude Pro plan")
    }
    try await withFakeClaude(login: #"{"loggedIn":false}"#) { provider in
        await #expect(throws: ClaudeCodeProvider.Failure.notLoggedIn) { try await provider.account() }
    }
}

@Test(.timeLimit(.minutes(1))) func reportsACrashInsteadOfHanging() async throws {
    let crash = #"read line; echo '{"type":"stream_event","event":{"delta":{"type":"text_delta","text":"SAY: Hi"}}}'; exit 1"#
    try await withFakeClaude(session: crash) { provider in
        try await provider.start(systemPrompt: "")
        await #expect(throws: ClaudeCodeProvider.Failure.self) { try await collect(await provider.send("Hello")) }
        await #expect(throws: ClaudeCodeProvider.Failure.self) { try await collect(await provider.send("Again")) }
    }
}

@Test(.timeLimit(.minutes(1))) func stopsIfTheSessionWouldBillAKey() async throws {
    let bills = #"read line; echo '{"type":"system","subtype":"init","apiKeySource":"user"}'; sleep 5"#
    try await withFakeClaude(session: bills) { provider in
        try await provider.start(systemPrompt: "")
        await #expect(throws: ClaudeCodeProvider.Failure.wouldBillAPIKey) { try await collect(await provider.send("Hello")) }
    }
}

@Test(.timeLimit(.minutes(1))) func reconnectsAndRemembersAfterACrash() async throws {
    // Answers once, exits, and reports what the replacement process was told.
    let once = #"""
    for last; do :; done
    seen=First; [[ "$last" == *"Candidate: one"* ]] && seen=Remembered
    read line
    echo "{\"type\":\"stream_event\",\"event\":{\"delta\":{\"type\":\"text_delta\",\"text\":\"$seen\"}}}"
    echo '{"type":"result","is_error":false}'
    """#
    try await withFakeClaude(session: once) { provider in
        try await provider.start(systemPrompt: "Help.")
        #expect(try await collect(await provider.send("Candidate: one")) == "First")
        try await Task.sleep(for: .milliseconds(300))
        #expect(try await collect(await provider.send("Candidate: two")) == "Remembered")
    }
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
    #expect(!replies[0].help.isEmpty)
    #expect(!replies[0].sayNext.isEmpty && !replies[0].meaning.isEmpty)
    #expect(replies[1].covered == [1, 2])
}
