import Foundation

/// Uses Google's Gemini with a key from Google AI Studio. Google does not allow other apps to use a Gemini
/// subscription login, but a key works on its free tier.
public actor GeminiProvider: AIProvider {
    public enum Failure: LocalizedError, Equatable {
        case missingKey
        case declined
        case server(status: Int, message: String)

        public var errorDescription: String? {
            switch self {
            case .missingKey: "Add a Gemini key first."
            case .declined: "Gemini declined to answer that part of the conversation."
            case .server(429, _): "This Gemini key has reached its limit for now."
            case .server(503, _): "Gemini is overloaded right now. Try again in a moment."
            case .server(_, let message): "Gemini returned an error: \(message)"
            }
        }
    }

    public nonisolated let name = "Gemini"
    private let key: String
    private let model: String
    private let session: URLSession
    private var systemPrompt = ""
    private var history: [[String: Any]] = []

    public init(key: String, model: String = "gemini-helium", session: URLSession = .shared) {
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        self.model = model
        self.session = session
    }

    /// Looks the model up, which checks the key without using any of its allowance.
    public func account() async throws -> String {
        guard !key.isEmpty else { throw Failure.missingKey }
        let (data, response) = try await session.data(for: Self.request(key: key, path: model))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Self.failure(status: status, body: data) }
        return "Google accepted this key"
    }

    public func start(systemPrompt: String) throws {
        guard !key.isEmpty else { throw Failure.missingKey }
        self.systemPrompt = systemPrompt
        history = []
    }

    public func stop() { history = [] }

    public func send(_ message: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { stream in
            let task = Task {
                do {
                    try await self.reply(to: message) { stream.yield($0) }
                    stream.finish()
                } catch {
                    stream.finish(throwing: error)
                }
            }
            stream.onTermination = { _ in task.cancel() }
        }
    }

    private func reply(to message: String, onText: (String) -> Void) async throws {
        let contents = history + [Self.content(message, role: "user")]
        var request = Self.request(key: key, path: "\(model):streamGenerateContent?alt=sse")
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "systemInstruction": ["parts": [["text": systemPrompt]]],
            "contents": contents,
            "generationConfig": ["thinkingConfig": ["thinkingLevel": "LOW"]],
        ] as [String: Any])
        let (bytes, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var body = Data()
            for try await byte in bytes { body.append(byte) }
            throw Self.failure(status: status, body: body)
        }
        var text = ""
        for try await line in bytes.lines {
            guard let piece = try Self.text(from: line) else { continue }
            text += piece
            onText(piece)
        }
        guard !text.isEmpty else { throw Failure.declined }
        // Only whole exchanges are remembered, so a failed one can be sent again.
        history = contents + [Self.content(text, role: "model")]
    }

    private static func content(_ text: String, role: String) -> [String: Any] {
        ["role": role, "parts": [["text": text]]]
    }

    private static func request(key: String, path: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(path)")!)
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        // Sent as a header because web addresses end up in logs.
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        return request
    }

    static func text(from line: String) throws -> String? {
        guard line.hasPrefix("data:"),
              let json = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any]
        else { return nil }
        if json["error"] != nil { throw failure(status: 200, body: Data(line.dropFirst(5).utf8)) }
        if (json["promptFeedback"] as? [String: Any])?["blockReason"] != nil { throw Failure.declined }
        let candidate = (json["candidates"] as? [[String: Any]])?.first
        let parts = (candidate?["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
        let text = parts.filter { $0["thought"] as? Bool != true }.compactMap { $0["text"] as? String }.joined()
        return text.isEmpty ? nil : text
    }

    private static func failure(status: Int, body: Data) -> Failure {
        let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        let error = json?["error"] as? [String: Any]
        return .server(status: error?["code"] as? Int ?? status, message: error?["message"] as? String ?? "status \(status)")
    }
}
