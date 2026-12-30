import AppKit
import ProxyCore
import SwiftUI

struct SoundCheckView: View {
    let check: SoundCheck
    @State private var playedSound = false

    var body: some View {
        LabeledContent("Check that both sides can be heard") {
            if check.isRunning {
                Button("Stop") { Task { await check.stop() } }
            } else {
                Button("Start sound check") {
                    playedSound = false
                    check.start()
                }
            }
        }
        if check.isRunning {
            row("Your microphone", check.microphone, waiting: "Say something")
            row("The call", check.callAudio, waiting: "Play a test sound, or have the other person talk") {
                Button("Play test sound") {
                    NSSound(named: "Submarine")?.play()
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        playedSound = true
                    }
                }
            }
            if playedSound && !check.callAudio.wasHeard {
                Text("The test sound was not heard. Allow Proxy in System Settings > Privacy & Security > "
                    + "Screen & System Audio Recording, then reopen Proxy.")
                    .foregroundStyle(.red)
            }
        }
    }

    private func row(
        _ title: String, _ side: SoundCheck.Side, waiting: String, @ViewBuilder action: () -> some View = { EmptyView() }
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                action()
            }
            ProgressView(value: side.level)
                .tint(side.wasHeard ? .green : .gray)
                .accessibilityLabel("\(title) level")
            if let problem = side.problem {
                Text(problem).font(.callout).foregroundStyle(.red)
            } else if side.wasHeard {
                Label("Working", systemImage: "checkmark.circle.fill").font(.callout).foregroundStyle(.green)
            } else {
                Text(waiting).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}
