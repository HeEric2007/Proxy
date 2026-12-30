import Testing
@testable import ProxyCore

private func partial(_ text: String) -> LiveTranscriber.Update { .init(text: text, isFinal: false) }
private func final(_ text: String) -> LiveTranscriber.Update { .init(text: text, isFinal: true) }

@Test func finalTextReplacesChangingText() {
    var transcript = Transcript()
    transcript.apply(partial("what is whack"), from: .interviewer)
    transcript.apply(final("What is WACC?"), from: .interviewer)
    #expect(transcript.entries.map(\.text) == ["What is WACC?"])
}

@Test func lateFinalStaysInFrontOfTheReply() {
    var transcript = Transcript()
    transcript.apply(partial("what is wacc"), from: .interviewer)
    transcript.apply(partial("it is"), from: .candidate)
    transcript.apply(final("What is WACC?"), from: .interviewer)
    transcript.apply(final("It is a blended rate."), from: .candidate)
    #expect(transcript.takeUnsent() == "Interviewer: What is WACC?\nCandidate: It is a blended rate.")
}

@Test func onlySendsWhatIsNew() {
    var transcript = Transcript()
    transcript.apply(final("First part."), from: .candidate)
    #expect(transcript.takeUnsent() == "Candidate: First part.")
    #expect(transcript.takeUnsent().isEmpty)
    transcript.apply(final(" Second part."), from: .candidate)
    #expect(transcript.takeUnsent() == "Candidate: Second part.")
}
