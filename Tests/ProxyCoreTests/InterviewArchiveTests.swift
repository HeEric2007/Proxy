import Foundation
import Testing
@testable import ProxyCore

@Test func replacesTheSameInterviewAndKeepsNamesSafe() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let archive = InterviewArchive(folder: folder)
    let name = InterviewArchive.fileName(role: "Analyst / M&A: ../x", date: Date(timeIntervalSince1970: 0))
    #expect(!name.contains("/") && !name.contains(":"))
    try archive.save("one", as: name)
    try archive.save("two", as: name)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [name])
    #expect(try String(contentsOf: folder.appending(path: name), encoding: .utf8) == "two")
}
