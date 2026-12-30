import SwiftUI

@main
struct ProxyApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Proxy", id: "main") {
            SetupView(model: model)
        }
        .defaultSize(width: 560, height: 760)
    }
}
