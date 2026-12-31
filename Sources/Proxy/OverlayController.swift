import AppKit
import SwiftUI

/// A panel that stays above the call, including full-screen calls, without taking keyboard focus.
/// It is an ordinary window, so it shows up in screen shares.
@MainActor
final class OverlayController {
    private let panel: NSPanel

    init(model: AppModel) {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 560),
            styleMask: [.titled, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered, defer: true)
        panel.title = "Proxy"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentMinSize = NSSize(width: 320, height: 320)
        let content = NSHostingView(rootView: OverlayView(model: model))
        // The panel sets its own limits, so there is no need to measure the advice for them on every change.
        content.sizingOptions = []
        panel.contentView = content
        if !panel.setFrameUsingName("Overlay"), let screen = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - 420, y: screen.maxY - 20))
        }
        panel.setFrameAutosaveName("Overlay")
    }

    func show() { panel.orderFrontRegardless() }
    func hide() { panel.orderOut(nil) }
}
