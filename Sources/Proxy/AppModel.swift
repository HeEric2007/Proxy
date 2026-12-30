import AppKit
import Observation
import ProxyCore

/// Which AI to use, and how it is paid for.
enum AIChoice: String, CaseIterable, Identifiable {
    case claudePlan
    case chatGPTPlan
    case claudeKey

    var id: Self { self }
    var title: String {
        switch self {
        case .claudePlan: "Claude plan"
        case .chatGPTPlan: "ChatGPT plan"
        case .claudeKey: "Claude API key"
        }
    }
    var explanation: String {
        switch self {
        case .claudePlan: "Uses the Claude Code login on this Mac. Counts toward your plan's limits, with no extra charge."
        case .chatGPTPlan:
            "Uses the Codex login on this Mac and your plan's usual model. Counts toward your plan's limits, with no extra charge."
        case .claudeKey: "Pay as you go. The key is stored in this Mac's Keychain."
        }
    }
}

enum ModelChoice: String, CaseIterable, Identifiable {
    case sonnet = "claude-sonnet-5-6"
    case haiku = "claude-haiku-5-5"
    case opus = "claude-opus-5-6"

    var id: Self { self }
    var title: String {
        switch self {
        case .sonnet: "Sonnet 5.6"
        case .haiku: "Haiku 5.5 (lightest)"
        case .opus: "Opus 5.6 (uses the most)"
        }
    }
}

@MainActor @Observable
final class AppModel {
    var role: String { didSet { defaults.set(role, forKey: "role") } }
    var jobListing: String { didSet { defaults.set(jobListing, forKey: "jobListing") } }
    var resume: String { didSet { defaults.set(resume, forKey: "resume") } }
    var questions: String { didSet { defaults.set(questions, forKey: "questions") } }
    /// What a good answer covers, for each suggested question.
    var questionNotes: [String: String] { didSet { defaults.set(questionNotes, forKey: "questionNotes") } }
    private(set) var isWritingQuestions = false
    private(set) var questionProblem: String?
    var ai: AIChoice { didSet { defaults.set(ai.rawValue, forKey: "ai") } }
    var model: ModelChoice { didSet { defaults.set(model.rawValue, forKey: "model") } }
    var usesBackup: Bool { didSet { defaults.set(usesBackup, forKey: "usesBackup") } }
    var apiKey: String

    #if DEBUG
    let session = DemoListener.isRequested ? InterviewSession(listener: DemoListener())
        : InterviewSession(archive: InterviewArchive())
    #else
    let session = InterviewSession(archive: InterviewArchive())
    #endif

    let soundCheck = SoundCheck()

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let keychain = KeychainStore()
    @ObservationIgnored private lazy var overlay = OverlayController(model: self)
    @ObservationIgnored private var hotKey: HotKey?

    init() {
        let defaults = UserDefaults.standard
        role = defaults.string(forKey: "role") ?? ""
        jobListing = defaults.string(forKey: "jobListing") ?? ""
        resume = defaults.string(forKey: "resume") ?? ""
        questions = defaults.string(forKey: "questions") ?? ""
        questionNotes = defaults.dictionary(forKey: "questionNotes") as? [String: String] ?? [:]
        ai = defaults.string(forKey: "ai").flatMap(AIChoice.init) ?? .claudePlan
        model = defaults.string(forKey: "model").flatMap(ModelChoice.init) ?? .sonnet
        usesBackup = defaults.object(forKey: "usesBackup") as? Bool ?? true
        apiKey = keychain.read() ?? ""
    }

    var setup: InterviewSetup {
        let list = questions.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return InterviewSetup(
            role: role.trimmingCharacters(in: .whitespacesAndNewlines), jobListing: jobListing,
            questions: list, resume: resume)
    }

    var canStart: Bool {
        session.phase == .idle && !setup.role.isEmpty && (ai != .claudeKey || !apiKey.isEmpty)
    }

    /// Always a plan, so switching never costs extra.
    var backup: AIChoice { ai == .chatGPTPlan ? .claudePlan : .chatGPTPlan }

    private func provider(for choice: AIChoice) -> any AIProvider {
        switch choice {
        case .claudePlan:
            return ClaudeCodeProvider(model: model.rawValue)
        case .chatGPTPlan:
            return CodexProvider()
        case .claudeKey:
            keychain.save(apiKey)
            return AnthropicAPIProvider(key: apiKey, model: model.rawValue)
        }
    }

    /// The chosen AI, then the backup if it is turned on.
    private var providers: [any AIProvider] {
        [provider(for: ai)] + (usesBackup ? [provider(for: backup)] : [])
    }

    var canWriteQuestions: Bool {
        !isWritingQuestions && session.phase == .idle && (ai != .claudeKey || !apiKey.isEmpty)
            && !(setup.role.isEmpty && jobListing.isEmpty)
    }

    /// Adds suggestions below whatever is already in the list.
    func writeQuestions() async {
        guard canWriteQuestions else { return }
        isWritingQuestions = true
        questionProblem = nil
        defer { isWritingQuestions = false }
        do {
            let reply = try await oneAnswer(
                to: QuestionWriter.request, systemPrompt: QuestionWriter.systemPrompt(for: setup), from: providers)
            let written = QuestionWriter.parse(reply)
            guard !written.isEmpty else {
                questionProblem = "The AI did not return any questions. Try again."
                return
            }
            questions = (setup.questions + written.map(\.text)).joined(separator: "\n")
            for question in written where !question.goodAnswer.isEmpty { questionNotes[question.text] = question.goodAnswer }
        } catch {
            questionProblem = error.localizedDescription
        }
    }

    func start() async {
        await soundCheck.stop()
        await session.start(setup: setup, provider: provider(for: ai), backup: usesBackup ? provider(for: backup) : nil)
        guard session.phase == .running else { return }
        overlay.show()
        hotKey = HotKey { [weak self] in self?.session.respondNow() }
    }

    func stop() async {
        hotKey = nil
        overlay.hide()
        await session.stop()
        // The feedback report is waiting in the setup window.
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        await writeSummary()
    }

    func writeSummary() async { await session.writeSummary(using: providers) }
}
