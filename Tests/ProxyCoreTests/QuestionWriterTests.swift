import Foundation
import Testing
@testable import ProxyCore

@Test func readsQuestionsAndNotes() {
    let questions = QuestionWriter.parse("""
    Here you go:
    **Q:** Tell me about yourself.
    GOOD: A short story that ends at this role.

    Q: What is WACC?
    Q: Walk me through a DCF.
    GOOD: Forecast cash, discount it.
    """)
    #expect(questions.map(\.text) == ["Tell me about yourself.", "What is WACC?", "Walk me through a DCF."])
    #expect(questions.map(\.goodAnswer) == ["A short story that ends at this role.", "", "Forecast cash, discount it."])
}

/// Uses the real Claude login: PROXY_LIVE=1 scripts/test.sh --filter liveQuestions
@Test(.enabled(if: ProcessInfo.processInfo.environment["PROXY_LIVE"] == "1"), .timeLimit(.minutes(1)))
func liveQuestionsFitTheListing() async throws {
    let setup = InterviewSetup(
        role: "Investment banking analyst", jobListing: "Build DCF and LBO models. Knowledge of GAAP accounting.",
        questions: ["What is WACC?"], resume: "Treasurer of the university sailing club, managed a $12,000 budget.")
    let reply = try await oneAnswer(
        to: QuestionWriter.request, systemPrompt: QuestionWriter.systemPrompt(for: setup), from: [ClaudeCodeProvider()])
    print(reply)
    let questions = QuestionWriter.parse(reply)
    #expect(questions.count == 8)
    #expect(questions.allSatisfy { !$0.goodAnswer.isEmpty })
    #expect(reply.lowercased().contains("sailing"))
}
