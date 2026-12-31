import Foundation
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

@Test func ordersByWhenWordsWereSaidNotWhenTheyArrived() {
    var transcript = Transcript()
    let start = Date.now
    transcript.apply(.init(text: "A blended rate.", isFinal: true, spokenAt: start + 5), from: .candidate)
    transcript.apply(.init(text: "What is WACC?", isFinal: true, spokenAt: start + 1), from: .interviewer)
    #expect(transcript.takeUnsent() == "Interviewer: What is WACC?\nCandidate: A blended rate.")
    transcript.apply(.init(text: "Which cash flow?", isFinal: true, spokenAt: start + 9), from: .interviewer)
    #expect(transcript.takeUnsent() == "Interviewer: Which cash flow?")
    #expect(transcript.entries.count == 3)
}

@Test func countsTheCandidatesWordsAsTheyChange() {
    var transcript = Transcript()
    func hear(_ text: String, final: Bool = false, from speaker: Speaker = .candidate) {
        transcript.apply(.init(text: text, isFinal: final), from: speaker)
    }
    hear("What is WACC?", final: true, from: .interviewer)
    #expect(transcript.candidateWords == 0)
    hear("Um, it")
    #expect(transcript.candidateWords == 1)
    hear("Um, it is the")
    #expect(transcript.candidateWords == 3)
    hear("Um, it's the blended", final: true)
    #expect(transcript.candidateWords == 3)
    hear(" cost, uh, of")
    #expect(transcript.candidateWords == 5)
    hear("")
    #expect(transcript.candidateWords == 3)
}
