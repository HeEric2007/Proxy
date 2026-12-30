import Foundation

public enum ConnectionProblem: LocalizedError, Equatable {
    case noReply

    public var errorDescription: String? { "No reply came back. Check your internet connection." }
}

/// Sends a tiny real message and returns how long the reply took. A login can look fine while the AI cannot
/// answer, for example when a plan has reached its limit.
public func timeReply(from provider: any AIProvider, patience: Duration = .seconds(30)) async throws -> Duration {
    let clock = ContinuousClock()
    let work = Task {
        let start = clock.now
        let reply = try await oneAnswer(
            to: "Reply with the word ready.", systemPrompt: "This is a connection test.", from: [provider])
        guard !reply.isEmpty else { throw ConnectionProblem.noReply }
        return clock.now - start
    }
    let watchdog = Task {
        try await Task.sleep(for: patience)
        work.cancel()
    }
    defer { watchdog.cancel() }
    do {
        return try await work.value
    } catch is CancellationError {
        throw ConnectionProblem.noReply
    }
}
