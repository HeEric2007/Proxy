import ProxyCore
import SwiftUI

struct OverlayView: View {
    let model: AppModel
    @State private var note = ""
    @State private var isSending = false
    /// Shows only what the interviewer has to say, in larger text.
    @AppStorage("simpleView") private var isSimple = false
    private var sayFont: Font { (isSimple ? Font.title : .title3).weight(.medium) }
    /// The earlier answer being looked at, or nil to follow the call.
    @State private var lookingBackAt: Int?

    private var session: InterviewSession { model.session }
    private var shown: Guidance { lookingBackAt.map { session.exchanges[$0].guidance } ?? session.guidance }
    /// Counts the reply still arriving as an answer too.
    private var answerCount: Int { session.exchanges.count + (session.isOnNewAnswer && !session.guidance.sayNext.isEmpty ? 1 : 0) }
    private var isArriving: Bool { lookingBackAt == nil && session.isThinking }

    var body: some View {
        VStack(spacing: 0) {
            StatusLine(session: session)
            Divider()
            // Without clipping, scrolled advice covers the status line.
            ScrollView { content }.clipped()
            Divider()
            noteField
            controls
        }
        .ignoresSafeArea(edges: .top)
        .background(.regularMaterial)
        .textSelection(.enabled)
    }

    var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let problem = session.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            if let notice = session.notice {
                Label(notice, systemImage: "arrow.triangle.2.circlepath").font(.callout).foregroundStyle(.secondary)
            }
            if let problem = session.saveProblem { Text(problem).font(.callout).foregroundStyle(.orange) }
            if !session.guidance.sayNext.isEmpty || !session.guidance.reply.isEmpty || session.picked != nil {
                guidance
            }
            if !session.isPaused && !session.hasHeardCandidate { silenceHint }
            if !session.setup.questions.isEmpty { questions }
            if !isSimple { TranscriptSection(session: session) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
    }

    /// Waits a while, since nobody has done anything wrong if the interview has only just started.
    private var silenceHint: some View {
        TimelineView(.periodic(from: session.startedAt, by: 5)) { context in
            if context.date.timeIntervalSince(session.startedAt) >= 30 {
                Text("Nothing heard from the candidate yet. If they are already talking, allow Proxy in System Settings > "
                    + "Privacy & Security > Screen & System Audio Recording, then start again.")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder private var guidance: some View {
        if !shown.reply.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("They asked you something. You could answer").font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(shown.reply).font(sayFont).fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.purple.opacity(0.2), in: .rect(cornerRadius: 12))
        }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(lookingBackAt != nil ? "Suggested then" : pickedQuestion != nil ? "Say next (your pick)" : "Say next").font(.subheadline.weight(.semibold))
                Spacer()
                if answerCount > 1 { answerPicker }
            }
            .foregroundStyle(.secondary)
            Text(pickedQuestion ?? shown.sayNext).font(sayFont).fixedSize(horizontal: false, vertical: true)
            let terms = pickedQuestion == nil ? shown.terms : session.pickedTerms
            if !terms.isEmpty {
                bullets(terms).font(.callout).foregroundStyle(.secondary)
            }
            if lookingBackAt == nil {
                HStack {
                    steerButton("Move on", .moveOn, help: "Go to your next question")
                    steerButton("Easier", .easier, help: "Suggest an easier question instead")
                    steerButton("Harder", .harder, help: "Suggest a harder question instead")
                }
                .padding(.top, 4)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.tint.opacity(0.16), in: .rect(cornerRadius: 12))
        if shown.hasFeedback { details }
    }

    @ViewBuilder private var details: some View {
        if isSimple {
            tip
            if !shown.incorrect.isEmpty {
                Label("Part of that was incorrect. Open the full view to see what.", systemImage: "exclamationmark.circle")
                    .foregroundStyle(.red)
            }
        } else {
            feedback
        }
    }

    @ViewBuilder private var tip: some View {
        if !shown.again.isEmpty { section("Compared with last time", color: .blue) { Text(shown.again) } }
        if !shown.help.isEmpty { section("Or, to help them try again, say", color: .green) { Text(shown.help) } }
    }

    @ViewBuilder private var feedback: some View {
        if !shown.meaning.isEmpty {
            section("In plain English" + (talkedFor.map { " · talked for \($0)" } ?? "")) { Text(shown.meaning) }
        }
        // Asking the interviewer something is not an answer to mark.
        if shown.reply.isEmpty || !shown.incorrect.isEmpty {
            section("Incorrect", color: .red) { bullets(shown.incorrect) }
        }
        if shown.reply.isEmpty || !shown.weak.isEmpty {
            section("Weak or missing", color: .orange) { bullets(shown.weak) }
        }
        tip
        if !shown.better.isEmpty { section("Better answer") { Text(shown.better) } }
    }

    private func steerButton(_ title: String, _ steer: InterviewSession.Steer, help: String) -> some View {
        Button(title) { session.steer(steer) }.controlSize(.small).disabled(session.isThinking).help(help)
    }

    private var pickedQuestion: String? {
        lookingBackAt == nil ? session.picked.map { session.setup.questions[$0 - 1] } : nil
    }

    private var talkedFor: String? {
        guard !isArriving, let seconds = (lookingBackAt.map { session.exchanges[$0] } ?? session.exchanges.last)?.seconds,
              seconds >= 1 else { return nil }
        return seconds.minutesAndSeconds
    }

