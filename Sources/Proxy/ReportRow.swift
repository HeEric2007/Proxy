import ProxyCore
import SwiftUI
import UniformTypeIdentifiers

/// Saves the feedback from the interview that just ended.
struct ReportRow: View {
    let session: InterviewSession
    @State private var report: ReportFile?

    var body: some View {
        LabeledContent("Feedback on \(session.exchanges.count) answers") {
            Button("Save report…") {
                report = ReportFile(text: FeedbackReport.markdown(
                    role: session.setup.role, exchanges: session.exchanges))
            }
        }
        .fileExporter(
            isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } }),
            document: report, contentType: .plainText, defaultFilename: "Interview feedback.md"
        ) { _ in }
    }
}

struct ReportFile: FileDocument {
    static let readableContentTypes = [UTType.plainText]
    var text: String

    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
