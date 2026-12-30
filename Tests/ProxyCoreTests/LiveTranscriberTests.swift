import AVFoundation
import Testing
@testable import ProxyCore

@Test(.timeLimit(.minutes(1))) func transcribesSpokenAudioInChunks() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).aiff")
    defer { try? FileManager.default.removeItem(at: url) }
    let say = Process()
    say.executableURL = URL(filePath: "/usr/bin/say")
    say.arguments = ["-o", url.path, "Depreciation lowers net income, but it is added back on the cash flow statement."]
    try say.run()
    say.waitUntilExit()

    let updates = Updates()
    let transcriber = LiveTranscriber(vocabulary: ["depreciation"])
    try await transcriber.start { updates.add($0) }
    let file = try AVAudioFile(forReading: url)
    while file.framePosition < file.length {
        let chunk = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048))
        try file.read(into: chunk)
        transcriber.append(chunk)
    }
    try await Task.sleep(for: .milliseconds(200))
    await transcriber.stop()

    let text = updates.final.lowercased()
    #expect(text.contains("depreciation lowers net income"))
    #expect(text.contains("cash flow statement"))
}

private final class Updates: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [LiveTranscriber.Update] = []
    func add(_ update: LiveTranscriber.Update) { lock.withLock { items.append(update) } }
    var final: String { lock.withLock { items.filter(\.isFinal).map(\.text).joined() } }
}
