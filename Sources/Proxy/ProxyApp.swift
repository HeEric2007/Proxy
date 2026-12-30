import SwiftUI

@main
struct ProxyApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Proxy", id: "main") {
            SetupView(model: model)
                #if DEBUG
                .task { if DemoListener.isRequested { await model.startDemo() } }
                #endif
        }
        .defaultSize(width: 560, height: 760)
    }
}
