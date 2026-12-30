#if DEBUG
import AppKit
import ProxyCore
import SwiftUI

/// Plays a scripted call so the overlay can be checked without a microphone or a second person.
/// Run a debug build with --demo. It uses the real AI connection. Set PROXY_SNAPSHOT to a path to save a
/// picture of the overlay after the second answer.
actor DemoListener: CallListening {
    static let isRequested = ProcessInfo.processInfo.arguments.contains("--demo")

    private var script: Task<Void, Never>?

    func start(vocabulary: [String], onEvent: @escaping @Sendable (CallEvent) -> Void) {
        script = Task {
            let lines: [(Speaker, String)] = [
                (.interviewer, "What is WACC?"),
                (.candidate, "It's the blended return debt and equity investors expect, and you use it to discount levered free cash flow."),
                (.interviewer, "Can you walk me through a DCF?"),
                (.candidate, "You project free cash flows for five years, add a terminal value, and discount it all back to today."),
            ]
            for (index, (speaker, line)) in lines.enumerated() {
                try? await Task.sleep(for: .seconds(index == 2 ? 8 : 1))
                guard !Task.isCancelled else { return }
                if speaker == .candidate {
                    // Pretends the answer took eight seconds to say.
                    for second in stride(from: -8.0, through: 0, by: 1) { onEvent(.talking(speaker, .now + second)) }
                }
                onEvent(.words(speaker, .init(text: line, isFinal: true)))
            }
        }
    }

    func flush() {}
    func setPaused(_ paused: Bool) {}
    func stop() { script?.cancel() }
}

extension AppModel {
    func startDemo() async {
        let typed = (role, questions)
        role = "Investment banking analyst"
        questions = "What is WACC?\nWalk me through a DCF."
        await start()
        (role, questions) = typed
        guard let path = ProcessInfo.processInfo.environment["PROXY_SNAPSHOT"] else { return }
        while session.exchanges.count < 2 && session.problem == nil { try? await Task.sleep(for: .milliseconds(200)) }
        OverlayView(model: self).saveSnapshot(to: URL(filePath: path))
    }
}

extension OverlayView {
    func saveSnapshot(to url: URL) {
        let renderer = ImageRenderer(content: content.frame(width: 400).background(.black).environment(\.colorScheme, .dark))
        renderer.scale = 2
        guard let image = renderer.cgImage else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
