import Testing
@testable import ProxyCore

@Test func speakersHaveStableRawValues() {
    #expect(Speaker.interviewer.rawValue == "interviewer")
    #expect(Speaker.candidate.rawValue == "candidate")
}
