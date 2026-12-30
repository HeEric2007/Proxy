import Testing
@testable import ProxyCore

@Test func picksOutJargonOnce() {
    let setup = InterviewSetup(role: "ML Engineer", jobListing: "Use PyTorch and AWS daily. PyTorch required.")
    #expect(Vocabulary.terms(in: setup) == ["ML", "PyTorch", "AWS"])
}
