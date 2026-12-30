import SwiftUI

struct AISettings: View {
    @Bindable var model: AppModel

    var body: some View {
        Picker("Connect with", selection: $model.ai) {
            ForEach(AIChoice.allCases) { Text($0.title).tag($0) }
        }
        Text(LocalizedStringKey(model.ai.explanation)).font(.callout).foregroundStyle(.secondary)
        keyField(for: model.ai)
        ConnectionRow(model: model, choice: model.ai).id(model.ai)
        if model.ai == .claudePlan || model.ai == .claudeKey {
            Picker("Model", selection: $model.model) {
                ForEach(ModelChoice.allCases) { Text($0.title).tag($0) }
            }
        }
        Picker(selection: $model.backup) {
            Text("None").tag(AIChoice?.none)
            ForEach(AIChoice.allCases.filter { $0 != .claudeKey && $0 != model.ai }) { choice in
                Text(choice.title).tag(AIChoice?.some(choice))
            }
        } label: {
            Text("Backup")
            Text("Takes over if the first one stops working. The interview is sent there only if that happens.")
        }
        if let backup = model.backup {
            keyField(for: backup)
            ConnectionRow(model: model, choice: backup).id(backup)
        }
    }

    @ViewBuilder private func keyField(for choice: AIChoice) -> some View {
        if model.keys[choice] != nil {
            SecureField("\(choice.title.replacingOccurrences(of: " API key", with: "")) key", text: Binding(
                get: { model.keys[choice] ?? "" }, set: { model.keys[choice] = $0 }), prompt: Text("Paste your key here"))
        }
    }
}
