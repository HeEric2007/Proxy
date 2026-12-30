/// Asks a single question outside the interview, trying each AI in turn. Throws the first problem if all fail.
public func oneAnswer(
    to message: String, systemPrompt: String, from providers: [any AIProvider]
) async throws -> String {
    var firstProblem: Error?
    for provider in providers {
        do {
            try await provider.start(systemPrompt: systemPrompt)
            var answer = ""
            for try await piece in await provider.send(message) { answer += piece }
            await provider.stop()
            try Task.checkCancellation()
            return answer
        } catch {
            await provider.stop()
            firstProblem = firstProblem ?? error
        }
    }
    throw firstProblem ?? CancellationError()
}
