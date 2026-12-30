import AVFoundation
import Observation
import Synchronization

/// Shows whether both sides can be heard before the interview starts. Nothing is transcribed or kept.
@MainActor @Observable
public final class SoundCheck {
    public struct Side: Sendable, Equatable {
        /// Loudness from 0 to 1, scaled to how loud it sounds.
        public var level = 0.0
        public var wasHeard = false
        public var problem: String?
    }

    public private(set) var isRunning = false
    public private(set) var microphone = Side()
    public private(set) var callAudio = Side()

    @ObservationIgnored private let microphoneCapture = MicrophoneCapture()
    @ObservationIgnored private let callCapture = SystemAudioCapture()
    @ObservationIgnored private let peaks = Peaks()
    @ObservationIgnored private var work: Task<Void, Never>?

    public init() {}

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        microphone = Side()
        callAudio = Side()
        let peaks = peaks, microphoneCapture = microphoneCapture, callCapture = callCapture
        work = Task {
            do {
                try await microphoneCapture.start { peaks.add(VoiceDetector.level(of: $0), to: .interviewer) }
            } catch {
                microphone.problem = error.localizedDescription
            }
            guard !Task.isCancelled else { return microphoneCapture.stop() }
            // macOS holds this call until its permission question is answered, so it must not block the window.
            let problem = await Task.detached { () -> String? in
                do {
                    try callCapture.start { peaks.add(VoiceDetector.level(of: $0), to: .candidate) }
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }.value
            callAudio.problem = problem
            while !Task.isCancelled {
                Self.update(&microphone, with: peaks.take(.interviewer), heardAbove: 0.01)
                Self.update(&callAudio, with: peaks.take(.candidate), heardAbove: 0.003)
                try? await Task.sleep(for: .milliseconds(80))
            }
            microphoneCapture.stop()
            await Task.detached { callCapture.stop() }.value
        }
    }

    /// Waits until the microphone and call audio are free for the interview.
    public func stop() async {
        guard isRunning else { return }
        work?.cancel()
        await work?.value
        work = nil
        isRunning = false
    }

    static func update(_ side: inout Side, with peak: Double, heardAbove threshold: Double) {
        let loudness = peak > 0 ? max(0, min(1, 1 + log10(peak) / 3)) : 0
        // Falls gradually so the meter is readable.
        side.level = max(loudness, side.level * 0.8)
        if side.level < 0.01 { side.level = 0 }
        if peak > threshold { side.wasHeard = true }
    }

    private final class Peaks: Sendable {
        private let values = Mutex<[Speaker: Double]>([:])
        func add(_ level: Double, to side: Speaker) { values.withLock { $0[side] = max($0[side] ?? 0, level) } }
        func take(_ side: Speaker) -> Double { values.withLock { $0.removeValue(forKey: side) ?? 0 } }
    }
}
