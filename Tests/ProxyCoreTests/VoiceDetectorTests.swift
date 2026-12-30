import Testing
@testable import ProxyCore

@Test func separatesSpeechFromQuiet() {
    var detector = VoiceDetector()
    func play(_ level: Double, from start: Double, to end: Double) {
        for step in stride(from: start, to: end, by: 0.1) { _ = detector.hear(level: level, at: step, lasting: 0.1) }
    }
    play(0.001, from: 0, to: 3)
    play(0.05, from: 3, to: 5)
    play(0.001, from: 5, to: 5.4)
    play(0.05, from: 5.4, to: 6)
    play(0.001, from: 6, to: 9)
    play(0.05, from: 9, to: 10)
    #expect(detector.stretches.count == 2)
    #expect(abs(detector.speechStart(after: 0) - 3) < 0.11)
    #expect(abs(detector.speechStart(after: 6.2) - 9) < 0.11)
    #expect(abs(detector.speechStart(after: 5.8) - 9) < 0.11)
}

@Test func adaptsToASteadyFan() {
    var detector = VoiceDetector()
    var heard = false
    for step in 0..<1200 { heard = detector.hear(level: 0.008, at: Double(step) / 10, lasting: 0.1) }
    #expect(!heard)
    heard = detector.hear(level: 0.08, at: 120, lasting: 0.1)
    #expect(heard)
}
