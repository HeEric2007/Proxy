import AVFoundation
import Testing
@testable import ProxyCore

@Test func joinsSmallPiecesWithoutLosingAnySound() throws {
    let format = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true))
    var next: Int16 = 0
    var batches = AudioBatches(), out: [Int16] = [], sizes: [Int] = []
    func collect(_ buffer: AVAudioPCMBuffer) {
        sizes.append(Int(buffer.frameLength))
        out += UnsafeBufferPointer(start: buffer.int16ChannelData![0], count: Int(buffer.frameLength))
    }
    // Sizes vary, and a long stretch can arrive between short ones.
    for length in Array(repeating: 171, count: 40) + [5000, 1, 1600, 1599, 170, 172] {
        let piece = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(length)))
        piece.frameLength = AVAudioFrameCount(length)
        for index in 0..<length { piece.int16ChannelData![0][index] = next; next += 1 }
        batches.add(piece).forEach(collect)
    }
    if let rest = batches.takeRest() { collect(rest) }
    #expect(out == Array(0..<next))
    #expect(sizes.count < 15)
    #expect(batches.takeRest() == nil)
}
