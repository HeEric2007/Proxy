import AVFoundation
import CoreAudio

/// Captures everything the Mac is playing, which during a call is the candidate's voice.
/// Playback is not muted or changed.
public final class SystemAudioCapture {
    public struct Failure: LocalizedError {
        let step: String
        let status: OSStatus
        public var errorDescription: String? { "Could not capture call audio (\(step), error \(status))." }
    }

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "proxy.system-audio", qos: .userInitiated)

    public init() {}

    deinit { stop() }

    public func start(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        stop()
        do {
            try startTap(onBuffer: onBuffer)
        } catch {
            stop()
            throw error
        }
    }

    public func stop() {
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

    private func startTap(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.name = "Proxy call audio"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try check("create tap", AudioHardwareCreateProcessTap(description, &tapID))

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var stream = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try check("read format", AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &stream))
        guard let format = AVAudioFormat(streamDescription: &stream) else {
            throw Failure(step: "unsupported format", status: 0)
        }

        // The tap is the only member, so switching between speakers and headphones does not break it.
        let device: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Proxy call audio",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        try check("create device", AudioHardwareCreateAggregateDevice(device as CFDictionary, &deviceID))
        try check("create reader", AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, queue) { _, input, _, _, _ in
            guard let copy = Self.copy(input, format: format) else { return }
            onBuffer(copy)
        })
        try check("start", AudioDeviceStart(deviceID, procID))
    }

    /// Core Audio reuses its memory after the callback returns, so the samples must be copied out.
    private static func copy(_ list: UnsafePointer<AudioBufferList>, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let source = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: list, deallocator: nil),
              source.frameLength > 0,
              let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: source.frameLength)
        else { return nil }
        copy.frameLength = source.frameLength
        let from = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: source.audioBufferList))
        let to = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (a, b) in zip(from, to) {
            guard let src = a.mData, let dst = b.mData else { continue }
            memcpy(dst, src, Int(min(a.mDataByteSize, b.mDataByteSize)))
        }
        return copy
    }

    private func check(_ step: String, _ status: OSStatus) throws {
        guard status == noErr else { throw Failure(step: step, status: status) }
    }
}
