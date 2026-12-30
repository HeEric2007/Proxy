import ProxyCore
import SwiftUI
import UniformTypeIdentifiers

struct SetupView: View {
    @Bindable var model: AppModel
    @State private var isImporting = false
    @State private var isDropTarget = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if !model.session.exchanges.isEmpty && model.session.phase == .idle {
                    Section("Last interview") { ReportRow(session: model.session) }
                }
                if hasSavedInterviews {
                    LabeledContent("Interviews are saved on this Mac automatically") {
                        Button("Show in Finder") { NSWorkspace.shared.open(InterviewArchive().folder) }
                    }
                }
                Section("Interview") {
                    TextField("Role", text: $model.role, prompt: Text("e.g. Investment banking analyst"))
                    LabeledContent("Job listing") {
                        Button("Choose PDF…") { isImporting = true }
                    }
                    editor($model.jobListing, height: 110,
                           hint: "Drop the listing here as a PDF (Cmd+P > Save as PDF), or paste its text.")
                    if let problem = model.importProblem {
                        Text(problem).foregroundStyle(.red)
                    }
                }
                Section("Questions you plan to ask, one per line") {
                    editor($model.questions, height: 110, hint: "e.g. What is WACC?")
                }
                Section("AI") {
                    Picker("Connect with", selection: $model.ai) {
                        ForEach(AIChoice.allCases) { Text($0.title).tag($0) }
                    }
                    Text(model.ai.explanation).font(.callout).foregroundStyle(.secondary)
                    if model.ai == .claudeKey {
                        SecureField("API key", text: $model.apiKey)
                    }
                    if model.ai != .chatGPTPlan {
                        Picker("Model", selection: $model.model) {
                            ForEach(ModelChoice.allCases) { Text($0.title).tag($0) }
                        }
                    }
                    Toggle(isOn: $model.usesBackup) {
                        Text("Switch to \(model.backup.title) if it stops working")
                        Text("The interview is sent there only if that happens.")
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            footer
        }
        .frame(minWidth: 520, minHeight: 620)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            model.importListing(from: url)
            return model.importProblem == nil
        } isTargeted: { isDropTarget = $0 }
        .overlay {
            if isDropTarget { Rectangle().strokeBorder(.tint, lineWidth: 3).allowsHitTesting(false) }
        }
        .onChange(of: model.jobListing) { _, text in
            // Text boxes turn a dropped file into its path, so read the file instead.
            let path = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard path.hasPrefix("/") || path.hasPrefix("file://"), path.lowercased().hasSuffix(".pdf") else { return }
            if let url = path.hasPrefix("/") ? URL(filePath: path) : URL(string: path) { model.importListing(from: url) }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.pdf]) { result in
            if case .success(let url) = result { model.importListing(from: url) }
        }
    }

    private var hasSavedInterviews: Bool {
        model.session.phase == .idle && FileManager.default.fileExists(atPath: InterviewArchive().folder.path)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.session.phase == .idle, let problem = model.session.problem {
                Text(problem).foregroundStyle(.red)
            }
            HStack {
                Text("Make sure everyone on the call has agreed to this. Wear headphones.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                if model.session.phase == .running {
                    Button("End interview") { Task { await model.stop() } }
                } else {
                    Button(model.session.phase == .starting ? "Starting…" : "Start interview") {
                        Task { await model.start() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canStart)
                }
            }
        }
        .padding(14)
    }

    private func editor(_ text: Binding<String>, height: CGFloat, hint: String) -> some View {
        TextEditor(text: text)
            .font(.body)
            .scrollContentBackground(.hidden)
            .frame(height: height)
            .overlay(alignment: .topLeading) {
                if text.wrappedValue.isEmpty {
                    Text(hint).foregroundStyle(.tertiary).padding(.leading, 5).allowsHitTesting(false)
                }
            }
    }
}
