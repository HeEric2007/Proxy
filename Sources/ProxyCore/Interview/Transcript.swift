import Foundation


/// The conversation so far, ordered by when each person started talking.
public struct Transcript: Sendable, Equatable {
    public struct Entry: Sendable, Equatable, Identifiable {
        public let id: Int
        public let speaker: Speaker
        fileprivate let startedAt: Date
        fileprivate var settled = ""
        fileprivate var changing = ""
        /// How many words the AI has been given. Counted in words because settling can change the punctuation.
        fileprivate var sent = 0
        fileprivate var settledWords = 0
        fileprivate var spokenWords = 0

        public var text: String { raw.trimmingCharacters(in: .whitespaces) }
        fileprivate var raw: String { joined(with: changing) }

        fileprivate func joined(with next: String) -> String {
            settled.isEmpty || next.isEmpty || next.hasPrefix(" ") ? settled + next : settled + " " + next
        }
    }

    public private(set) var entries: [Entry] = []
    /// Words the candidate has said, without the "um"s. Kept up to date here, since counting a long call is slow.
    private(set) var candidateWords = 0
    /// Sounds people make while they think.
    private static let fillers: Set = ["um", "uh", "er", "erm", "hmm", "mm", "mhm"]

    public init() {}

    public mutating func apply(_ update: LiveTranscriber.Update, from speaker: Speaker) {
        guard let index = openEntry(for: speaker, update: update) else { return }
        let before = entries[index].spokenWords
        let words = Self.countWords(in: update.text)
        if update.isFinal {
            entries[index].settled = entries[index].joined(with: update.text)
            entries[index].changing = ""
            entries[index].settledWords += words
            entries[index].spokenWords = entries[index].settledWords
        } else {
            entries[index].changing = update.text
            entries[index].spokenWords = entries[index].settledWords + words
        }
        if speaker == .candidate { candidateWords += entries[index].spokenWords - before }
    }

    private static func countWords(in text: String) -> Int {
        text.split(separator: " ").count {
            !fillers.contains($0.lowercased().trimmingCharacters(in: .punctuationCharacters))
        }
    }

    /// Everything said since the last call, labelled for the AI. Empty if nothing is new.
    public mutating func takeUnsent() -> String {
        var lines: [String] = []
        for index in entries.indices {
            let words = entries[index].raw.split(separator: " ")
            let text = words.dropFirst(entries[index].sent).joined(separator: " ")
            entries[index].sent = words.count
            guard text.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            lines.append("\(entries[index].speaker == .interviewer ? "Interviewer" : "Candidate"): \(text)")
        }
        return lines.joined(separator: "\n")
    }

    /// A speaker keeps their entry until the other person talks, or longer if words are still settling.
    /// Text can arrive late, so entries are placed by when they were said.
    private mutating func openEntry(for speaker: Speaker, update: LiveTranscriber.Update) -> Int? {
        if let index = entries.lastIndex(where: { $0.speaker == speaker }) {
            let wasInterrupted = entries[(index + 1)...].contains { $0.startedAt <= update.spokenAt }
            if !entries[index].changing.isEmpty || !wasInterrupted { return index }
        }
        guard !update.text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let position = entries.firstIndex { $0.startedAt > update.spokenAt } ?? entries.count
        entries.insert(Entry(id: entries.count, speaker: speaker, startedAt: update.spokenAt), at: position)
        return position
    }
}
