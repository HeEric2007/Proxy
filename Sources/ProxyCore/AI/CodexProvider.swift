import Foundation

/// Uses ChatGPT through the Codex program already logged in on this Mac, so replies count toward that person's
/// own ChatGPT plan. Codex's tools are switched off, and it refuses to run if Codex would bill an API key.
public actor CodexProvider: AIProvider {
    public enum Failure: LocalizedError, Equatable {
        case notInstalled
        case notLoggedIn
        case wouldBillAPIKey
        case toolsStillOn
        case busy
        case stopped
        case replyFailed(String)

        public var errorDescription: String? {
            switch self {
            case .notInstalled: "Codex is not installed. Get it from developers.openai.com/codex, then log in with ChatGPT."
            case .notLoggedIn: "Codex is not logged in. Run codex login in Terminal and choose ChatGPT."
            case .wouldBillAPIKey: "Stopped: Codex is set to use a paid API key instead of your ChatGPT plan."
            case .toolsStillOn: "Stopped: Codex has tools connected that Proxy could not switch off."
            case .busy: "ChatGPT is still answering."
            case .stopped: "Codex stopped. Press Answer now to reconnect."
            case .replyFailed(let detail): "ChatGPT could not answer. \(detail)"
            }
        }
    }

    private typealias JSON = [String: Any]

    public nonisolated let name = "ChatGPT"
    private let executable: URL?
    private var process: Process?
    private var input: FileHandle?
    private var nextID = 0
    private var waiting: [Int: CheckedContinuation<Data, Error>] = [:]
    private var thread: String?
    private var reply: AsyncThrowingStream<String, Error>.Continuation?
    private var systemPrompt: String?
    /// Finished exchanges, so a replacement process knows what has been said.
    private var history: [(message: String, reply: String)] = []
    private var pending = (message: "", reply: "")

    public init(executable: URL? = CodexProvider.findExecutable()) {
        self.executable = executable
    }

    public func account() async throws -> String {
        guard let executable else { throw Failure.notInstalled }
        await stop()
        defer { shutDown(throwing: CancellationError()) }
        let plan = try await connect(executable)["planType"] as? String
        return "Logged in with a ChatGPT \(plan.map { $0 == "unknown" ? "" : "\($0.capitalized) " } ?? "")plan"
    }

    public func start(systemPrompt: String) async throws {
        await stop()
        history = []
        self.systemPrompt = systemPrompt
        do {
            try await launch(systemPrompt: systemPrompt)
        } catch {
            await stop()
            throw error
        }
    }

    public func send(_ message: String) -> AsyncThrowingStream<String, Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: String.self)
        guard reply == nil else {
            continuation.finish(throwing: Failure.busy)
            return stream
        }
        reply = continuation
        pending = (message, "")
        Task { await requestReply(to: message) }
        return stream
    }

    private func requestReply(to message: String) async {
        do {
            if process?.isRunning != true { try await relaunch() }
            guard let thread else { throw Failure.stopped }
            _ = try await request("turn/start", [
                "threadId": thread, "effort": "low", "input": [["type": "text", "text": message]],
            ])
        } catch {
            finish(throwing: error)
        }
    }

    public func stop() async {
        systemPrompt = nil
        shutDown(throwing: CancellationError())
    }

    // MARK: Connection

    private func relaunch() async throws {
        guard let systemPrompt else { throw Failure.stopped }
        let past = history.map { "\($0.message)\n\nYour reply:\n\($0.reply)" }.joined(separator: "\n\n")
        try await launch(systemPrompt: past.isEmpty ? systemPrompt
            : systemPrompt + "\n\n<interview_so_far>\n\(past)\n</interview_so_far>")
    }

    private func launch(systemPrompt: String) async throws {
        guard let executable else { throw Failure.notInstalled }
        _ = try await connect(executable)

        let servers = try await request("mcpServerStatus/list", [:])["data"] as? [JSON] ?? []
        guard servers.allSatisfy({ ($0["tools"] as? JSON ?? [:]).isEmpty }) else { throw Failure.toolsStillOn }

        let started = try await request("thread/start", [
            "baseInstructions": systemPrompt, "cwd": FileManager.default.temporaryDirectory.path, "ephemeral": true,
            "sandbox": "read-only", "approvalPolicy": "never",
        ])
        thread = (started["thread"] as? JSON)?["id"] as? String
        guard thread != nil else { throw Failure.stopped }
    }

    /// Starts Codex and returns the account it is logged in with.
    private func connect(_ executable: URL) async throws -> JSON {
        try run(executable, arguments: Self.arguments(disabling: Self.connectedTools(executable)))
        _ = try await request("initialize", ["clientInfo": ["name": "proxy", "title": "Proxy", "version": "0.1.0"]])
        try write(["method": "initialized"])

        let account = try await request("account/read", [:])["account"] as? JSON
        guard let account else { throw Failure.notLoggedIn }
        guard account["type"] as? String == "chatgpt" else { throw Failure.wouldBillAPIKey }
        return account
    }

    private func run(_ executable: URL, arguments: [String]) throws {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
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

    private func request(_ method: String, _ params: JSON) async throws -> JSON {
        nextID += 1
        let id = nextID
        let data = try await withCheckedThrowingContinuation { continuation in
            waiting[id] = continuation
            do {
                try write(["id": id, "method": method, "params": params])
            } catch {
                waiting.removeValue(forKey: id)?.resume(throwing: Failure.stopped)
            }
        }
        return try JSONSerialization.jsonObject(with: data) as? JSON ?? [:]
    }

    private func write(_ message: JSON) throws {
        guard let input else { throw Failure.stopped }
        var data = try JSONSerialization.data(withJSONObject: message, options: .withoutEscapingSlashes)
        data.append(0x0A)
        try input.write(contentsOf: data)
    }

    private func receive(_ line: String, from source: Process) {
        guard source === process,
              let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? JSON else { return }
        let id = json["id"] as? Int
        guard let method = json["method"] as? String else {
            guard let id, let continuation = waiting.removeValue(forKey: id) else { return }
            if let error = json["error"] as? JSON {
                continuation.resume(throwing: Failure.replyFailed(error["message"] as? String ?? "Try again."))
            } else {
                let result = try? JSONSerialization.data(withJSONObject: json["result"] as? JSON ?? [:])
                continuation.resume(returning: result ?? Data("{}".utf8))
            }
            return
        }
        if let id = json["id"] {
            // Codex is asking to do something. Proxy only wants text, so the answer is always no.
            try? write(["id": id, "error": ["code": -32601, "message": "Not supported"]])
            return
        }
        let params = json["params"] as? JSON ?? [:]
        switch method {
        case "item/agentMessage/delta":
            let text = params["delta"] as? String ?? ""
            pending.reply += text
            reply?.yield(text)
        case "turn/completed":
            let turn = params["turn"] as? JSON
            if turn?["status"] as? String == "completed" {
                history.append(pending)
                finish()
            } else {
                let error = turn?["error"] as? JSON
                finish(throwing: Failure.replyFailed(error?["message"] as? String ?? "Try again."))
            }
        default:
            break
        }
    }

    private func ended(_ source: Process) {
        guard source === process else { return }
        shutDown(throwing: Failure.stopped)
    }

    private func shutDown(throwing error: Error) {
        finish(throwing: error)
        for continuation in waiting.values { continuation.resume(throwing: error) }
        waiting = [:]
        thread = nil
        try? input?.close()
        input = nil
        process?.terminate()
        process = nil
    }

    private func finish(throwing error: Error? = nil) {
        reply?.finish(throwing: error)
        reply = nil
    }

    // MARK: Settings

    /// Everything Codex can do besides write text.
    private static let abilities = [
        "apps", "browser_use", "browser_use_external", "code_mode_host", "computer_use", "daemon_auto_start", "goals",
        "hooks", "image_generation", "in_app_browser", "multi_agent", "plugins", "remote_plugin", "shell_snapshot",
        "shell_tool", "skill_search", "sleep_tool", "tool_suggest", "unified_exec", "view_image", "workspace_dependencies",
    ]

    static func arguments(disabling tools: [String]) -> [String] {
        let settings = abilities.map { "features.\($0)=false" }
            + tools.map { "mcp_servers.\($0).enabled=false" }
            + ["web_search=\"disabled\"", "project_doc_max_bytes=0"]
        return ["app-server"] + settings.flatMap { ["-c", $0] }
    }

    /// Names of tools the person has added to Codex, which have to be switched off one by one.
    private static func connectedTools(_ executable: URL) throws -> [String] {
        let process = Process()
        let stdout = Pipe()
        process.executableURL = executable
        process.arguments = ["mcp", "list", "--json"]
        process.environment = planOnlyEnvironment()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let servers = try? JSONSerialization.jsonObject(with: data) as? [JSON]
        return servers?.compactMap { $0["name"] as? String } ?? []
    }

    /// Removes API keys, and adds the folders Homebrew uses because apps opened from Finder do not have them.
    static func planOnlyEnvironment(
        _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        var kept = environment.filter { key, _ in
            !key.hasPrefix("OPENAI_") && (!key.hasPrefix("CODEX_") || key == "CODEX_HOME")
        }
        kept["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin")
        return kept
    }

    public static func findExecutable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appending(path: ".local/bin/codex"), URL(filePath: "/opt/homebrew/bin/codex"),
                URL(filePath: "/usr/local/bin/codex")]
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}
