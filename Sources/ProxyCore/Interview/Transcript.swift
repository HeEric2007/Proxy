import Foundation


/// The conversation so far, ordered by when each person started talking.
public struct Transcript: Sendable, Equatable {
    public struct Entry: Sendable, Equatable, Identifiable {
        public let id: Int
        public let speaker: Speaker
        fileprivate var settled = ""
        fileprivate var changing = ""
        fileprivate var sent = 0

        public var text: String { (settled + changing).trimmingCharacters(in: .whitespaces) }
        fileprivate var raw: String { settled + changing }
    }

    public private(set) var entries: [Entry] = []

    public init() {}

    public mutating func apply(_ update: LiveTranscriber.Update, from speaker: Speaker) {
        guard let index = openEntry(for: speaker, text: update.text) else { return }
        if update.isFinal {
            entries[index].settled += update.text
            entries[index].changing = ""
        } else {
            entries[index].changing = update.text
        }
    }

    /// Everything said since the last call, labelled for the AI. Empty if nothing is new.
    public mutating func takeUnsent() -> String {
        var lines: [String] = []
        for index in entries.indices {
            let raw = entries[index].raw
            let text = raw.dropFirst(entries[index].sent).trimmingCharacters(in: .whitespaces)
            entries[index].sent = raw.count
            guard !text.isEmpty else { continue }
            lines.append("\(entries[index].speaker == .interviewer ? "Interviewer" : "Candidate"): \(text)")
        }
        return lines.joined(separator: "\n")
    }

    /// A speaker keeps their entry until the other person starts, or longer if words are still settling.
    private mutating func openEntry(for speaker: Speaker, text: String) -> Int? {
        if let index = entries.lastIndex(where: { $0.speaker == speaker }),
           index == entries.count - 1 || !entries[index].changing.isEmpty {
            return index
        }
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        entries.append(Entry(id: entries.count, speaker: speaker))
        return entries.count - 1
    }
}
