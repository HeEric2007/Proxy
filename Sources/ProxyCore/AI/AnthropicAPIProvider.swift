import Foundation

/// Uses Claude with a pay-as-you-go API key from the Claude Console.
public actor AnthropicAPIProvider: AIProvider {
    public enum Failure: LocalizedError, Equatable {
        case missingKey
        case declined
        case server(status: Int, message: String)

        public var errorDescription: String? {
            switch self {
            case .missingKey: "Add a Claude API key first."
            case .declined: "Claude declined to answer that part of the conversation."
            case .server(401, _): "That API key was not accepted."
            case .server(402, _): "This API account has a billing problem. Check the Claude Console."
            case .server(429, _): "This API key has hit its rate or spending limit."
            case .server(529, _): "Claude is overloaded right now. Try again in a moment."
            case .server(_, let message): "Claude returned an error: \(message)"
            }
        }
    }

    public nonisolated let name = "Claude"
    private let key: String
    private let model: String
    private let session: URLSession
    private var systemPrompt = ""
    private var history: [[String: String]] = []

    public init(key: String, model: String = "claude-sonnet-5-6", session: URLSession = .shared) {
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        self.model = model
        self.session = session
    }

    /// Looks the model up, which is free.
    public func account() async throws -> String {
        guard !key.isEmpty else { throw Failure.missingKey }
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models/\(model)")!)
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Self.failure(status: status, body: String(decoding: data, as: UTF8.self)) }
        return "Anthropic accepted this key"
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
        let messages = history + [["role": "user", "content": message]]
        let request = try Self.request(key: key, model: model, systemPrompt: systemPrompt, messages: messages)
        let (bytes, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var body = ""
            for try await line in bytes.lines { body += line }
            throw Self.failure(status: status, body: body)
        }
        var text = ""
        for try await line in bytes.lines {
            switch try Self.event(from: line) {
            case .text(let piece):
                text += piece
                onText(piece)
            case .declined: throw Failure.declined
            case nil: break
            }
        }
        // Only whole exchanges are remembered, so a failed one can be sent again.
        if !text.isEmpty { history = messages + [["role": "assistant", "content": text]] }
    }

    static func request(
        key: String, model: String, systemPrompt: String, messages: [[String: String]]
    ) throws -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 8000,
            "stream": true,
            "system": systemPrompt,
            "cache_control": ["type": "ephemeral"],
            "output_config": ["effort": "low"],
            "messages": messages,
        ]
        // Interviews for security jobs can trip the safety filter by mistake. Haiku has no fallback model.
        if !model.contains("haiku") {
            body["fallbacks"] = "default"
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    enum Event: Equatable {
        case text(String)
        case declined
    }

    static func event(from line: String) throws -> Event? {
        guard line.hasPrefix("data:"),
              let json = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any]
        else { return nil }
        let delta = json["delta"] as? [String: Any]
        switch json["type"] as? String {
        case "content_block_delta" where delta?["type"] as? String == "text_delta":
            return (delta?["text"] as? String).map(Event.text)
        case "message_delta" where delta?["stop_reason"] as? String == "refusal":
            return .declined
        case "error":
            throw failure(status: 200, body: String(line.dropFirst(5)))
        default:
            return nil
        }
    }

    private static func failure(status: Int, body: String) -> Failure {
        let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]
        let error = json?["error"] as? [String: Any]
        // Errors during a reply arrive after a 200, so use the error's type instead.
        let status = switch error?["type"] as? String {
        case "overloaded_error": 529
        case "rate_limit_error": 429
        default: status
        }
        return .server(status: status, message: error?["message"] as? String ?? "status \(status)")
    }
}
