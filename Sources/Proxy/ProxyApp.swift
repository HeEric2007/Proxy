import AppKit
import SwiftUI

@main
struct ProxyApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Proxy", id: "main") {
            SetupView(model: model)
                .onAppear { delegate.model = model }
                #if DEBUG
                .task { if DemoListener.isRequested { await model.startDemo() } }
                #endif
        }
        .defaultSize(width: 560, height: 760)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    /// Closing the setup window during a call must not end the interview.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        model?.session.phase == .idle
    }
}
