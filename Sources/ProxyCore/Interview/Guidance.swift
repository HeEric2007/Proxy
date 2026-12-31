import Foundation

/// The AI's advice after an answer. It can be parsed from a half-finished reply while it streams in.
public struct Guidance: Sendable, Equatable {
    /// The AI's reply to a note the interviewer typed.
    public var note = ""
    /// An answer to something the candidate asked the interviewer.
    public var reply = ""
    public var sayNext = ""
    /// How another try at a question compares with the one before.
    public var again = ""
    /// Something the interviewer can read out to help the candidate improve this answer.
    public var help = ""
    /// How to pronounce the jargon in what to say, and what it means.
    public var terms = ""
    public var meaning = ""
    public var incorrect = ""
    public var weak = ""
    public var better = ""
    /// Numbers of the planned questions asked so far, starting at 1.
    public var covered: Set<Int> = []

    public init() {}

    /// The AI sometimes leaves a section out, which must not hide the others.
    public var hasFeedback: Bool { ![meaning, incorrect, weak, again, help, better].allSatisfy(\.isEmpty) }

    public init(reply: String) {
        var sections: [String: String] = [:]
        var current: String?
        for line in reply.components(separatedBy: .newlines) {
            if let (tag, rest) = Self.heading(in: line) {
                current = tag
                sections[tag] = rest
            } else if let tag = current {
                sections[tag, default: ""] += "\n" + line
            }
        }
        func section(_ tag: String) -> String {
            (sections[tag] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func optional(_ tag: String) -> String {
            let text = section(tag)
            let bare = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".-* "))
            return bare == "none" ? "" : text
        }
        note = optional("NOTE")
        self.reply = optional("REPLY")
        sayNext = section("SAY")
        again = optional("AGAIN")
        help = optional("HELP")
        terms = optional("TERMS")
        meaning = section("MEANT")
        incorrect = optional("WRONG")
        weak = optional("WEAK")
        better = optional("BETTER")
        covered = Set(section("COVERED").split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) })
    }

    private static let tags = ["NOTE", "REPLY", "SAY", "TERMS", "MEANT", "WRONG", "WEAK", "AGAIN", "HELP", "BETTER", "COVERED"]

    private static func heading(in line: String) -> (String, String)? {
        let bare = line.trimmingCharacters(in: CharacterSet(charactersIn: "*# "))
        for tag in tags where bare.hasPrefix(tag) {
            let rest = bare.dropFirst(tag.count).drop { $0 == "*" }
            guard rest.first == ":" else { continue }
            return (tag, rest.dropFirst().trimmingCharacters(in: CharacterSet(charactersIn: "* ")))
        }
        return nil
    }
}
