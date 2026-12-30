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

@Test(.timeLimit(.minutes(1))) func keepsEveryWordAcrossPauses() async throws {
    let phrases = ["Think about their temperature and have a go.", "And fast breathing.", "I would tell the doctor right away."]
    let updates = Updates()
    let transcriber = LiveTranscriber()
    try await transcriber.start { updates.add($0) }
    for phrase in phrases {
        for chunk in try spokenAudio(phrase, voice: "Samantha") {
            transcriber.append(chunk)
            try await Task.sleep(for: .seconds(Double(chunk.frameLength) / chunk.format.sampleRate))
        }
        try await Task.sleep(for: .seconds(1.8))
    }
    await transcriber.stop()
    func words(_ text: String) -> [String] { text.lowercased().split { !$0.isLetter }.map(String.init) }
    #expect(words(updates.final) == words(phrases.joined(separator: " ")))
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
