#if DEBUG
import AppKit
import ProxyCore
import SwiftUI

/// Plays a scripted call so the overlay can be checked without a microphone or a second person.
/// Run a debug build with --demo. It uses the real AI connection. Set PROXY_SNAPSHOT to a path to save a
/// picture of the overlay after the first answer.
actor DemoListener: CallListening {
    static let isRequested = ProcessInfo.processInfo.arguments.contains("--demo")

    private var script: Task<Void, Never>?

    func start(vocabulary: [String], onUpdate: @escaping @Sendable (Speaker, LiveTranscriber.Update) -> Void) {
        script = Task {
            let lines: [(Speaker, String)] = [
                (.interviewer, "What is WACC?"),
                (.candidate, "It's the blended return debt and equity investors expect, and you use it to discount levered free cash flow."),
            ]
            for (speaker, line) in lines {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                onUpdate(speaker, .init(text: line, isFinal: true))
            }
        }
    }

    func flush() {}
    func stop() { script?.cancel() }
}

extension AppModel {
    func startDemo() async {
        role = "Investment banking analyst"
        questions = "What is WACC?\nWalk me through a DCF."
        await start()
        guard let path = ProcessInfo.processInfo.environment["PROXY_SNAPSHOT"] else { return }
        while session.exchanges.isEmpty && session.problem == nil { try? await Task.sleep(for: .milliseconds(200)) }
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
