import Foundation

/// Reports what each side of the call says.
public protocol CallListening: Sendable {
    func start(vocabulary: [String], onUpdate: @escaping @Sendable (Speaker, LiveTranscriber.Update) -> Void) async throws
    /// Settles words that are still changing.
    func flush() async
    func stop() async
}

/// Listens to the microphone and the Mac's audio, transcribing each separately.
public actor CallListener: CallListening {
    private let microphone = MicrophoneCapture()
    private let callAudio = SystemAudioCapture()
    private var transcribers: [LiveTranscriber] = []

    public init() {}

    public func start(
        vocabulary: [String], onUpdate: @escaping @Sendable (Speaker, LiveTranscriber.Update) -> Void
    ) async throws {
        let interviewer = LiveTranscriber(vocabulary: vocabulary)
        let candidate = LiveTranscriber(vocabulary: vocabulary)
        transcribers = [interviewer, candidate]
        do {
            try await interviewer.start { onUpdate(.interviewer, $0) }
            try await candidate.start { onUpdate(.candidate, $0) }
            try await microphone.start { interviewer.append($0) }
            try callAudio.start { candidate.append($0) }
        } catch {
            await stop()
            throw error
        }
    }

    public func flush() async {
        for transcriber in transcribers { try? await transcriber.flush() }
    }

    public func stop() async {
        microphone.stop()
        callAudio.stop()
        for transcriber in transcribers { await transcriber.stop() }
        transcribers = []
    }
}
