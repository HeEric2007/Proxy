import Foundation

/// Looks across the whole interview for what to keep doing and what to practice.
public enum SummaryWriter {
    public static func systemPrompt(role: String) -> String {
        """
        You review a finished practice interview for \(role.isEmpty ? "a job" : "this role: \(role)"). Write to the \
        candidate as "you", honestly and kindly, in plain sentences. You get each answer with the feedback already given.

        Look for patterns across answers instead of repeating the feedback. The words came from live speech \
        recognition, so do not criticise odd wording that could be a mishearing. Never invent anything they did not say. \
        If there are only one or two answers, say less.

        Reply in exactly this format, with no other text:
        ### Strengths
        Up to 3 bullets starting with "- ", each naming something specific they said.
        ### Repeated mistakes
        Up to 3 bullets starting with "- ". Write "None stood out." if there are none.
        ### Practice next
        Up to 3 numbered items, most useful first, each with one concrete way to practice it.
        """
    }

    static func message(for exchanges: [InterviewSession.Exchange]) -> String {
        exchanges.filter { !$0.transcript.isEmpty }
            .map { "\(([$0.transcript] + $0.notes.map { "(The interviewer noted: \($0))" }).joined(separator: "\n"))\n(They talked for \(Int($0.seconds)) seconds.)\n\nFeedback:\n\($0.reply)" }.joined(separator: "\n\n---\n\n")
    }
}
