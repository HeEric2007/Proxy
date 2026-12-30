import Testing
@testable import ProxyCore

@Test func promptIncludesTheSetup() {
    let prompt = InterviewPrompt.system(for: InterviewSetup(
        role: "Analyst", jobListing: "Must know DCF.", questions: ["Why banking?", "What is WACC?"],
        resume: "Intern at Acme"))
    #expect(prompt.contains("Role: Analyst"))
    #expect(prompt.contains("2. What is WACC?"))
    #expect(prompt.contains("Must know DCF."))
    #expect(prompt.contains("Intern at Acme"))
}
