import Foundation
import Observation

/// Runs one interview: listens, waits for an answer to finish, then asks the AI for guidance.
@MainActor @Observable
public final class InterviewSession {
    public enum Phase: Equatable {
        case idle, starting, running, stopping
    }

    public struct Exchange: Identifiable, Sendable, Equatable {
        public let id: Int
        public let transcript: String
        public let guidance: Guidance
    }

    public private(set) var phase = Phase.idle
    public private(set) var setup = InterviewSetup()
    public private(set) var transcript = Transcript()
    public private(set) var guidance = Guidance()
    public private(set) var exchanges: [Exchange] = []
    public private(set) var covered: Set<Int> = []
    public private(set) var isThinking = false
    public private(set) var isPaused = false
    public private(set) var hasHeardCandidate = false
    public private(set) var problem: String?

    /// Set if the automatic copy could not be written.
    public private(set) var saveProblem: String?

    @ObservationIgnored private let listener: any CallListening
    @ObservationIgnored private let archive: InterviewArchive?
    @ObservationIgnored private var startedAt = Date.now
    @ObservationIgnored private var lastSaved = ""
    @ObservationIgnored private var provider: (any AIProvider)?
    @ObservationIgnored private var detector: TurnDetector
    @ObservationIgnored private var answeredWords = 0
    /// Transcript the AI never answered because of an error, sent again with the next message.
    @ObservationIgnored private var carriedOver = ""
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var thinking: Task<Void, Never>?

    public init(
        listener: any CallListening = CallListener(), detector: TurnDetector = TurnDetector(),
        archive: InterviewArchive? = nil
    ) {
        self.archive = archive
        self.listener = listener
        self.detector = detector
    }

    public func start(setup: InterviewSetup, provider: any AIProvider) async {
        guard phase == .idle else { return }
        phase = .starting
        self.setup = setup
        self.provider = provider
        transcript = Transcript()
        guidance = Guidance()
        exchanges = []
        covered = []
        answeredWords = 0
        carriedOver = ""
        detector.reset()
        hasHeardCandidate = false
        isPaused = false
        problem = nil
        saveProblem = nil
        startedAt = .now
        lastSaved = ""
        do {
            try await provider.start(systemPrompt: InterviewPrompt.system(for: setup))
            try await listener.start(vocabulary: Vocabulary.terms(in: setup)) { [weak self] event in
                Task { @MainActor in self?.receive(event) }
            }
        } catch {
            problem = error.localizedDescription
            await provider.stop()
            self.provider = nil
            phase = .idle
            return
        }
        phase = .running
        clock = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                self?.checkForFinishedAnswer()
                ticks += 1
                if ticks.isMultiple(of: 50) { self?.save() }
            }
        }
    }

    public func stop() async {
        guard phase == .running else { return }
        phase = .stopping
        clock?.cancel()
        thinking?.cancel()
        await listener.stop()
        await provider?.stop()
        await thinking?.value
        save()
        provider = nil
        phase = .idle
    }

    /// Stops listening during small talk or breaks. Answer now still works.
    public func setPaused(_ paused: Bool) async {
        guard phase == .running, paused != isPaused else { return }
        isPaused = paused
        await listener.setPaused(paused)
    }

    /// Asks for guidance now instead of waiting for a pause.
    public func respondNow() {
        guard phase == .running, !isThinking, let provider else { return }
        isThinking = true
        problem = nil
        thinking = Task {
            await listener.flush()
            // Settled words arrive through the main queue, so give them a moment to land.
            try? await Task.sleep(for: .milliseconds(100))
            let words = candidateWords
            let heard = [carriedOver, transcript.takeUnsent()].filter { !$0.isEmpty }.joined(separator: "\n")
            carriedOver = ""
            await ask(provider, about: heard)
            answeredWords = words
            detector.reset()
            isThinking = false
        }
    }

    private func ask(_ provider: any AIProvider, about heard: String) async {
        let message = heard.isEmpty
            ? "Nothing new has been said. Suggest what the interviewer should say now." : heard
        var reply = ""
        do {
            for try await piece in await provider.send(message) {
                reply += piece
                guidance = Guidance(reply: reply)
            }
            guard !Task.isCancelled else { return }
            covered.formUnion(guidance.covered.filter { setup.questions.indices.contains($0 - 1) })
            exchanges.append(Exchange(id: exchanges.count, transcript: heard, guidance: guidance))
            save()
        } catch {
            guard !Task.isCancelled else { return }
            problem = error.localizedDescription
            carriedOver = heard
        }
    }

    /// The feedback to give the candidate.
    public var report: String {
        FeedbackReport.markdown(role: setup.role, date: startedAt, exchanges: exchanges)
    }

    private func save() {
        guard let archive, !transcript.entries.isEmpty else { return }
        let text = FeedbackReport.markdown(
            role: setup.role, date: startedAt, exchanges: exchanges, fullTranscript: transcript)
        guard text != lastSaved else { return }
        do {
            try archive.save(text, as: InterviewArchive.fileName(role: setup.role, date: startedAt))
            lastSaved = text
            saveProblem = nil
        } catch {
            saveProblem = "This interview is not being saved automatically. \(error.localizedDescription)"
        }
    }

    private func receive(_ event: CallEvent) {
        switch event {
        case .words(let speaker, let update):
            transcript.apply(update, from: speaker)
            if speaker == .candidate { hasHeardCandidate = true }
        case .talking(.candidate, let time):
            detector.talking(at: time)
        case .talking(.interviewer, _):
            break
        }
    }

    private func checkForFinishedAnswer() {
        let now = Date()
        detector.heard(unansweredWords: candidateWords - answeredWords, at: now)
        if !isThinking, !isPaused, detector.isFinished(at: now) { respondNow() }
    }

    private var candidateWords: Int {
        transcript.entries.filter { $0.speaker == .candidate }
            .reduce(0) { $0 + $1.text.split(separator: " ").count }
    }
}
