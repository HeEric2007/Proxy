import Foundation

/// Keeps a copy of each interview on this Mac as it happens, so a crash or a forgotten save loses nothing.
public struct InterviewArchive: Sendable {
    public let folder: URL

    public init(folder: URL = URL.applicationSupportDirectory.appending(path: "Proxy/Interviews")) {
        self.folder = folder
    }

    /// A readable file name that sorts by date, such as "2027-01-05 14.30 Analyst.md".
    public static func fileName(role: String, date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let unsafe = CharacterSet(charactersIn: "/:\\").union(.newlines).union(.controlCharacters)
        let name = role.components(separatedBy: unsafe).joined(separator: " ").prefix(60)
        return [format.string(from: date), name.trimmingCharacters(in: .whitespaces)]
            .filter { !$0.isEmpty }.joined(separator: " ") + ".md"
    }

    public func save(_ text: String, as name: String) throws {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Data(text.utf8).write(to: folder.appending(path: name), options: .atomic)
    }
}
