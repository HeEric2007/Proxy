import AVFoundation

/// Joins small pieces of audio into tenths of a second. Call audio arrives about 100 times a second, and handing each
/// piece to the speech model separately takes a lot more work.
struct AudioBatches {
    private var batch: AVAudioPCMBuffer?

    /// Returns the audio that is ready to use, in order. Every piece must have the same format.
    mutating func add(_ piece: AVAudioPCMBuffer) -> [AVAudioPCMBuffer] {
        let size = AVAudioFrameCount(piece.format.sampleRate / 10)
        var ready: [AVAudioPCMBuffer] = []
        if let batch, batch.frameLength + piece.frameLength > batch.frameCapacity {
            ready.append(batch)
            self.batch = nil
        }
        guard piece.frameLength < size else { return ready + [piece] }
        if batch == nil { batch = AVAudioPCMBuffer(pcmFormat: piece.format, frameCapacity: size) }
        guard let batch else { return ready + [piece] }
        let sources = UnsafeMutableAudioBufferListPointer(piece.mutableAudioBufferList)
        let bytesPerFrame = Int(piece.format.streamDescription.pointee.mBytesPerFrame)
        let filled = Int(batch.frameLength) * bytesPerFrame
        batch.frameLength += piece.frameLength
        for (target, source) in zip(UnsafeMutableAudioBufferListPointer(batch.mutableAudioBufferList), sources) {
            guard let to = target.mData, let from = source.mData else { continue }
            memcpy(to + filled, from, Int(piece.frameLength) * bytesPerFrame)
        }
        return ready
    }

    mutating func takeRest() -> AVAudioPCMBuffer? {
        defer { batch = nil }
        return batch
    }
}
