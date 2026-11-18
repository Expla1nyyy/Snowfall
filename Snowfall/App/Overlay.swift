    import Foundation
    import AppKit

    /// прозрачный оверлей
    /// тычки проходят сквозь а мышка потом опрашивается SnowView.
    final class Overlay {

        let window: NSWindow
        let view: SnowView

        init(screen: NSScreen) {
            // NSScreen это координаты снизу и слева а CG сверху и слева.
            // для главного экрана origin = (0,0)
            let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
            let f = screen.frame
            let cgRect = CGRect(x: f.minX,
                                y: primaryHeight - f.maxY,
                                width: f.width,
                                height: f.height)

            view = SnowView(frame: CGRect(origin: .zero, size: f.size), screenRect: cgRect)

            window = NSWindow(contentRect: f,
                              styleMask: .borderless,
                              backing: .buffered,
                              defer: false,
                              screen: screen)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.ignoresMouseEvents = true          // клики сквозь
            window.isReleasedWhenClosed = false
            window.animationBehavior = .none
            window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            window.contentView = view
            window.setFrame(f, display: true)
            window.orderFrontRegardless()
        }

        func show() {
            view.isPaused = false
            window.orderFrontRegardless()
        }

        func hide() {
            view.isPaused = true
            window.orderOut(nil)
        }
    }
