import Foundation
import Testing
@testable import ProxyCore

private actor FakeListener: CallListening {
    private var report: (@Sendable (CallEvent) -> Void)?
    func start(vocabulary: [String], onEvent: @escaping @Sendable (CallEvent) -> Void) { report = onEvent }
    private(set) var isPaused = false
    func setPaused(_ paused: Bool) { isPaused = paused }
    func stop() { report = nil }
    func talk(from start: Date, seconds: Int) {
        for second in 0...seconds { report?(.talking(.candidate, start + Double(second))) }
    }
    func say(_ text: String, as speaker: Speaker) { report?(.words(speaker, .init(text: text, isFinal: true))) }
}

private actor FakeAI: AIProvider {
    nonisolated let name = "Helper"
    private(set) var prompts: [String] = []
    var messages: [String] = []
    func account() -> String { name }
    func start(systemPrompt: String) { prompts.append(systemPrompt) }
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

/// Follows a list of outcomes, one per message.
private actor FlakyAI: AIProvider {
    enum Outcome { case works, fails, hangs }
    struct Offline: LocalizedError { var errorDescription: String? { "Offline." } }
    nonisolated let name = "Main"
    var messages: [String] = []
    private var outcomes: [Outcome]
    init(_ outcomes: [Outcome]) { self.outcomes = outcomes }
    func account() -> String { name }
    func start(systemPrompt: String) {}
    func stop() {}
    func send(_ message: String) -> AsyncThrowingStream<String, Error> {
        messages.append(message)
        let outcome = outcomes.isEmpty ? .works : outcomes.removeFirst()
        return AsyncThrowingStream { stream in
            switch outcome {
            case .works:
                stream.yield(message.contains("only the TERMS section") ? "TERMS: - WACC (say whack)" : "SAY: Go on.")
                stream.finish()
            case .fails: stream.finish(throwing: Offline())
            case .hangs: stream.yield("SAY: Half a")
            }
        }
    }
}

@MainActor private func answer(_ text: String, in session: InterviewSession, from listener: FakeListener) async throws {
    await listener.say(text, as: .candidate)
    try await Task.sleep(for: .milliseconds(100))
    session.respondNow()
    while session.isThinking { try await Task.sleep(for: .milliseconds(20)) }
}

@MainActor @Test(.timeLimit(.minutes(1))) func retriesThenResendsAnAnswerThatFailed() async throws {
    let listener = FakeListener(), ai = FlakyAI([.fails, .fails, .fails, .works])
    let session = InterviewSession(listener: listener, detector: TurnDetector(pause: 60))
    await session.start(setup: InterviewSetup(), provider: ai)
    try await answer("The first answer.", in: session, from: listener)
    #expect(session.problem == "Offline.")
    #expect(session.exchanges.isEmpty)

    session.respondNow()
    while session.isThinking { try await Task.sleep(for: .milliseconds(20)) }
    #expect(session.problem == nil)
    #expect(await ai.messages == Array(repeating: "Candidate: The first answer.", count: 4))
    #expect(session.exchanges.count == 1)

    await session.stop()
    await session.start(setup: InterviewSetup(), provider: ai)
    #expect(session.phase == .running)
    #expect(session.exchanges.isEmpty && session.transcript.entries.isEmpty)
    await session.stop()
}

@MainActor @Test(.timeLimit(.minutes(1))) func backupTakesOverWithTheConversation() async throws {
    let listener = FakeListener(), main = FlakyAI([.works, .hangs]), helper = FakeAI()
    let session = InterviewSession(listener: listener, detector: TurnDetector(pause: 60), patience: 0.5)
    await session.start(setup: InterviewSetup(), provider: main, backup: helper)
    try await answer("The first answer.", in: session, from: listener)
    #expect(session.notice == nil)

    try await answer("The second answer.", in: session, from: listener)
    #expect(session.notice?.hasPrefix("Switched to Helper.") == true)
    #expect(session.aiName == "Helper")
    #expect(session.guidance.sayNext == "Why?")
    #expect(session.exchanges.count == 2)
    #expect(await helper.messages == ["Candidate: The second answer."])
    #expect(await helper.prompts.last?.contains("Candidate: The first answer.") == true)

    try await answer("The third answer.", in: session, from: listener)
    #expect(await helper.messages.count == 2)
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

@MainActor @Test(.timeLimit(.minutes(1))) func summaryUsesTheBackupAndJoinsTheReport() async throws {
    let listener = FakeListener()
    let session = InterviewSession(listener: listener, detector: TurnDetector(pause: 60))
    await session.start(setup: InterviewSetup(role: "Analyst"), provider: FakeAI())
    try await answer("It is a blended rate.", in: session, from: listener)
    await session.stop()

    await session.writeSummary(using: [FlakyAI([.fails])])
    #expect(session.summary == .failed("Offline."))
    let helper = FlakyAI([.works])
    await session.writeSummary(using: [FlakyAI([.fails]), helper])
    #expect(session.summary == .ready("SAY: Go on."))
    #expect(session.report.contains("## Overall\n\nSAY: Go on."))
    #expect(await helper.messages.first?.contains("Candidate: It is a blended rate.") == true)
}

@MainActor @Test(.timeLimit(.minutes(1))) func timesAnswersEvenAfterAFailure() async throws {
    let listener = FakeListener(), ai = FlakyAI([.fails, .fails, .works])
    let session = InterviewSession(listener: listener, detector: TurnDetector(pause: 60))
    await session.start(setup: InterviewSetup(), provider: ai)
    await listener.talk(from: .now - 90, seconds: 75)
    try await answer("It is a blended rate.", in: session, from: listener)
    #expect(session.problem != nil && session.answerSeconds == 75)

    session.respondNow()
    while session.isThinking { try await Task.sleep(for: .milliseconds(20)) }
    #expect(await ai.messages.last == "Candidate: It is a blended rate.\n(The candidate talked for 75 seconds.)")
    #expect(session.answerSeconds == 0)
    #expect(session.report.contains("## Answer 1 (talked for 1:15)"))
    await session.stop()
}

@MainActor @Test(.timeLimit(.minutes(1))) func answersShortQuestionsButNotShortRemarks() async throws {
    let listener = FakeListener(), ai = FakeAI()
    let session = InterviewSession(listener: listener, detector: TurnDetector(pause: 0.3))
    await session.start(setup: InterviewSetup(), provider: ai)
    await listener.say("Yeah, that works.", as: .candidate)
    try await Task.sleep(for: .seconds(1))
    #expect(await ai.messages.isEmpty)
    await listener.say("Any questions for me?", as: .interviewer)
    try await Task.sleep(for: .milliseconds(50))
    await listener.say("What's the salary?", as: .candidate)
    try await Task.sleep(for: .seconds(1))
    #expect(await ai.messages.count == 1)
    await session.stop()
}

@MainActor @Test(.timeLimit(.minutes(1))) func theInterviewerCanPickAndCheckOffQuestions() async throws {
    let listener = FakeListener(), ai = FakeAI()
    let session = InterviewSession(listener: listener, detector: TurnDetector(pause: 60))
    await session.start(setup: InterviewSetup(questions: ["What is WACC?", "Walk me through a DCF."]), provider: ai)
    session.pick(2)
    session.pick(9)
    #expect(session.picked == 2)
    // The AI says question 1 was asked, so the pick stays.
    try await answer("It is a blended rate.", in: session, from: listener)
    #expect(session.covered == [1] && session.picked == 2)

    session.toggleAsked(2)
    #expect(session.covered == [1, 2] && session.picked == nil)
    session.toggleAsked(1)
    try await answer("Something else.", in: session, from: listener)
    #expect(session.covered == [2])

    session.pick(1)
    try await answer("It is a blended rate.", in: session, from: listener)
    #expect(session.covered == [1, 2] && session.picked == nil)
    await session.stop()
}

@MainActor @Test(.timeLimit(.minutes(1))) func steeringChangesOnlyWhatToSayNext() async throws {
    let listener = FakeListener(), ai = FlakyAI([.works, .works, .works, .fails, .fails])
    let session = InterviewSession(listener: listener, detector: TurnDetector(pause: 60))
    await session.start(setup: InterviewSetup(questions: ["What is WACC?"]), provider: ai)
    try await answer("It is a blended rate.", in: session, from: listener)
    session.toggleAsked(1)
    session.steer(.harder)
    while session.isThinking { try await Task.sleep(for: .milliseconds(20)) }
    #expect(session.guidance.sayNext == "Go on.")
    #expect(session.exchanges.count == 1)
    #expect(await ai.messages.last?.contains("harder question") == true)
    #expect(await ai.messages.last?.contains("asked so far: 1.") == true)
    #expect(session.exchanges.count == 1)

    // With nothing new said, Answer now does not add an empty answer.
    session.respondNow()
    while session.isThinking { try await Task.sleep(for: .milliseconds(20)) }
    #expect(session.exchanges.count == 1)

    // A failure leaves the last advice alone.
    session.steer(.moveOn)
    while session.isThinking { try await Task.sleep(for: .milliseconds(20)) }
    #expect(session.problem == "Offline." && session.guidance.sayNext == "Go on.")
    await session.stop()
}

@MainActor @Test(.timeLimit(.minutes(1))) func opensWithSomethingToSayAndHowToSayIt() async throws {
    let session = InterviewSession(listener: FakeListener(), detector: TurnDetector(pause: 60))
    await session.start(setup: InterviewSetup(questions: ["Why banking?", "What is WACC?"]), provider: FlakyAI([]))
    session.open()
    #expect(session.guidance.sayNext.hasSuffix("First question: Why banking?"))
    while session.isThinking { try await Task.sleep(for: .milliseconds(20)) }
    #expect(session.guidance.terms == "- WACC (say whack)")
    session.pick(2)
    session.explainPicked()
    while session.isThinking { try await Task.sleep(for: .milliseconds(20)) }
    #expect(session.pickedTerms == "- WACC (say whack)")
    #expect(session.exchanges.isEmpty)
    await session.stop()
}

@MainActor @Test(.timeLimit(.minutes(1))) func aTypedNoteRedoesTheLastAnswer() async throws {
    let listener = FakeListener(), ai = FlakyAI([.works, .works, .fails, .fails])
    let session = InterviewSession(listener: listener, detector: TurnDetector(pause: 60))
    await session.start(setup: InterviewSetup(), provider: ai)
    try await answer("A fast hard rate.", in: session, from: listener)
    #expect(!session.isOnNewAnswer)
    #expect(await session.tell("They said heart rate."))
    #expect(await ai.messages.last?.contains("\"They said heart rate.\"") == true)
    #expect(session.exchanges.count == 1)
    #expect(session.report.contains("Note from the interviewer: They said heart rate."))

    // A note that cannot be sent changes nothing.
    let before = session.guidance
    #expect(await session.tell("Another note") == false)
    #expect(session.guidance == before && session.exchanges.last?.notes.count == 1)
    #expect(await session.tell("  ") == false)
    await session.stop()
}

private actor LoggedOutAI: AIProvider {
    struct LoggedOut: LocalizedError { var errorDescription: String? { "Not logged in." } }
    nonisolated let name = "Main"
    func account() throws -> String { throw LoggedOut() }
    func start(systemPrompt: String) async throws {
        try await Task.sleep(for: .milliseconds(200))
        throw LoggedOut()
    }
    func stop() {}
    func send(_ message: String) -> AsyncThrowingStream<String, Error> { AsyncThrowingStream { $0.finish() } }
}

private actor CountingListener: CallListening {
    struct NoMicrophone: LocalizedError { var errorDescription: String? { "No microphone." } }
    private let works: Bool
    private(set) var isOn = false
    private(set) var starts = 0
    init(works: Bool = true) { self.works = works }
    func start(vocabulary: [String], onEvent: @escaping @Sendable (CallEvent) -> Void) throws {
        starts += 1
        guard works else { throw NoMicrophone() }
        isOn = true
    }
    func setPaused(_ paused: Bool) {}
    func stop() { isOn = false }
}

/// The microphone and the AI start together, so a failure on one side must not leave the other running.
@MainActor @Test(.timeLimit(.minutes(1))) func aFailedStartSwitchesTheMicrophoneOff() async throws {
    let listener = CountingListener()
    let session = InterviewSession(listener: listener)
    await session.start(setup: InterviewSetup(), provider: LoggedOutAI())
    #expect(session.phase == .idle)
    #expect(session.problem == "Not logged in.")
    #expect(await listener.starts == 1)
    #expect(await !listener.isOn)

    let both = InterviewSession(listener: CountingListener(works: false))
    await both.start(setup: InterviewSetup(), provider: LoggedOutAI())
    #expect(both.problem == "Not logged in.")

    let noMicrophone = InterviewSession(listener: CountingListener(works: false))
    await noMicrophone.start(setup: InterviewSetup(), provider: FakeAI())
    #expect(noMicrophone.phase == .idle)
    #expect(noMicrophone.problem == "No microphone.")
}

/// Starts slowly, sends two pieces together, then nothing for a while.
private actor BurstyAI: AIProvider {
    nonisolated let name = "Main"
    func account() -> String { name }
    func start(systemPrompt: String) {}
    func stop() {}
    func send(_ message: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { stream in
            Task {
                stream.yield("REPLY: none\n")
                try? await Task.sleep(for: .milliseconds(200))
                stream.yield("SAY: ")
                stream.yield("Why is that?")
                try? await Task.sleep(for: .seconds(3))
                stream.yield("\nMEANT: It is an average.")
                stream.finish()
            }
        }
    }
}

@MainActor @Test(.timeLimit(.minutes(1))) func showsWordsWithoutWaitingForTheNextOnes() async throws {
    let listener = FakeListener()
    let session = InterviewSession(listener: listener)
    await session.start(setup: InterviewSetup(), provider: BurstyAI())
    session.open()
    while session.isThinking { try await Task.sleep(for: .milliseconds(50)) }
    #expect(session.guidance.sayNext.hasPrefix("Hi"))
    await listener.say("It is a blended rate.", as: .candidate)
    try await Task.sleep(for: .milliseconds(100))
    session.respondNow()
    var blanks = 0
    let began = Date.now
    while Date.now.timeIntervalSince(began) < 1 {
        try await Task.sleep(for: .milliseconds(5))
        if session.guidance.sayNext.isEmpty { blanks += 1 }
    }
    #expect(blanks == 0, "The earlier advice should stay up until the new advice arrives.")
    #expect(session.guidance.sayNext == "Why is that?")
    #expect(session.isThinking && session.isOnNewAnswer)
    while session.isThinking { try await Task.sleep(for: .milliseconds(50)) }
    #expect(session.guidance.meaning == "It is an average.")
    await session.stop()
}
