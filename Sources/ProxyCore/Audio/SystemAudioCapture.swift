import AVFoundation
import CoreAudio

/// Captures everything the Mac is playing, which during a call is the candidate's voice.
/// Playback is not muted or changed.
public final class SystemAudioCapture: @unchecked Sendable {
    public struct Failure: LocalizedError {
        let step: String
        let status: OSStatus
        public var errorDescription: String? { "Could not capture call audio (\(step), error \(status))." }
    }

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var onBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)?
    private var outputListener: AudioObjectPropertyListenerBlock?
    private let control = DispatchQueue(label: "proxy.system-audio.control")
    private let audio = DispatchQueue(label: "proxy.system-audio", qos: .userInitiated)

    public init() {}

    deinit { stop() }

    public func start(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        try control.sync {
            tearDown()
            self.onBuffer = onBuffer
            do {
                try setUp()
            } catch {
                tearDown()
                throw error
            }
            followOutputDevice()
        }
    }

    public func stop() {
        control.sync {
            if let outputListener {
                var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
                AudioObjectRemovePropertyListenerBlock(
                    AudioObjectID(kAudioObjectSystemObject), &address, control, outputListener)
            }
            outputListener = nil
            onBuffer = nil
            tearDown()
        }
    }

    /// Capture runs on the clock of the device in use, so it has to move when headphones are plugged in.
    private func followOutputDevice() {
        guard outputListener == nil else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, onBuffer != nil else { return }
            tearDown()
            try? setUp()
        }
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, control, listener)
        outputListener = listener
    }

    private func setUp() throws {
        guard let onBuffer else { return }
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.name = "Proxy call audio"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try check("create tap", AudioHardwareCreateProcessTap(description, &tapID))

        var stream = AudioStreamBasicDescription()
        try read(kAudioTapPropertyFormat, of: tapID, into: &stream)
        guard let format = AVAudioFormat(streamDescription: &stream) else {
            throw Failure(step: "unsupported format", status: 0)
        }

        var output = AudioObjectID(kAudioObjectUnknown)
        try read(kAudioHardwarePropertyDefaultOutputDevice, of: AudioObjectID(kAudioObjectSystemObject), into: &output)
        var outputUID = "" as CFString
        try read(kAudioDevicePropertyDeviceUID, of: output, into: &outputUID)

        // Without a real device to keep time, a tap delivers almost no audio.
        let device: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Proxy call audio",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        try check("create device", AudioHardwareCreateAggregateDevice(device as CFDictionary, &deviceID))
        try check("create reader", AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, audio) { _, input, _, _, _ in
            guard let copy = Self.copyTap(input, format: format) else { return }
            onBuffer(copy)
        })
        try check("start", AudioDeviceStart(deviceID, procID))
    }

    private func tearDown() {
        if let procID {
            AudioDeviceStop(deviceID, procID)
            AudioDeviceDestroyIOProcID(deviceID, procID)
        }
        procID = nil
        if deviceID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(deviceID) }
        deviceID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    /// Copies the samples out, because Core Audio reuses its memory after the callback returns.
    /// A headset adds its own microphone in front of the tap, so only the last buffer is the call.
    private static func copyTap(_ list: UnsafePointer<AudioBufferList>, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        guard let tap = buffers.last, let samples = tap.mData else { return nil }
        let frames = AVAudioFrameCount(tap.mDataByteSize / format.streamDescription.pointee.mBytesPerFrame)
        guard frames > 0, let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        copy.frameLength = frames
        guard let target = copy.mutableAudioBufferList.pointee.mBuffers.mData else { return nil }
        memcpy(target, samples, Int(tap.mDataByteSize))
        return copy
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private func read<Value>(_ selector: AudioObjectPropertySelector, of object: AudioObjectID, into value: inout Value) throws {
        var address = Self.address(selector)
        var size = UInt32(MemoryLayout<Value>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        }
        try check("read audio settings", status)
    }

    private func check(_ step: String, _ status: OSStatus) throws {
        guard status == noErr else { throw Failure(step: step, status: status) }
    }
}
