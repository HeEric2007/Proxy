import ProxyCore
import SwiftUI
import UniformTypeIdentifiers

/// Saves the feedback from the interview that just ended.
struct ReportRow: View {
    let model: AppModel
    @State private var report: ReportFile?

    private var session: InterviewSession { model.session }

    var body: some View {
        LabeledContent("Feedback on \(session.exchanges.count) answers") {
            Button("Save report…") {
                report = ReportFile(text: session.report)
            }
        }
        .fileExporter(
            isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } }),
            document: report, contentType: .plainText, defaultFilename: "Interview feedback.md"
        ) { _ in }
        switch session.summary {
        case .none:
            EmptyView()
        case .writing:
            HStack {
                ProgressView().controlSize(.small)
                Text("Writing the overall summary…").foregroundStyle(.secondary)
            }
        case .ready(let text):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(text.split(separator: "\n").enumerated()), id: \.offset) { _, line in
                    if line.hasPrefix("#") {
                        Text(line.drop { $0 == "#" || $0 == " " }).font(.headline).padding(.top, 4)
                    } else {
                        Text((try? AttributedString(markdown: line.hasPrefix("- ") ? "• " + line.dropFirst(2) : String(line)))
                            ?? AttributedString(line))
                    }
                }
            }
            .textSelection(.enabled)
        case .failed(let problem):
            LabeledContent("The overall summary could not be written. \(problem)") {
                Button("Try again") { Task { await model.writeSummary() } }
            }
        }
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
