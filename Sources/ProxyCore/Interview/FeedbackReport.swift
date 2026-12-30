import Foundation

/// Collects every critique from the session into a document for the candidate.
public enum FeedbackReport {
    public static func markdown(
        role: String, date: Date = .now, exchanges: [InterviewSession.Exchange],
        summary: String = "", fullTranscript: Transcript? = nil
    ) -> String {
        var parts = ["# Mock interview feedback"]
        let day = date.formatted(date: .long, time: .omitted)
        parts.append(role.isEmpty ? day : "\(role), \(day)")
        parts.append("This feedback was written by AI from a live transcript. Check anything important, "
            + "since words may have been misheard.")
        if !summary.isEmpty { parts.append("## Overall\n\n\(summary)") }
        for (number, exchange) in exchanges.filter({ !$0.transcript.isEmpty }).enumerated() {
            parts.append("## Answer \(number + 1)"
                + (exchange.seconds >= 1 ? " (talked for \(exchange.seconds.minutesAndSeconds))" : ""))
            parts.append(exchange.transcript.split(separator: "\n").map { "> \($0)" }.joined(separator: "\n>\n"))
            parts += exchange.notes.map { "Note from the interviewer: \($0)" }
            let guidance = exchange.guidance
            let sections = [("Incorrect", guidance.incorrect), ("Weak or missing", guidance.weak),
                            ("Compared with last time", guidance.again),
                            ("How to improve", guidance.help), ("A stronger answer", guidance.better)]
            for (title, text) in sections where !text.isEmpty { parts.append("### \(title)\n\n\(text)") }
            if guidance.incorrect.isEmpty && guidance.weak.isEmpty { parts.append("No problems found.") }
        }
        if let entries = fullTranscript?.entries, !entries.isEmpty {
            parts.append("## Full transcript")
            parts += entries.map { "**\($0.speaker == .interviewer ? "Interviewer" : "Candidate"):** \($0.text)" }
        }
        return parts.joined(separator: "\n\n") + "\n"
    }
}
