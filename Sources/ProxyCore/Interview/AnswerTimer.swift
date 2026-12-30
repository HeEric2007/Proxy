import Foundation

/// Adds up how long the candidate has been talking, leaving out the time the interviewer talks.
struct AnswerTimer: Sendable {
    /// Quiet shorter than this is thinking mid-answer, so it counts.
    static let longestPause: TimeInterval = 2

    private(set) var seconds: TimeInterval = 0
    private var lastVoice: Date?

    mutating func talking(at time: Date) {
        if let lastVoice, time > lastVoice, time.timeIntervalSince(lastVoice) < Self.longestPause {
            seconds += time.timeIntervalSince(lastVoice)
        }
        lastVoice = max(lastVoice ?? time, time)
    }

    /// Returns the time so far and starts again from zero.
    mutating func take() -> TimeInterval {
        defer { seconds = 0 }
        return seconds
    }

    /// Puts back time whose answer still has to be sent.
    mutating func putBack(_ time: TimeInterval) { seconds += time }
}

extension TimeInterval {
    /// Such as 1:05.
    public var minutesAndSeconds: String {
        Duration.seconds(self).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 1, roundFractionalSeconds: .down)))
    }
}
