import ProxyCore
import SwiftUI

/// Says whether an AI is ready to use, and can prove it by getting a real reply.
struct ConnectionRow: View {
    let model: AppModel
    let choice: AIChoice

    private enum Status: Equatable {
        case checking, missingKey, loggedIn(String), testing, works(seconds: Double), failed(String)
    }

    /// Checks again when a key is edited, or on returning to Proxy after fixing a login.
    private struct Trigger: Equatable {
        var key: String?
        var returns = 0
    }

    @State private var status = Status.checking
    @State private var returns = 0

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            label
            Spacer()
            Button("Test") { Task { await test() } }
                .disabled(status == .checking || status == .testing || status == .missingKey)
                .help("Sends one short message to make sure \(choice.title) answers")
        }
        .task(id: Trigger(key: model.keys[choice], returns: returns)) { await check() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if case .failed = status { returns += 1 }
        }
    }

    @ViewBuilder private var label: some View {
        switch status {
        case .checking: Text("Checking \(choice.title)…").foregroundStyle(.secondary)
        case .testing: Text("Waiting for a reply…").foregroundStyle(.secondary)
        case .missingKey: Label("Add a key to connect", systemImage: "key").foregroundStyle(.secondary)
        case .loggedIn(let account): Label(account, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .works(let seconds):
            Label("Working. Replied in \(seconds.formatted(.number.precision(.fractionLength(1)))) seconds.",
                  systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed(let reason):
            Label(reason, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
        }
    }

    private func check() async {
        guard model.hasKeyIfNeeded(choice) else { return status = .missingKey }
        status = .checking
        do {
            // Waits for typing to stop.
            if model.keys[choice] != nil { try await Task.sleep(for: .milliseconds(600)) }
            let account = try await model.provider(for: choice).account()
            if !Task.isCancelled { status = .loggedIn(account) }
        } catch {
            if !Task.isCancelled { status = .failed(error.localizedDescription) }
        }
    }

    private func test() async {
        status = .testing
        do {
            let time = try await timeReply(from: model.provider(for: choice))
            status = .works(seconds: time / .seconds(1))
        } catch {
            status = .failed(error.localizedDescription)
        }
    }
}
