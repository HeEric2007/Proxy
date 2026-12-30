import AVFoundation

/// Captures the interviewer's side of the call from the default microphone.
public final class MicrophoneCapture: @unchecked Sendable {
    public enum Failure: LocalizedError {
        case permissionDenied
        case noInputDevice

        public var errorDescription: String? {
            switch self {
            case .permissionDenied:
                "Microphone access is off. Turn it on in System Settings > Privacy & Security > Microphone."
            case .noInputDevice:
                "No microphone was found."
            }
        }
    }

    private let engine = AVAudioEngine()
    private var observer: NSObjectProtocol?
    private var onBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)?

    public init() {}

    public func start(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw Failure.permissionDenied }
        self.onBuffer = onBuffer
        try startEngine()
        // Plugging in headphones changes the input format and stops the engine, so start it again.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            try? self?.startEngine()
        }
    }

    public func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        onBuffer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    private func startEngine() throws {
        guard let onBuffer else { return }
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Failure.noInputDevice }
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in onBuffer(buffer) }
        engine.prepare()
        try engine.start()
    }
}
