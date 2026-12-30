import Foundation
import Testing
@testable import ProxyCore

private let start = Date(timeIntervalSince1970: 0)

@Test func waitsForThePauseAfterTheLastWord() {
    var detector = TurnDetector(pause: 2, minimumWords: 3)
    detector.heard(unansweredWords: 5, at: start)
    detector.heard(unansweredWords: 9, at: start + 1.5)
    #expect(!detector.isFinished(at: start + 3))
    #expect(detector.isFinished(at: start + 3.5))
}

@Test func ignoresShortRemarksAndResets() {
    var detector = TurnDetector(pause: 2, minimumWords: 3)
    detector.heard(unansweredWords: 2, at: start)
    #expect(!detector.isFinished(at: start + 60))
    detector.heard(unansweredWords: 8, at: start + 60)
    detector.reset()
    #expect(!detector.isFinished(at: start + 120))
}

@Test func keepsWaitingWhileTheCandidateIsStillTalking() {
    var detector = TurnDetector(pause: 2, minimumWords: 3)
    detector.heard(unansweredWords: 8, at: start + 1)
    detector.talking(at: start + 4)
    #expect(!detector.isFinished(at: start + 5))
    #expect(detector.isFinished(at: start + 6))
    // Music or noise never stops, but no new words have arrived for a long time.
    detector.talking(at: start + 9)
    #expect(detector.isFinished(at: start + 9.1))
}
