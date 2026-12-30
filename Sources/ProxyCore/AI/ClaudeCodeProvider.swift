import Foundation

/// Uses Claude through the Claude Code program already logged in on this Mac, so replies count toward
/// that person's own Claude plan. It refuses to run if Claude Code would bill an API key instead.
public actor ClaudeCodeProvider: AIProvider {
    public enum Failure: LocalizedError, Equatable {
        case notInstalled
        case notLoggedIn
        case wouldBillAPIKey
        case busy
        case stopped(String)
        case replyFailed(String)

        public var errorDescription: String? {
            switch self {
            case .notInstalled: "Claude Code is not installed. Get it from claude.com/claude-code, then log in."
            case .notLoggedIn: "Claude Code is not logged in with a Claude plan. Run claude in Terminal and log in."
            case .wouldBillAPIKey: "Stopped: Claude Code is set to use a paid API key instead of your plan."
            case .busy: "Claude is still answering."
            case .stopped(let detail): "Claude Code stopped. \(detail)"
            case .replyFailed(let detail): "Claude could not answer. \(detail)"
            }
        }
    }

    public nonisolated let name = "Claude"
    private let model: String
    private let executable: URL?
    private var process: Process?
    private var input: FileHandle?
    private var reply: AsyncThrowingStream<String, Error>.Continuation?
    private var systemPrompt: String?
    /// Finished exchanges, so a replacement process knows what has been said.
    private var history: [(message: String, reply: String)] = []
    private var pending = (message: "", reply: "")

    public init(model: String = "sonnet", executable: URL? = ClaudeCodeProvider.findExecutable()) {
        self.model = model
        self.executable = executable
    }

    public func account() throws -> String {
        guard let executable else { throw Failure.notInstalled }
        let plan = try Self.checkLogin(executable)
        return "Logged in with a Claude \(plan.map { "\($0.capitalized) " } ?? "")plan"
    }

    public func start(systemPrompt: String) async throws {
        await stop()
        history = []
        self.systemPrompt = systemPrompt
        try launch(systemPrompt: systemPrompt)
    }

    /// Claude Code can exit during a long call. This starts it again with the conversation so far.
    private func relaunch() throws {
        guard let systemPrompt else { throw Failure.stopped("Start the interview again.") }
        let past = history.map { "\($0.message)\n\nYour reply:\n\($0.reply)" }.joined(separator: "\n\n")
        try launch(systemPrompt: past.isEmpty ? systemPrompt
            : systemPrompt + "\n\n<interview_so_far>\n\(past)\n</interview_so_far>")
    }

    private func launch(systemPrompt: String) throws {
        guard let executable else { throw Failure.notInstalled }
        try Self.checkLogin(executable)

        let process = Process()
        process.executableURL = executable
        process.arguments = [
            "-p", "--input-format", "stream-json", "--output-format", "stream-json",
            "--verbose", "--include-partial-messages",
            "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands",
            "--no-session-persistence", "--effort", "low", "--model", model,
            "--system-prompt", systemPrompt,
        ]
        process.environment = Self.planOnlyEnvironment()
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        // Writing to a process that has exited should give an error, not end the app.
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
        self.process = process
        input = stdin.fileHandleForWriting

        let output = stdout.fileHandleForReading
        Task { [weak self] in
            for await line in output.outputLines { await self?.receive(line, from: process) }
            await self?.ended(process)
        }
    }

    public func send(_ message: String) -> AsyncThrowingStream<String, Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: String.self)
        guard reply == nil else {
            continuation.finish(throwing: Failure.busy)
            return stream
        }
        do {
            if process?.isRunning != true { try relaunch() }
            guard let input else { throw Failure.stopped("Press Answer now to reconnect.") }
            let body: [String: Any] = ["type": "user", "message": ["role": "user", "content": message]]
            var data = try JSONSerialization.data(withJSONObject: body)
            data.append(0x0A)
            try input.write(contentsOf: data)
            reply = continuation
            pending = (message, "")
        } catch let failure as Failure {
            continuation.finish(throwing: failure)
        } catch {
            continuation.finish(throwing: Failure.stopped(error.localizedDescription))
        }
        return stream
    }

    public func stop() async {
        finish(throwing: CancellationError())
        systemPrompt = nil
        try? input?.close()
        input = nil
        process?.terminate()
        process = nil
    }

    private func receive(_ line: String, from source: Process) {
        guard source === process else { return }
        switch Self.event(from: line) {
        case .text(let text):
            pending.reply += text
            reply?.yield(text)
        case .done:
            history.append(pending)
            finish()
        case .failed(let detail): finish(throwing: Failure.replyFailed(detail))
        case .billsAPIKey:
            finish(throwing: Failure.wouldBillAPIKey)
            process?.terminate()
        case nil: break
        }
    }

    private func ended(_ source: Process) {
        guard source === process else { return }
        finish(throwing: Failure.stopped("Press Answer now to reconnect."))
        process = nil
        input = nil
    }

    private func finish(throwing error: Error? = nil) {
        reply?.finish(throwing: error)
        reply = nil
    }

    enum Event: Equatable {
        case text(String)
        case done
        case failed(String)
        case billsAPIKey
    }

    static func event(from line: String) -> Event? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return nil }
        switch json["type"] as? String {
        case "system" where json["subtype"] as? String == "init":
            let source = json["apiKeySource"] as? String ?? "none"
            return source == "none" ? nil : .billsAPIKey
        case "stream_event":
            let delta = (json["event"] as? [String: Any])?["delta"] as? [String: Any]
            guard delta?["type"] as? String == "text_delta", let text = delta?["text"] as? String else { return nil }
            return .text(text)
        case "result":
            guard json["is_error"] as? Bool == true else { return .done }
            return .failed(json["result"] as? String ?? "Try again.")
        default:
            return nil
        }
    }

    /// Checks the login type before any message is sent. Returns the plan's name.
    @discardableResult
    private static func checkLogin(_ executable: URL) throws -> String? {
        let process = Process()
        let stdout = Pipe()
        process.executableURL = executable
        process.arguments = ["auth", "status"]
        process.environment = planOnlyEnvironment()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let status = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard status?["loggedIn"] as? Bool == true else { throw Failure.notLoggedIn }
        guard status?["authMethod"] as? String == "claude.ai" else { throw Failure.wouldBillAPIKey }
        return status?["subscriptionType"] as? String
    }

    /// Removes settings that would switch Claude Code from the plan to paid API access.
    static func planOnlyEnvironment(
        _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        environment.filter { key, _ in
            !key.hasPrefix("ANTHROPIC_") && !key.hasPrefix("CLAUDE_CODE_") && key != "CLAUDECODE"
        }
    }

    /// Looks for the normal install first, then the copy inside the VS Code extension.
    public static func findExecutable() -> URL? {
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser
        let installed = [
            home.appending(path: ".local/bin/claude"),
            URL(filePath: "/opt/homebrew/bin/claude"),
            URL(filePath: "/usr/local/bin/claude"),
        ]
        let extensions = home.appending(path: ".vscode/extensions")
        let bundled = ((try? files.contentsOfDirectory(atPath: extensions.path)) ?? [])
            .filter { $0.hasPrefix("anthropic.claude-code-") }
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            .map { extensions.appending(path: "\($0)/resources/native-binary/claude") }
        return (installed + bundled).first { files.isExecutableFile(atPath: $0.path) }
    }
}