    private var answerPicker: some View {
        let position = lookingBackAt ?? answerCount - 1
        return HStack(spacing: 6) {
            Button("Earlier answer", systemImage: "chevron.left") { lookingBackAt = position - 1 }
                .disabled(position == 0)
                .opacity(position == 0 ? 0.3 : 1)
            Text("\(position + 1) of \(answerCount)").font(.caption).monospacedDigit()
            Button("Later answer", systemImage: "chevron.right") {
                lookingBackAt = position + 1 < answerCount - 1 ? position + 1 : nil
            }
            .disabled(lookingBackAt == nil)
            .opacity(lookingBackAt == nil ? 0.3 : 1)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    private var questions: some View {
        section("Your questions (click one to ask it next)") {
            ForEach(Array(session.setup.questions.enumerated()), id: \.offset) { index, question in
                questionRow(index + 1, question)
            }
        }
    }

    private func questionRow(_ number: Int, _ question: String) -> some View {
        let done = session.covered.contains(number), isPicked = session.picked == number
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button { session.toggleAsked(number) } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle").contentShape(.rect)
            }
            .help(done ? "Mark as not asked" : "Mark as asked")
            .accessibilityLabel(done ? "Asked" : "Not asked yet")
            Button {
                session.pick(number)
                session.explainPicked()
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(question).fontWeight(isPicked ? .semibold : .regular)
                    if isPicked { Text("Asking next").font(.caption).foregroundStyle(.tint) }
                    if !done, let note = model.questionNotes[question] {
                        Text("Good answer: \(note)").font(.callout).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .help(isPicked ? "Go back to the AI's suggestion" : "Ask this next")
        }
        .buttonStyle(.plain)
        .foregroundStyle(done ? .secondary : .primary)
    }

    /// For fixing misheard words or asking the AI something.
    private var noteField: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !session.guidance.note.isEmpty && lookingBackAt == nil {
                Text(session.guidance.note).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                TextField("Fix what it misheard, or ask it something", text: $note)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(sendNote)
                if isSending {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Send", systemImage: "arrow.up.circle.fill", action: sendNote)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .disabled(note.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
    }

    private func sendNote() {
        guard !isSending else { return }
        isSending = true
        lookingBackAt = nil
        Task {
            if await session.tell(note) { note = "" }
            isSending = false
        }
    }

    private var controls: some View {
        HStack {
            Button { session.respondNow() } label: {
                Label(session.isThinking ? "Answering…" : "Answer now", systemImage: "sparkles").fixedSize()
            }
            .buttonStyle(CallButtonStyle())
            .disabled(session.isThinking)
            .help("Get advice without waiting for a pause (\(HotKey.label))")
            ViewThatFits {
                Text(HotKey.label).font(.caption).foregroundStyle(.secondary).fixedSize()
                Color.clear.frame(width: 0, height: 0)
            }
            Spacer(minLength: 0)
            Button(isSimple ? "Full view" : "Simple view", systemImage: isSimple ? "list.bullet.rectangle" : "textformat.size") {
                isSimple.toggle()
            }
            .labelStyle(.iconOnly)
            .help(isSimple ? "Show all the feedback" : "Show only what to say, in larger text")
            Button(session.isPaused ? "Resume" : "Pause", systemImage: session.isPaused ? "play.fill" : "pause.fill") {
                Task { await session.setPaused(!session.isPaused) }
            }
            .labelStyle(.iconOnly)
            .help(session.isPaused ? "Start listening again" : "Stop listening for a while")
            Button("End interview") { Task { await model.stop() } }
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
            Text(isArriving ? "Checking…" : "Nothing found").foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(text.split(separator: "\n").enumerated()), id: \.offset) { _, line in Bullet(line: line) }
            }
        }
    }
}

// These are separate views so that a new word or a passing second redraws only the part that shows it.

/// Stays put while the advice scrolls, so a paused or broken interview is hard to miss.
private struct StatusLine: View {
    let session: InterviewSession

    var body: some View {
        HStack {
            if session.isPaused {
                Label("Paused. Proxy is not listening.", systemImage: "pause.circle.fill").foregroundStyle(.yellow)
            } else if session.problem != nil {
                Label("\(session.aiName) is not answering", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else {
                Label { Text("Connected to \(session.aiName)").foregroundStyle(.secondary) } icon: {
                    Image(systemName: "circle.fill").imageScale(.small).foregroundStyle(.green)
                }
            }
            Spacer(minLength: 8)
            Group {
                if session.answerSeconds > 0 { Text("Answer \(TimeInterval(session.answerSeconds).minutesAndSeconds) ·") }
                Text(session.startedAt, style: .timer).fixedSize()
                    .help("Time since the interview started")
            }
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }
}

private struct TranscriptSection: View {
    let session: InterviewSession
    @State private var isOpen = false

    var body: some View {
        DisclosureGroup("Transcript", isExpanded: $isOpen) {
            // Following every word takes work, so only do it while someone can see it.
            if isOpen { TranscriptLines(session: session) }
        }
        .foregroundStyle(.secondary)
    }
}

private struct TranscriptLines: View {
    let session: InterviewSession

    var body: some View {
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
}

private struct Bullet: View {
    let line: Substring

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("•").foregroundStyle(.secondary)
            Text(styled).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Shows the AI's bold text and turns its certainty note into plain words.
    private var styled: AttributedString {
        let text = line.trimmingCharacters(in: CharacterSet(charactersIn: "-• "))
            .replacingOccurrences(of: " (sure)", with: "")
            .replacingOccurrences(of: "(check this)", with: "**Double-check this.**")
        return AttributedString(advice: text)
    }
}

extension AttributedString {
    /// Shows the AI's bold text. Leaves everything else alone, since full Markdown drops the numbers from lists.
    init(advice: String) {
        self = (try? AttributedString(
            markdown: advice, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(advice)
    }
}

/// Stays coloured while the call app is in front. The system style turns grey whenever Proxy is not the active app.
private struct CallButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color.blue.opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45), in: .capsule)
            .contentShape(.capsule)
    }
}
