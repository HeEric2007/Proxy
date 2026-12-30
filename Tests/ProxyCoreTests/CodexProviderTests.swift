import Foundation
import Testing
@testable import ProxyCore

/// Runs a stand-in for Codex. `turn` is what it does when asked for a reply.
private func withFakeCodex(
    account: String = #"{"type":"chatgpt"}"#, tools: String = "{}",
    turn: String = #"say '{"method":"item/agentMessage/delta","params":{"delta":"Hi"}}'; say '{"method":"turn/completed","params":{"turn":{"status":"completed"}}}'"#,
    _ body: (CodexProvider) async throws -> Void
) async throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "fake-codex-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: file) }
    let script = """
    #!/bin/bash
    if [ "$1" = mcp ]; then echo '[{"name":"blender"}]'; exit; fi
    say() { echo "$1"; }
    while read -r line; do
      [[ "$line" =~ \\"id\\":([0-9]+) ]] && id="${BASH_REMATCH[1]}"
      ok() { echo "{\\"id\\":$id,\\"result\\":$1}"; }
      case "$line" in
        *'"initialize"'*) ok '{}';;
        *'"account/read"'*) ok '{"account":\(account)}';;
        *'"mcpServerStatus/list"'*) ok '{"data":[{"name":"blender","tools":\(tools)}]}';;
        *'"thread/start"'*) seen=First; [[ "$line" == *"Candidate: one"* ]] && seen=Remembered; ok '{"thread":{"id":"t"}}';;
        *'"turn/start"'*) ok '{}'; \(turn);;
      esac
    done
    """
    try script.write(to: file, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    let provider = CodexProvider(executable: file)
    try await body(provider)
    await provider.stop()
}

private func collect(_ stream: AsyncThrowingStream<String, Error>) async throws -> String {
    var text = ""
    for try await piece in stream { text += piece }
    return text
}

@Test(.timeLimit(.minutes(1))) func namesTheChatGPTPlan() async throws {
    try await withFakeCodex(account: #"{"type":"chatgpt","planType":"plus"}"#) { provider in
        #expect(try await provider.account() == "Logged in with a ChatGPT Plus plan")
        // Still usable afterwards.
        try await provider.start(systemPrompt: "")
    }
    try await withFakeCodex(account: "null") { provider in
        await #expect(throws: CodexProvider.Failure.notLoggedIn) { try await provider.account() }
    }
}

@Test(.timeLimit(.minutes(1))) func codexStreamsReplies() async throws {
    try await withFakeCodex { provider in
        try await provider.start(systemPrompt: "Help.")
        #expect(try await collect(await provider.send("One")) == "Hi")
        #expect(try await collect(await provider.send("Two")) == "Hi")
    }
}

@Test(.timeLimit(.minutes(1))) func codexRefusesPaidKeysToolsAndMissingLogins() async throws {
    await #expect(throws: CodexProvider.Failure.notInstalled) {
        try await CodexProvider(executable: nil).start(systemPrompt: "")
    }
    try await withFakeCodex(account: "null") { provider in
        await #expect(throws: CodexProvider.Failure.notLoggedIn) { try await provider.start(systemPrompt: "") }
    }
    try await withFakeCodex(account: #"{"type":"apiKey"}"#) { provider in
        await #expect(throws: CodexProvider.Failure.wouldBillAPIKey) { try await provider.start(systemPrompt: "") }
    }
    try await withFakeCodex(tools: #"{"run_code":{}}"#) { provider in
        await #expect(throws: CodexProvider.Failure.toolsStillOn) { try await provider.start(systemPrompt: "") }
    }
    let kept = CodexProvider.planOnlyEnvironment(["OPENAI_API_KEY": "x", "CODEX_API_KEY": "y", "CODEX_HOME": "/c", "PATH": "/bin"])
    #expect(kept == ["CODEX_HOME": "/c", "PATH": "/opt/homebrew/bin:/usr/local/bin:/bin"])
    #expect(CodexProvider.arguments(disabling: ["blender"]).contains("mcp_servers.blender.enabled=false"))
}

@Test(.timeLimit(.minutes(1))) func codexExplainsLimitsAndReconnects() async throws {
    let limit = #"say '{"method":"turn/completed","params":{"turn":{"status":"failed","error":{"message":"Limit reached"}}}}'"#
    try await withFakeCodex(turn: limit) { provider in
        try await provider.start(systemPrompt: "")
        await #expect(throws: CodexProvider.Failure.replyFailed("Limit reached")) { try await collect(await provider.send("Hi")) }
    }
    let once = #"echo "{\"method\":\"item/agentMessage/delta\",\"params\":{\"delta\":\"$seen\"}}"; say '{"method":"turn/completed","params":{"turn":{"status":"completed"}}}'; exit"#
    try await withFakeCodex(turn: once) { provider in
        try await provider.start(systemPrompt: "Help.")
        #expect(try await collect(await provider.send("Candidate: one")) == "First")
        try await Task.sleep(for: .milliseconds(300))
        #expect(try await collect(await provider.send("Candidate: two")) == "Remembered")
    }
}

/// Uses the real ChatGPT login: PROXY_LIVE=1 scripts/test.sh --filter liveChatGPT
@Test(.enabled(if: ProcessInfo.processInfo.environment["PROXY_LIVE"] == "1"), .timeLimit(.minutes(1)))
func liveChatGPTAnswersTwoTurns() async throws {
    let provider = CodexProvider()
    let setup = InterviewSetup(role: "Investment banking analyst", questions: ["What is WACC?", "Walk me through a DCF."])
    let began = Date.now
    try await provider.start(systemPrompt: InterviewPrompt.system(for: setup))
    print("ChatGPT ready in \(Date.now.timeIntervalSince(began))s")
    var replies: [Guidance] = []
    for turn in [
        "Interviewer: What is WACC?\nCandidate: It's the blended return for debt and equity, and you use it to discount levered free cash flow.",
        "Interviewer: Can you walk me through a DCF?\nCandidate: Sure, you project free cash flows, add a terminal value, and discount them back.",
    ] {
        let sent = Date.now
        let text = try await collect(await provider.send(turn))
        print("ChatGPT answered in \(Date.now.timeIntervalSince(sent))s\n\(text)\n")
        replies.append(Guidance(reply: text))
    }
    await provider.stop()
    withKnownIssue("Misses the mistake about 1 time in 12", isIntermittent: true) {
        #expect(replies[0].incorrect.lowercased().contains("levered"))
    }
    #expect(replies.allSatisfy { !$0.sayNext.isEmpty && !$0.meaning.isEmpty })
    #expect(replies[1].covered == [1, 2])
}
