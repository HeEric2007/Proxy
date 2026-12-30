import Foundation
import PDFKit

/// Reads the text of a PDF, such as a job listing saved with Cmd+P or a resume.
public enum DocumentImporter {
    public enum Failure: LocalizedError {
        case unreadable
        case noText

        public var errorDescription: String? {
            switch self {
            case .unreadable: "That file could not be opened as a PDF."
            case .noText: "That PDF has no readable text. Paste the text instead."
            }
        }
    }

    /// Plenty for a listing or resume. Printed web pages can run on much longer.
    public static let characterLimit = 40_000

    public static func text(from url: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let document = PDFDocument(url: url) else { throw Failure.unreadable }
        let text = tidy(document.string ?? "")
        guard !text.isEmpty else { throw Failure.noText }
        return text
    }

    static func tidy(_ text: String) -> String {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return String(lines.joined(separator: "\n").prefix(characterLimit))
    }
}
