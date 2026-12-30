import AVFoundation

/// Has the Mac speak the text into a file and returns it in small pieces, like live audio.
func spokenAudio(_ text: String, voice: String) throws -> [AVAudioPCMBuffer] {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).aiff")
    defer { try? FileManager.default.removeItem(at: url) }
    let say = Process()
    say.executableURL = URL(filePath: "/usr/bin/say")
    say.arguments = ["-v", voice, "-o", url.path, text]
    try say.run()
    say.waitUntilExit()

    let file = try AVAudioFile(forReading: url)
    var chunks: [AVAudioPCMBuffer] = []
    while file.framePosition < file.length {
        guard let chunk = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048) else { break }
        try file.read(into: chunk)
        chunks.append(chunk)
    }
    return chunks
}
