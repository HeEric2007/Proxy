import Foundation

public enum CallEvent: Sendable {
    case words(Speaker, LiveTranscriber.Update)
    /// Someone was making sound at this time. Arrives before the words do.
    case talking(Speaker, Date)
}

/// Reports what each side of the call says.
public protocol CallListening: Sendable {
    func start(vocabulary: [String], onEvent: @escaping @Sendable (CallEvent) -> Void) async throws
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
        vocabulary: [String], onEvent: @escaping @Sendable (CallEvent) -> Void
    ) async throws {
        let interviewer = LiveTranscriber(vocabulary: vocabulary)
        let candidate = LiveTranscriber(vocabulary: vocabulary)
        transcribers = [interviewer, candidate]
        do {
            for (speaker, transcriber) in [(Speaker.interviewer, interviewer), (.candidate, candidate)] {
                try await transcriber.start(
                    onVoice: { onEvent(.talking(speaker, $0)) }, onUpdate: { onEvent(.words(speaker, $0)) })
            }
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
