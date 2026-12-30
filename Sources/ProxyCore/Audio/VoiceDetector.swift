import AVFoundation

/// Tells speech from quiet by loudness, adapting to background noise.
public struct VoiceDetector: Sendable {
    /// Times are in seconds since the audio began.
    public private(set) var stretches: [ClosedRange<Double>] = []
    /// Quiet shorter than this is part of normal speech.
    public static let gap = 0.7

    private var noise = 0.002
    private static let quietest = 0.004

    public init() {}

    /// Returns true if this piece of audio contains speech.
    public mutating func hear(level: Double, at start: Double, lasting length: Double) -> Bool {
        let isVoice = level > max(Self.quietest, noise * 3)
        // Falls quickly to a new quiet level and rises slowly, so speech does not count as noise.
        noise = level < noise ? level * 0.5 + noise * 0.5 : noise + (level - noise) * min(1, length * 0.02)
        guard isVoice else { return false }
        if let last = stretches.last, start - last.upperBound < Self.gap {
            stretches[stretches.count - 1] = last.lowerBound...max(last.upperBound, start + length)
        } else {
            stretches.append(start...(start + length))
        }
        return true
    }

    /// The moment speech began at or after a time, since the speech model can include the quiet before it, and even
    /// the last moments of whatever was said before that.
    public func speechStart(after time: Double) -> Double {
        guard let stretch = stretches.first(where: { $0.upperBound > time + 0.4 }) else { return time }
        return max(time, stretch.lowerBound)
    }

    /// Loudness from 0 to 1.
    public static func level(of buffer: AVAudioPCMBuffer) -> Double {
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0 }
        var sum = 0.0
        if let samples = buffer.floatChannelData?[0] {
            for index in 0..<count { sum += Double(samples[index] * samples[index]) }
        } else if let samples = buffer.int16ChannelData?[0] {
            for index in 0..<count {
                let value = Double(samples[index]) / 32_768
                sum += value * value
            }
        }
        return (sum / Double(count)).squareRoot()
    }
}
