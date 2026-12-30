/// An AI that remembers the conversation and streams its replies.
public protocol AIProvider: Sendable {
    /// What to call it on screen.
    nonisolated var name: String { get }
    /// Checks the login or key without using any allowance, and describes it. For use before `start`.
    func account() async throws -> String
    /// Gets ready ahead of the first message so that reply is not slowed down.
    func start(systemPrompt: String) async throws
    /// Yields pieces of the reply as they arrive.
    func send(_ message: String) async -> AsyncThrowingStream<String, Error>
    func stop() async
}
