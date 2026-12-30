import Foundation
import Testing
@testable import ProxyCore

private actor FakeListener: CallListening {
    private var report: (@Sendable (CallEvent) -> Void)?
    func start(vocabulary: [String], onEvent: @escaping @Sendable (CallEvent) -> Void) { report = onEvent }
    func flush() {}
    private(set) var isPaused = false
    func setPaused(_ paused: Bool) { isPaused = paused }
    func stop() { report = nil }
    func say(_ text: String, as speaker: Speaker) { report?(.words(speaker, .init(text: text, isFinal: true))) }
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
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let archive = InterviewArchive(folder: folder)
    let listener = FakeListener(), ai = FakeAI()
    let session = InterviewSession(listener: listener, detector: TurnDetector(pause: 0.4, minimumWords: 3), archive: archive)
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
    let saved = try #require(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
    #expect(try String(contentsOf: saved, encoding: .utf8).contains("**Candidate:** It is a blended rate."))
    await session.stop()
    #expect(session.phase == .idle)
}

private actor FlakyAI: AIProvider {
    struct Offline: LocalizedError { var errorDescription: String? { "Offline" } }
    var messages: [String] = []
    func start(systemPrompt: String) {}
    func stop() {}
    func send(_ message: String) -> AsyncThrowingStream<String, Error> {
        messages.append(message)
        let fails = messages.count == 1
        return AsyncThrowingStream { stream in
            if fails { stream.finish(throwing: Offline()) } else { stream.yield("SAY: Go on."); stream.finish() }
        }
    }
}

@MainActor @Test(.timeLimit(.minutes(1))) func resendsAnAnswerThatFailedAndCanStartAgain() async throws {
    let listener = FakeListener(), ai = FlakyAI()
    let session = InterviewSession(listener: listener, detector: TurnDetector(pause: 60))
    await session.start(setup: InterviewSetup(), provider: ai)
    await listener.say("The first answer.", as: .candidate)
    try await Task.sleep(for: .milliseconds(100))
    session.respondNow()
    try await Task.sleep(for: .milliseconds(500))
    #expect(session.problem == "Offline")
    #expect(session.exchanges.isEmpty)

    session.respondNow()
    try await Task.sleep(for: .milliseconds(500))
    #expect(session.problem == nil)
    #expect(await ai.messages == ["Candidate: The first answer.", "Candidate: The first answer."])
    #expect(session.exchanges.count == 1)

    await session.stop()
    await session.start(setup: InterviewSetup(), provider: ai)
    #expect(session.phase == .running)
    #expect(session.exchanges.isEmpty && session.transcript.entries.isEmpty)
    await session.stop()
}

@MainActor @Test(.timeLimit(.minutes(1))) func staysQuietWhilePaused() async throws {
    let listener = FakeListener(), ai = FakeAI()
    let session = InterviewSession(listener: listener, detector: TurnDetector(pause: 0.3, minimumWords: 3))
    await session.start(setup: InterviewSetup(), provider: ai)
    await session.setPaused(true)
    #expect(await listener.isPaused)
    await listener.say("Words that were already on their way.", as: .candidate)
    try await Task.sleep(for: .seconds(1))
    #expect(await ai.messages.isEmpty)
    await session.setPaused(false)
    try await Task.sleep(for: .seconds(1))
    #expect(await ai.messages.count == 1)
    await session.stop()
}
