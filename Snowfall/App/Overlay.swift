import Foundation
import AppKit

/// прозрачный оверлей, тычки проходят сквозь
final class Overlay {

    let window: NSWindow
    let view: SnowView

    init(screen: NSScreen, settings: SnowSettings) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let f = screen.frame
        let cgRect = CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)

        view = SnowView(frame: CGRect(origin: .zero, size: f.size),
                        screenRect: cgRect, settings: settings)

        window = NSWindow(contentRect: f, styleMask: .borderless,
                          backing: .buffered, defer: false, screen: screen)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.contentView = view
        window.setFrame(f, display: true)
        window.orderFrontRegardless()
    }

    func apply(visible: Bool, paused: Bool, fps: Int) {
        view.preferredFramesPerSecond = fps
        view.isPaused = paused || !visible
        if visible { window.orderFrontRegardless() } else { window.orderOut(nil) }
    }
}
