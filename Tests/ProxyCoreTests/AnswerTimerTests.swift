import Foundation
import Testing
@testable import ProxyCore

@Test func timesOnlyTheCandidateTalking() {
    var timer = AnswerTimer()
    let start = Date.now
    for second in [0.0, 1, 2, 3.5] { timer.talking(at: start + second) }
    // The interviewer talks for 20 seconds, then the candidate goes on.
    for second in [23.5, 24.5] { timer.talking(at: start + second) }
    #expect(abs(timer.seconds - 4.5) < 0.001)

    let taken = timer.take()
    #expect(timer.seconds == 0)
    timer.putBack(taken)
    #expect(abs(timer.seconds - 4.5) < 0.001)
    #expect(65.9.minutesAndSeconds == "1:05")
}
