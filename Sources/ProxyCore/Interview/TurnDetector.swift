import Foundation

/// Decides when the candidate has finished an answer.
public struct TurnDetector: Sendable {
    /// Silence that counts as "finished", in seconds.
    public var pause: TimeInterval
    /// Shorter remarks like "yeah, sure" do not need a response.
    public var minimumWords: Int
    /// Questions need an answer even when they are short, like "What's the salary?"
    private static let minimumQuestionWords = 3

    /// Silence after a short answer, like "I don't know". Longer, in case it was only a remark.
    private static let shortAnswerPause: TimeInterval = 4

    private var lastVoice: Date?
    private var lastInterviewerVoice: Date?
    private var lastNewWords: Date?
    private var words = 0
    private var isQuestion = false

    public init(pause: TimeInterval = 2, minimumWords: Int = 6) {
        self.pause = pause
        self.minimumWords = minimumWords
    }

    /// Records that the candidate was making sound, even if the words are not ready yet.
    public mutating func talking(at time: Date) {
        lastVoice = max(lastVoice ?? time, time)
    }

    /// Records that the interviewer was making sound.
    public mutating func interviewerTalking(at time: Date) {
        lastInterviewerVoice = max(lastInterviewerVoice ?? time, time)
    }

    /// Pass the number of candidate words not yet answered, and whether they end in a question.
    public mutating func heard(unansweredWords: Int, isQuestion: Bool = false, at time: Date) {
        self.isQuestion = isQuestion
        guard unansweredWords != words else { return }
        words = unansweredWords
        lastNewWords = time
    }

    public func isFinished(at time: Date) -> Bool {
        guard let lastNewWords, words > 0 else { return false }
        guard words >= (isQuestion ? min(Self.minimumQuestionWords, minimumWords) : minimumWords) else {
            // Saying "yeah" while the interviewer talks is not an answer.
            let last = max(lastNewWords, lastVoice ?? lastNewWords)
            if let lastInterviewerVoice, lastInterviewerVoice > lastVoice ?? lastNewWords { return false }
            return time.timeIntervalSince(last) >= Self.shortAnswerPause
        }
        let sinceWords = time.timeIntervalSince(lastNewWords)
        // Constant background sound can hide the pause, so a long gap in the words counts too.
        guard let lastVoice, sinceWords < pause * 4 else { return sinceWords >= pause }
        return time.timeIntervalSince(lastVoice) >= pause
    }

    public mutating func reset() {
        lastNewWords = nil
        words = 0
    }
}
