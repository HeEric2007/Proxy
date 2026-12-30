import Foundation
import Testing
@testable import ProxyCore

private actor FakeListener: CallListening {
    private var report: (@Sendable (Speaker, LiveTranscriber.Update) -> Void)?
    func start(vocabulary: [String], onUpdate: @escaping @Sendable (Speaker, LiveTranscriber.Update) -> Void) { report = onUpdate }
    func flush() {}
    func stop() { report = nil }
    func say(_ text: String, as speaker: Speaker) { report?(speaker, .init(text: text, isFinal: true)) }
}

private actor FakeAI: AIProvider {
    var messages: [String] = []
    func start(systemPrompt: String) {}
    func stop() {}
    func send(_ message: String) -> AsyncThrowingStream<String, Error> {
        messages.append(message)
        return AsyncThrowingStream { stream in
            stream.yield("SAY: Why?\n")
            stream.yield("WRONG: none\nCOVERED: 1, 9")
            stream.finish()
        }
    }
}

@MainActor @Test(.timeLimit(.minutes(1))) func respondsOnceWhenAnAnswerEnds() async throws {
    let listener = FakeListener(), ai = FakeAI()
    let session = InterviewSession(listener: listener, detector: TurnDetector(pause: 0.4, minimumWords: 3))
    await session.start(setup: InterviewSetup(questions: ["What is WACC?"]), provider: ai)
    await listener.say("What is WACC?", as: .interviewer)
    try await Task.sleep(for: .seconds(1))
    #expect(await ai.messages.isEmpty)

    await listener.say("It is a blended rate.", as: .candidate)
    try await Task.sleep(for: .seconds(2))
    #expect(await ai.messages == ["Interviewer: What is WACC?\nCandidate: It is a blended rate."])
    #expect(session.guidance.sayNext == "Why?")
    #expect(session.covered == [1])
    #expect(session.exchanges.count == 1)
    await session.stop()
    #expect(session.phase == .idle)
}
