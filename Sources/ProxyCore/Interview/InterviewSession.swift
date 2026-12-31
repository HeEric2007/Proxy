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
        /// What the interviewer typed about this answer.
        public var notes: [String] = []
        public internal(set) var guidance: Guidance
        /// How long the candidate talked.
        public var seconds: TimeInterval = 0
        /// The AI's words before they were split into sections.
        var reply = ""
    }

    /// Shortest time between redraws while a reply arrives, in seconds.
    private static let redrawGap = 0.12

    struct NoReply: LocalizedError {
        var errorDescription: String? { "It stopped responding. Check your internet connection." }
    }

    public private(set) var phase = Phase.idle
    public private(set) var setup = InterviewSetup()
    public private(set) var transcript = Transcript()
    public private(set) var guidance = Guidance()
    public private(set) var exchanges: [Exchange] = []
    public private(set) var covered: Set<Int> = []
    /// The planned question the interviewer chose to ask next. Clears once it has been asked.
    public private(set) var picked: Int?
    /// How to say the picked question.
    public private(set) var pickedTerms = ""
    /// Questions the interviewer marked as not asked, so the AI cannot check them off again by mistake.
    @ObservationIgnored private var notAsked: Set<Int> = []
    /// The AI needs telling when it was wrong about which questions were asked.
    @ObservationIgnored private var changedByHand = false
    public private(set) var isThinking = false
    /// True while advice on a new answer is appearing, rather than a change to earlier advice.
    public private(set) var isOnNewAnswer = false
    public private(set) var isPaused = false
    public private(set) var hasHeardCandidate = false
    /// How long the current answer has gone on, in whole seconds.
    public private(set) var answerSeconds = 0
    public private(set) var problem: String?
    /// The AI answering right now.
    public private(set) var aiName = ""
    /// Says so when the backup AI has taken over.
    public private(set) var notice: String?

    public enum SummaryState: Equatable {
        case none, writing, ready(String), failed(String)
    }

    /// The overview written after the interview ends.
    public private(set) var summary = SummaryState.none
    /// Set if the automatic copy could not be written.
    public private(set) var saveProblem: String?

    @ObservationIgnored private let listener: any CallListening
    @ObservationIgnored private let archive: InterviewArchive?
    public private(set) var startedAt = Date.now
    @ObservationIgnored private var answerTimer = AnswerTimer() {
        didSet { if answerSeconds != Int(answerTimer.seconds) { answerSeconds = Int(answerTimer.seconds) } }
    }
    @ObservationIgnored private var lastSaved = ""
    /// Something was said since the last save.
    @ObservationIgnored private var hasNewWords = false
    @ObservationIgnored private var provider: (any AIProvider)? { didSet { aiName = provider?.name ?? "" } }
    @ObservationIgnored private var backup: (any AIProvider)?
    /// How long a reply may go silent before it counts as failed, in seconds.
    @ObservationIgnored private let patience: TimeInterval
    @ObservationIgnored private var detector: TurnDetector
    @ObservationIgnored private var answeredWords = 0
    /// Transcript the AI never answered because of an error, sent again with the next message.
    @ObservationIgnored private var carriedOver = ""
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var thinking: Task<Void, Never>?

    public init(
        listener: any CallListening = CallListener(), detector: TurnDetector = TurnDetector(),
        archive: InterviewArchive? = nil, patience: TimeInterval = 25
    ) {
        self.patience = patience
        self.archive = archive
        self.listener = listener
        self.detector = detector
    }

    public func start(setup: InterviewSetup, provider: any AIProvider, backup: (any AIProvider)? = nil) async {
        guard phase == .idle else { return }
        phase = .starting
        self.setup = setup
        self.provider = provider
        self.backup = backup
        notice = nil
        transcript = Transcript()
        guidance = Guidance()
        exchanges = []
        covered = []
        picked = nil
        pickedTerms = ""
        notAsked = []
        changedByHand = false
        answeredWords = 0
        carriedOver = ""
        answerTimer = AnswerTimer()
        detector.reset()
        hasHeardCandidate = false
        isPaused = false
        problem = nil
        saveProblem = nil
        summary = .none
        startedAt = .now
        lastSaved = ""
        do {
            // Each takes a second or more, so they get ready at the same time.
            async let listening: Void = listener.start(vocabulary: Vocabulary.terms(in: setup)) { [weak self] event in
                Task { @MainActor in self?.receive(event) }
            }
            do {
                try await startProvider()
            } catch {
                // The AI's problem is the one to show, once the microphone is off again.
                if (try? await listening) != nil { await listener.stop() }
                throw error
            }
            try await listening
        } catch {
            problem = error.localizedDescription
            await self.provider?.stop()
            self.provider = nil
            self.backup = nil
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
                if ticks.isMultiple(of: 50), self?.hasNewWords == true { self?.save() }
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
        backup = nil
        phase = .idle
    }

    /// Writes the overview of the interview that just ended and adds it to the report.
    public func writeSummary(using providers: [any AIProvider]) async {
        guard phase == .idle, summary != .writing, exchanges.contains(where: { !$0.transcript.isEmpty }) else { return }
        summary = .writing
        let interview = startedAt
        let result: SummaryState
        do {
            let text = try await oneAnswer(
                to: SummaryWriter.message(for: exchanges), systemPrompt: SummaryWriter.systemPrompt(role: setup.role),
                from: providers)
            result = .ready(text.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            result = .failed(error.localizedDescription)
        }
        // Another interview may have started in the meantime.
        guard interview == startedAt else { return }
        summary = result
        save()
    }

    private var summaryText: String {
        if case .ready(let text) = summary { text } else { "" }
    }

    private func startProvider() async throws {
        do {
            try await provider?.start(systemPrompt: InterviewPrompt.system(for: setup))
        } catch {
            guard let failed = provider, let replacement = backup else { throw error }
            await failed.stop()
            // If the backup fails too, the first problem is the one worth fixing.
            do { try await replacement.start(systemPrompt: InterviewPrompt.system(for: setup)) } catch _ { throw error }
            (provider, backup) = (replacement, failed)
            notice = "Using \(replacement.name). \(error.localizedDescription)"
        }
    }

    /// Stops listening during small talk or breaks. Answer now still works.
    public func setPaused(_ paused: Bool) async {
        guard phase == .running, paused != isPaused else { return }
        isPaused = paused
        await listener.setPaused(paused)
    }

    /// Chooses the planned question to ask next, numbered from 1. Choosing it again clears the choice.
    public func pick(_ question: Int) {
        guard phase == .running, setup.questions.indices.contains(question - 1) else { return }
        picked = picked == question ? nil : question
        // Asking one again means it is no longer done.
        if picked != nil {
            covered.remove(question)
            notAsked.remove(question)
        }
    }

    /// Checks a planned question off by hand, or unchecks it.
    public func toggleAsked(_ question: Int) {
        guard setup.questions.indices.contains(question - 1) else { return }
        changedByHand = true
        if covered.remove(question) != nil {
            notAsked.insert(question)
        } else {
            covered.insert(question)
            notAsked.remove(question)
            if picked == question { picked = nil }
        }
    }

    /// Asks for guidance now instead of waiting for a pause.
    public func respondNow() {
        guard phase == .running, !isThinking else { return }
        isThinking = true
        problem = nil
        thinking = Task {
            let words = transcript.candidateWords
            let heard = [carriedOver, transcript.takeUnsent()].filter { !$0.isEmpty }.joined(separator: "\n")
            carriedOver = ""
            if heard.isEmpty {
                await suggest("Nothing new has been said. Suggest something else the interviewer could say now.")
            } else {
                await ask(about: heard, lasting: answerTimer.take())
                isOnNewAnswer = false
            }
            answeredWords = words
            detector.reset()
            isThinking = false
        }
    }

    private func ask(about heard: String, lasting seconds: TimeInterval) async {
        var message = heard
        if seconds >= 1 { message += "\n(The candidate talked for \(Int(seconds)) seconds.)" }
        if changedByHand { message += "\n(\(askedSoFar))" }
        let before = guidance
        let reply = await converse(message) {
            let new = Guidance(reply: $0)
            // The last advice stays up until there is something to replace it with.
            guard !new.sayNext.isEmpty || !new.reply.isEmpty else { return }
            self.guidance = new
            self.isOnNewAnswer = true
        }
        guard let reply else {
            // Half an answer would pass for a whole one.
            guidance = before
            if !Task.isCancelled {
                carriedOver = heard
                answerTimer.putBack(seconds)
            }
            return
        }
        guidance = Guidance(reply: reply)
        covered.formUnion(guidance.covered.filter { setup.questions.indices.contains($0 - 1) && !notAsked.contains($0) })
        if let picked, covered.contains(picked) { self.picked = nil }
        exchanges.append(
            Exchange(id: exchanges.count, transcript: heard, guidance: guidance, seconds: seconds, reply: reply))
        save()
    }

    /// Suggests how to begin, so there is something to say before the candidate has spoken.
    public func open() {
        guard phase == .running, exchanges.isEmpty, guidance.sayNext.isEmpty else { return }
        let first = setup.questions.first ?? "Tell me about yourself, and why this role interests you."
        guidance.sayNext = "Hi, thanks for doing this. I have a helper listening that gives me feedback for you. "
            + "Ready? First question: \(first)"
        explain(first) { [weak self] in self?.guidance.terms = $0 }
    }

    /// Looks up how to say the picked question.
    public func explainPicked() {
        pickedTerms = ""
        guard let picked else { return }
        explain(setup.questions[picked - 1]) { [weak self] in
            if self?.picked == picked { self?.pickedTerms = $0 }
        }
    }

    private func explain(_ question: String, show: @escaping (String) -> Void) {
        guard phase == .running, !isThinking else { return }
        isThinking = true
        problem = nil
        thinking = Task {
            _ = await converse(
                "The interviewer is about to read this out: \"\(question)\" Reply with only the TERMS section for it, "
                    + "starting with the word TERMS and a colon."
            ) { show(Guidance(reply: $0).terms) }
            isThinking = false
        }
    }

    /// Ways the interviewer can change what to say next.
    public enum Steer: String, CaseIterable, Sendable {
        case moveOn, easier, harder

        var request: String {
            switch self {
            case .moveOn:
                "The interviewer wants to move on. Suggest a short transition into the next planned question not yet "
                    + "asked, or into a new topic if none are left."
            case .easier: "The interviewer wants an easier question on the same topic, to help the candidate along."
            case .harder: "The interviewer wants a harder question on the same topic, to stretch the candidate."
            }
        }
    }

    /// Changes only what to say next. The feedback on the last answer stays.
    public func steer(_ steer: Steer) {
        guard phase == .running, !isThinking else { return }
        isThinking = true
        problem = nil
        picked = nil
        thinking = Task {
            await suggest(steer.request)
            isThinking = false
        }
    }

    /// Replaces what to say next and leaves the rest of the advice alone.
    private func suggest(_ request: String) async {
        let before = guidance
        let reply = await converse("\(request) \(askedSoFar) Reply with only the SAY and TERMS lines.") { reply in
            let new = Guidance(reply: reply)
            guard !new.sayNext.isEmpty else { return }
            (self.guidance.sayNext, self.guidance.terms) = (new.sayNext, new.terms)
        }
        if reply == nil { guidance = before }
        if let last = exchanges.indices.last { exchanges[last].guidance = guidance }
    }

    /// Sends a correction or question the interviewer typed, and redoes the feedback on the last answer to match.
    /// Returns false if it could not be sent, so the note can be tried again.
    public func tell(_ note: String) async -> Bool {
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else { return false }
        // Advice may be on its way already. The note should apply to that answer.
        while phase == .running, isThinking { try? await Task.sleep(for: .milliseconds(50)) }
        guard phase == .running else { return false }
        isThinking = true
        problem = nil
        let before = guidance
        let work = Task {
            let message = """
            The interviewer typed this to you; the candidate did not say it: "\(note)"
            Start your reply with a line "NOTE: " that answers the interviewer in 1-2 sentences, such as confirming a \
            correction. Then give the usual sections again for the candidate's last answer. If the note corrects \
            something misheard, use the corrected words from now on and drop any criticism caused by the mistake. If it \
            changes nothing, repeat the sections as they were. This is not another try by the candidate.
            """
            let reply = await converse(message) { self.guidance = Guidance(reply: $0) }
            isThinking = false
            guard let reply else {
                if !Task.isCancelled { guidance = before }
                return false
            }
            if let last = exchanges.indices.last {
                exchanges[last].guidance = guidance
                exchanges[last].reply = reply
                exchanges[last].notes.append(note)
                save()
            }
            return true
        }
        thinking = Task { _ = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() } }
        return await work.value
    }

    private var askedSoFar: String {
        "Planned questions asked so far: \(covered.isEmpty ? "none" : covered.sorted().map(String.init).joined(separator: ", "))."
    }

    /// Sends a message, trying once more after a failure, with the backup AI if there is one. Nil if both tries fail.
    private func converse(_ message: String, show: @escaping (String) -> Void) async -> String? {
        var firstFailure: (name: String, reason: String)?
        while let current = provider {
            do {
                if firstFailure != nil {
                    try await current.start(systemPrompt: InterviewPrompt.system(for: setup, continuing: exchanges))
                }
                let reply = try await streamReply(to: message, from: current, show: show)
                guard !Task.isCancelled else { return nil }
                if let firstFailure, backup != nil {
                    notice = "Switched to \(current.name). \(firstFailure.reason)"
                }
                return reply
            } catch {
                guard !Task.isCancelled else { return nil }
                await current.stop()
                if let replacement = backup { (provider, backup) = (replacement, current) }
                guard let failure = firstFailure else {
                    firstFailure = (current.name, error.localizedDescription)
                    continue
                }
                problem = backup == nil ? error.localizedDescription
                    : "\(failure.name): \(failure.reason) \(current.name): \(error.localizedDescription)"
                return nil
            }
        }
        return nil
    }

    private func streamReply(
        to message: String, from provider: any AIProvider, show: @escaping (String) -> Void
    ) async throws -> String {
        var lastProgress = Date.now
        let work = Task {
            var reply = ""
            var shownAt = Date.distantPast
            var nextShow: Task<Void, Never>?
            defer { nextShow?.cancel() }
            for try await piece in await provider.send(message) {
                reply += piece
                lastProgress = .now
                // Pieces can arrive faster than anyone reads, and redrawing for each one wastes power. The next piece may
                // also be a while away, so this one never waits for it.
                let wait = Self.redrawGap - lastProgress.timeIntervalSince(shownAt)
                if wait <= 0 {
                    shownAt = lastProgress
                    show(reply)
                } else if nextShow == nil {
                    nextShow = Task {
                        try? await Task.sleep(for: .seconds(wait))
                        guard !Task.isCancelled else { return }
                        nextShow = nil
                        shownAt = .now
                        show(reply)
                    }
                }
            }
            try Task.checkCancellation()
            show(reply)
            return reply
        }
        let watchdog = Task {
            while Date.now.timeIntervalSince(lastProgress) < patience { try await Task.sleep(for: .milliseconds(200)) }
            work.cancel()
        }
        defer { watchdog.cancel() }
        do {
            return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
        } catch is CancellationError {
            throw NoReply()
        }
    }

    /// The feedback to give the candidate.
    public var report: String {
        FeedbackReport.markdown(role: setup.role, date: startedAt, exchanges: exchanges, summary: summaryText)
    }

    private func save() {
        guard let archive, !transcript.entries.isEmpty else { return }
        hasNewWords = false
        let text = FeedbackReport.markdown(
            role: setup.role, date: startedAt, exchanges: exchanges, summary: summaryText,
            fullTranscript: transcript)
        guard text != lastSaved else { return }
        do {
            try archive.save(text, as: InterviewArchive.fileName(role: setup.role, date: startedAt))
            lastSaved = text
            saveProblem = nil
        } catch {
            hasNewWords = true
            saveProblem = "This interview is not being saved automatically. \(error.localizedDescription)"
        }
    }

    private func receive(_ event: CallEvent) {
        switch event {
        case .words(let speaker, let update):
            transcript.apply(update, from: speaker)
            hasNewWords = true
            if speaker == .candidate { hasHeardCandidate = true }
        case .talking(.candidate, let time):
            detector.talking(at: time)
            answerTimer.talking(at: time)
        case .talking(.interviewer, let time):
            detector.interviewerTalking(at: time)
        }
    }

    private func checkForFinishedAnswer() {
        let now = Date()
        let lastWords = transcript.entries.last { $0.speaker == .candidate }?.text
        detector.heard(
            unansweredWords: transcript.candidateWords - answeredWords, isQuestion: lastWords?.hasSuffix("?") == true, at: now)
        if !isThinking, !isPaused, detector.isFinished(at: now) { respondNow() }
    }
}
