import Testing
@testable import ProxyCore

@Test func reportListsEachAnswerAndSkipsEmptyOnes() {
    var guidance = Guidance()
    guidance.incorrect = "- Levered should be unlevered. (sure)"
    guidance.help = "Match the cash to the rate."
    let report = FeedbackReport.markdown(role: "Analyst", exchanges: [
        .init(id: 0, transcript: "", guidance: Guidance()),
        .init(id: 1, transcript: "Interviewer: What is WACC?\nCandidate: A rate.", guidance: guidance),
    ])
    #expect(report.contains("## Answer 1"))
    #expect(!report.contains("## Answer 2"))
    #expect(report.contains("> Candidate: A rate."))
    #expect(report.contains("### Incorrect\n\n- Levered should be unlevered."))
    #expect(report.contains("### How to improve\n\nMatch the cash to the rate."))
    #expect(!report.contains("### Weak"))
}
