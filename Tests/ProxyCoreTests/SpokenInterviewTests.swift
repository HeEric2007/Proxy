import AVFoundation
import Testing
@testable import ProxyCore

/// Plays a spoken question and answer at normal speed through the real transcribers.
private actor SpokenCall: CallListening {
    private let interviewer = LiveTranscriber(vocabulary: ["WACC"])
    private let candidate = LiveTranscriber(vocabulary: ["WACC"])
    private var playback: Task<Void, Error>?
    private(set) var finishedAt: Date?

    func start(vocabulary: [String], onEvent: @escaping @Sendable (CallEvent) -> Void) async throws {
        try await interviewer.start { onEvent(.words(.interviewer, $0)) }
        try await candidate.start(onVoice: { onEvent(.talking(.candidate, $0)) }) { onEvent(.words(.candidate, $0)) }
        playback = Task {
            try await play("What does depreciation do to net income?", voice: "Daniel", to: interviewer)
            // No sound follows the answer, as when a call app goes quiet.
            try await play("Depreciation increases net income, because it is added back at the end.", voice: "Samantha", to: candidate)
            finishedAt = .now
        }
    }

    private func play(_ text: String, voice: String, to transcriber: LiveTranscriber) async throws {
        for chunk in try spokenAudio(text, voice: voice) {
            let length = Double(chunk.frameLength) / chunk.format.sampleRate
            transcriber.append(chunk)
            try await Task.sleep(for: .seconds(length))
        }
    }

    func flush() async {
        try? await interviewer.flush()
        try? await candidate.flush()
    }

    func setPaused(_ paused: Bool) {}

    func stop() async {
        playback?.cancel()
        await interviewer.stop()
        await candidate.stop()
    }
}

/// Uses the real Claude login: PROXY_LIVE=1 scripts/test.sh --filter liveSpoken
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["PROXY_LIVE"] == "1"), .timeLimit(.minutes(1)))
func liveSpokenInterviewGetsACritique() async throws {
    let call = SpokenCall()
    let session = InterviewSession(listener: call)
    let setup = InterviewSetup(role: "Investment banking analyst", questions: ["What does depreciation do to net income?"])
    await session.start(setup: setup, provider: ClaudeCodeProvider())
    #expect(session.phase == .running)

    var firstAdvice: Date?
    while session.exchanges.isEmpty && session.problem == nil {
        try await Task.sleep(for: .milliseconds(50))
        if firstAdvice == nil, !session.guidance.sayNext.isEmpty { firstAdvice = .now }
    }
    let ended = try #require(await call.finishedAt)
    print("Advice began \((firstAdvice ?? .now).timeIntervalSince(ended))s and finished \(Date.now.timeIntervalSince(ended))s after the answer")
    print(session.exchanges.first?.transcript ?? "", "\n", session.guidance)
    await session.stop()

    #expect(session.problem == nil)
    #expect(session.exchanges.count == 1)
    #expect(session.transcript.entries.map(\.speaker) == [.interviewer, .candidate])
    #expect(!session.guidance.incorrect.isEmpty)
    #expect(session.covered == [1])
    let talked = try #require(session.exchanges.first?.seconds)
    print("Talked for \(talked) seconds")
    #expect((2...8).contains(talked))
}
