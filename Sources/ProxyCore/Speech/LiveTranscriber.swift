import AVFoundation
import Speech

/// Turns one audio stream into text on this Mac. Audio is never saved or uploaded.
public final class LiveTranscriber: @unchecked Sendable {
    public struct Update: Sendable, Equatable {
        public let text: String
        /// False while the words may still change as more audio arrives.
        public let isFinal: Bool
        /// When the first word was said, which can be well before its text is ready.
        public let spokenAt: Date

        public init(text: String, isFinal: Bool, spokenAt: Date = .now) {
            self.text = text
            self.isFinal = isFinal
            self.spokenAt = spokenAt
        }
    }

    public enum Failure: LocalizedError {
        case unsupportedLanguage
        case noAudioFormat

        public var errorDescription: String? {
            switch self {
            case .unsupportedLanguage: "This Mac cannot transcribe that language."
            case .noAudioFormat: "The speech model did not provide an audio format."
            }
        }
    }

    private let locale: Locale
    private let vocabulary: [String]
    private let queue = DispatchQueue(label: "proxy.transcriber", qos: .userInitiated)
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var target: AVAudioFormat?
    private var converter: AVAudioConverter?
    private var results: Task<Void, Error>?
    private var startedAt = Date.now
    private var secondsFed = 0.0
    private var silenceTimer: DispatchSourceTimer?
    private var voice = VoiceDetector()
    private var onVoice: (@Sendable (Date) -> Void)?
    /// When speech last heard has not been settled yet, in seconds since the start.
    private var unsettledSpeechEnd: Double?

    /// `vocabulary` holds names and jargon the model should expect to hear.
    public init(locale: Locale = Locale(identifier: "en-US"), vocabulary: [String] = []) {
        self.locale = locale
        self.vocabulary = vocabulary
    }

    /// `onVoice` reports the time of each moment of speech, well before its words are ready.
    public func start(
        onVoice: (@Sendable (Date) -> Void)? = nil, onUpdate: @escaping @Sendable (Update) -> Void
    ) async throws {
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw Failure.unsupportedLanguage
        }
        let transcriber = SpeechTranscriber(
            locale: supported, transcriptionOptions: [],
            reportingOptions: [.volatileResults, .fastResults], attributeOptions: [.audioTimeRange])
        // Downloads Apple's speech model the first time only.
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw Failure.noAudioFormat
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        if !vocabulary.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = vocabulary
            try await analyzer.setContext(context)
        }
        try await analyzer.prepareToAnalyze(in: format)
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let startedAt = Date.now
        results = Task { [weak self] in
            var unsettled: (update: Update, start: Double)?
            for try await result in transcriber.results {
                guard let self else { return }
                let firstWord = result.text.runs.lazy.compactMap(\.audioTimeRange).first?.start ?? result.range.start
                let start = queue.sync { self.voice.speechStart(after: firstWord.seconds) }
                var update = Update(
                    text: Self.tidy(String(result.text.characters)), isFinal: result.isFinal,
                    spokenAt: startedAt.addingTimeInterval(start))
                if !result.isFinal {
                    unsettled = (update, start)
                } else if let heard = unsettled, result.range.end.seconds > heard.start {
                    // The model often settles a short phrase after a pause as nothing at all. Keep what it heard.
                    if !update.text.contains(where: \.isLetter) && !update.text.contains(where: \.isNumber) {
                        update = Update(text: heard.update.text, isFinal: true, spokenAt: heard.update.spokenAt)
                    }
                    unsettled = nil
                }
                onUpdate(update)
            }
        }
        try await analyzer.start(inputSequence: stream)
        queue.sync {
            self.analyzer = analyzer
            self.target = format
            self.input = continuation
            self.startedAt = startedAt
            self.onVoice = onVoice
            secondsFed = 0
            voice = VoiceDetector()
            unsettledSpeechEnd = nil
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 0.2, repeating: 0.2)
            timer.setEventHandler { [weak self] in self?.fillSilence() }
            timer.resume()
            silenceTimer = timer
        }
    }

    /// Safe to call from audio threads.
    public func append(_ buffer: AVAudioPCMBuffer) {
        nonisolated(unsafe) let buffer = buffer
        queue.async {
            guard let converted = self.convert(buffer) else { return }
            self.feed(converted)
        }
    }

    private func feed(_ buffer: AVAudioPCMBuffer) {
        guard let input else { return }
        let length = Double(buffer.frameLength) / buffer.format.sampleRate
        let isVoice = voice.hear(level: VoiceDetector.level(of: buffer), at: secondsFed, lasting: length)
        input.yield(AnalyzerInput(buffer: buffer))
        secondsFed += length
        if isVoice {
            unsettledSpeechEnd = secondsFed
            onVoice?(startedAt.addingTimeInterval(secondsFed))
        } else if let end = unsettledSpeechEnd, secondsFed - end >= VoiceDetector.gap {
            // Left alone, the model can hold back the end of a sentence for several seconds.
            unsettledSpeechEnd = nil
            Task { try? await flush() }
        }
    }

    /// Settling text early can leave stray punctuation in front of the next sentence.
    static func tidy(_ text: String) -> String {
        String(text.drop { $0.isWhitespace || "-.,…".contains($0) })
    }

    /// Audio can stop arriving when nobody is talking. Adding silence keeps the audio in step with real time and
    /// lets the model finish the last sentence.
    private func fillSilence() {
        let behind = Date.now.timeIntervalSince(startedAt) - secondsFed
        guard behind > 0.4, let target,
              let silence = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: AVAudioFrameCount((behind - 0.15) * target.sampleRate))
        else { return }
        silence.frameLength = silence.frameCapacity
        for buffer in UnsafeMutableAudioBufferListPointer(silence.mutableAudioBufferList) {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
        feed(silence)
    }

    /// Commits words still marked as changeable, for when the speaker has clearly stopped.
    public func flush() async throws {
        try await queue.sync { analyzer }?.finalize(through: nil)
    }

    public func stop() async {
        let analyzer = queue.sync {
            silenceTimer?.cancel()
            silenceTimer = nil
            input?.finish()
            input = nil
            converter = nil
            defer { self.analyzer = nil }
            return self.analyzer
        }
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        _ = try? await results?.value
        results = nil
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let target else { return nil }
        if buffer.format == target { return buffer }
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
            converter?.primeMethod = .none
        }
        guard let converter else { return nil }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        var consumed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && output.frameLength > 0 ? output : nil
    }
}
