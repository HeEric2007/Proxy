import Foundation

/// Decides when the candidate has finished an answer.
public struct TurnDetector: Sendable {
    /// Silence that counts as "finished", in seconds.
    public var pause: TimeInterval
    /// Shorter remarks like "yeah, sure" do not need a response.
    public var minimumWords: Int

    private var lastHeard: Date?
    private var words = 0

    public init(pause: TimeInterval = 2, minimumWords: Int = 6) {
        self.pause = pause
        self.minimumWords = minimumWords
    }

    /// Pass the number of candidate words not yet answered. Unchanged counts mean silence.
    public mutating func heard(unansweredWords: Int, at time: Date) {
        guard unansweredWords != words else { return }
        words = unansweredWords
        lastHeard = time
    }

    public func isFinished(at time: Date) -> Bool {
        guard let lastHeard, words >= minimumWords else { return false }
        return time.timeIntervalSince(lastHeard) >= pause
    }

    public mutating func reset() {
        lastHeard = nil
        words = 0
    }
}
