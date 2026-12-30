import AppKit
import Testing
@testable import ProxyCore

@Test func readsTextFromAPDF() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
    defer { try? FileManager.default.removeItem(at: url) }
    var page = CGRect(x: 0, y: 0, width: 400, height: 200)
    let context = try #require(CGContext(url as CFURL, mediaBox: &page, nil))
    context.beginPDFPage(nil)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    ("Investment Banking Analyst" as NSString).draw(
        at: NSPoint(x: 20, y: 100), withAttributes: [.font: NSFont.systemFont(ofSize: 14)])
    context.endPDFPage()
    context.closePDF()
    #expect(try DocumentImporter.text(from: url).contains("Investment Banking Analyst"))
}

@Test func rejectsFilesThatAreNotPDFs() {
    #expect(throws: DocumentImporter.Failure.self) {
        try DocumentImporter.text(from: URL(filePath: "/etc/hosts"))
    }
}
