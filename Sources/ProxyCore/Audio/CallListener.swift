import Foundation
import Synchronization

public enum CallEvent: Sendable {
    case words(Speaker, LiveTranscriber.Update)
    /// Someone was making sound at this time. Arrives before the words do.
    case talking(Speaker, Date)
}

/// Reports what each side of the call says.
public protocol CallListening: Sendable {
    func start(vocabulary: [String], onEvent: @escaping @Sendable (CallEvent) -> Void) async throws
    /// While paused, sound is thrown away before it is transcribed.
    func setPaused(_ paused: Bool) async
    func stop() async
}

/// Listens to the microphone and the Mac's audio, transcribing each separately.
public actor CallListener: CallListening {
    private let microphone = MicrophoneCapture()
    private let callAudio = SystemAudioCapture()
    private var transcribers: [LiveTranscriber] = []
    private let isPaused = Mutex(false)

    public init() {}

    public func start(
        vocabulary: [String], onEvent: @escaping @Sendable (CallEvent) -> Void
    ) async throws {
        let interviewer = LiveTranscriber(vocabulary: vocabulary)
        let candidate = LiveTranscriber(vocabulary: vocabulary)
        transcribers = [interviewer, candidate]
        setPaused(false)
        do {
            async let first: Void = interviewer.start(
                onVoice: { onEvent(.talking(.interviewer, $0)) }, onUpdate: { onEvent(.words(.interviewer, $0)) })
            async let second: Void = candidate.start(
                onVoice: { onEvent(.talking(.candidate, $0)) }, onUpdate: { onEvent(.words(.candidate, $0)) })
            _ = try await (first, second)
            try await microphone.start { [self] in if !isPaused.withLock({ $0 }) { interviewer.append($0) } }
            try callAudio.start { [self] in if !isPaused.withLock({ $0 }) { candidate.append($0) } }
        } catch {
            await stop()
            throw error
        }
    }

    public func setPaused(_ paused: Bool) {
        isPaused.withLock { $0 = paused }
    }

    public func stop() async {
        microphone.stop()
        callAudio.stop()
        for transcriber in transcribers { await transcriber.stop() }
        transcribers = []
    }
}
