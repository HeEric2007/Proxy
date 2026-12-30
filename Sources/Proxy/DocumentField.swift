import ProxyCore
import SwiftUI
import UniformTypeIdentifiers

/// A box that takes pasted text or a PDF, chosen or dropped in.
struct DocumentField: View {
    let title: String
    let hint: String
    @Binding var text: String
    @State private var isImporting = false
    @State private var problem: String?

    var body: some View {
        LabeledContent(title) {
            Button("Choose PDF…") { isImporting = true }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.pdf]) { result in
            if case .success(let url) = result { load(url) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            load(url)
            return problem == nil
        }
        // Small until there is something to read, so the settings below stay in view.
        HintedEditor(text: $text, hint: hint, height: text.isEmpty ? 36 : 100)
            .onChange(of: text) { _, new in
                // Text boxes turn a dropped file into its path, so read the file instead.
                let path = new.trimmingCharacters(in: .whitespacesAndNewlines)
                guard path.hasPrefix("/") || path.hasPrefix("file://"), path.lowercased().hasSuffix(".pdf") else { return }
                if let url = path.hasPrefix("/") ? URL(filePath: path) : URL(string: path) { load(url) }
            }
        if let problem { Text(problem).foregroundStyle(.red) }
    }

    private func load(_ url: URL) {
        do {
            text = try DocumentImporter.text(from: url)
            problem = text.count < DocumentImporter.characterLimit ? nil
                : "That PDF is very long, so only the first part was added. Check that it has what you need."
        } catch {
            problem = error.localizedDescription
        }
    }
}

struct HintedEditor: View {
    @Binding var text: String
    let hint: String
    var height: CGFloat = 100

    var body: some View {
        TextEditor(text: $text)
            .font(.body)
            .scrollContentBackground(.hidden)
            .frame(height: height)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(hint).foregroundStyle(.tertiary).padding(.leading, 5).allowsHitTesting(false)
                }
            }
    }
}
