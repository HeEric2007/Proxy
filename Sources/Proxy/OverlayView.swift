import ProxyCore
import SwiftUI

struct OverlayView: View {
    let model: AppModel
    @State private var showsTranscript = false

    private var session: InterviewSession { model.session }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView { content }
            Divider()
            controls
        }
        .background(.regularMaterial)
        .textSelection(.enabled)
    }

    var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let problem = session.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            if !session.hasHeardCandidate { listeningHint }
            if !session.guidance.sayNext.isEmpty { guidance }
            if !session.setup.questions.isEmpty { questions }
            transcript
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .padding(.top, 14)
    }

    private var listeningHint: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Listening. Nothing heard from the candidate yet.")
            Text("If they are already talking, allow Proxy in System Settings > Privacy & Security > "
                + "Screen & System Audio Recording, then start again.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var guidance: some View {
        section("Say next") {
            Text(session.guidance.sayNext).font(.title3.weight(.medium))
        }
        section("What they meant") { Text(session.guidance.meaning) }
        section("Incorrect", color: .red) { bullets(session.guidance.incorrect) }
        section("Weak or missing", color: .orange) { bullets(session.guidance.weak) }
        section("Better answer", color: .green) { Text(session.guidance.better) }
    }

    private var questions: some View {
        section("Your questions") {
            ForEach(Array(session.setup.questions.enumerated()), id: \.offset) { index, question in
                let done = session.covered.contains(index + 1)
                Label(question, systemImage: done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(done ? .secondary : .primary)
                    .accessibilityValue(done ? "Asked" : "Not asked yet")
            }
        }
    }

    private var transcript: some View {
        DisclosureGroup("Transcript", isExpanded: $showsTranscript) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(session.transcript.entries.suffix(12)) { entry in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.speaker == .interviewer ? "You" : "Candidate")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(entry.text)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
        }
        .foregroundStyle(.secondary)
    }

    private var controls: some View {
        HStack {
            Button("Respond now") { session.respondNow() }
                .disabled(session.isThinking)
                .help("Get advice without waiting for a pause (\(HotKey.label))")
            if session.isThinking {
                ProgressView().controlSize(.small).accessibilityLabel("Claude is answering")
            } else {
                Text(HotKey.label).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("End interview", role: .destructive) { Task { await model.stop() } }
        }
        .padding(12)
    }

    private func section(
        _ title: String, color: Color = .secondary, @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(color)
            content()
        }
    }

    @ViewBuilder private func bullets(_ text: String) -> some View {
        if text.isEmpty {
            Text(session.isThinking ? "Checking…" : "Nothing found").foregroundStyle(.secondary)
        } else {
            // Shows bold text and line breaks as the AI wrote them.
            Text((try? AttributedString(
                markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                ?? AttributedString(text))
        }
    }
}
