import ProxyCore
import SwiftUI

struct SetupView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if !model.session.exchanges.isEmpty && model.session.phase == .idle {
                    Section("Last interview") { ReportRow(model: model) }
                }
                if hasSavedInterviews {
                    LabeledContent("Interviews are saved on this Mac automatically") {
                        Button("Show in Finder") { NSWorkspace.shared.open(InterviewArchive().folder) }
                    }
                }
                Section("Interview") {
                    TextField("Role", text: $model.role, prompt: Text("e.g. Investment banking analyst"))
                    DocumentField(
                        title: "Job listing", hint: "Drop a PDF here (Cmd+P > Save as PDF), or paste the text.",
                        text: $model.jobListing)
                    DocumentField(
                        title: "Candidate's resume (optional)", hint: "Drop a PDF here, or paste the text.",
                        text: $model.resume)
                }
                Section("Questions you plan to ask, one per line") {
                    HintedEditor(text: $model.questions, hint: "e.g. What is WACC?")
                    HStack {
                        Button(model.isWritingQuestions ? "Writing questions…" : "Suggest questions", systemImage: "sparkles") {
                            Task { await model.writeQuestions() }
                        }
                        .disabled(!model.canWriteQuestions)
                        if model.isWritingQuestions { ProgressView().controlSize(.small) }
                        Spacer()
                        Text("Based on the role, listing and resume").font(.callout).foregroundStyle(.secondary)
                    }
                    if let problem = model.questionProblem { Text(problem).foregroundStyle(.red) }
                    if model.setup.questions.contains(where: { model.questionNotes[$0] != nil }) {
                        DisclosureGroup("What good answers cover") {
                            ForEach(model.setup.questions, id: \.self) { question in
                                if let note = model.questionNotes[question] {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(question)
                                        Text(note).font(.callout).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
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
                if model.session.phase == .idle {
                    Section("Sound check") { SoundCheckView(check: model.soundCheck) }
                }
            }
            .formStyle(.grouped)
            Divider()
            footer
        }
        .frame(minWidth: 520, minHeight: 620)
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
}
