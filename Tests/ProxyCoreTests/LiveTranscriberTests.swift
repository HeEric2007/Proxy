import AVFoundation
import Testing
@testable import ProxyCore

@Test(.timeLimit(.minutes(1))) func transcribesBothSidesAtOnce() async throws {
    async let candidate = transcribe(
        "Depreciation lowers net income, but it is added back on the cash flow statement.", voice: "Samantha")
    async let interviewer = transcribe("Can you walk me through the three financial statements?", voice: "Daniel")
    let (answer, question) = try await (candidate, interviewer)
    #expect(answer.contains("depreciation lowers net income"))
    #expect(answer.contains("cash flow statement"))
    #expect(question.contains("walk me through"))
    #expect(!question.contains("depreciation"))
}

@Test(.timeLimit(.minutes(1)), arguments: [
    ("A fever, a slow heart rate,", "and fast breathing.", "breath"),
    ("I worked there for three years.", "It was great.", "great"),
])
func keepsShortPhrasesAfterAPause(first: String, second: String, word: String) async throws {
    let updates = Updates()
    let transcriber = LiveTranscriber()
    try await transcriber.start { updates.add($0) }
    for (index, text) in [first, second].enumerated() {
        if index > 0 { try await Task.sleep(for: .seconds(1.5)) }
        for chunk in try spokenAudio(text, voice: "Samantha") {
            transcriber.append(chunk)
            try await Task.sleep(for: .seconds(Double(chunk.frameLength) / chunk.format.sampleRate))
        }
    }
    try await Task.sleep(for: .seconds(2))
    await transcriber.stop()
    #expect(updates.final.lowercased().components(separatedBy: word).count == 2, "Heard once: \(updates.final)")
}

/// Feeds spoken text to a transcriber in small pieces, like live audio.
private func transcribe(_ text: String, voice: String) async throws -> String {
    let updates = Updates()
    let transcriber = LiveTranscriber(vocabulary: ["depreciation"])
    try await transcriber.start { updates.add($0) }
    for chunk in try spokenAudio(text, voice: voice) { transcriber.append(chunk) }
    try await Task.sleep(for: .milliseconds(200))
    await transcriber.stop()
    return updates.final.lowercased()
}

private final class Updates: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [LiveTranscriber.Update] = []
    func add(_ update: LiveTranscriber.Update) { lock.withLock { items.append(update) } }
    var final: String { lock.withLock { items.filter(\.isFinal).map(\.text).joined() } }
}
