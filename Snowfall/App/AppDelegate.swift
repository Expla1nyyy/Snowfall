import AppKit
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {

    private let settings = SnowSettings()
    private var overlay: Overlay?
    private var panel: ControlPanel?
    private var statusItem: NSStatusItem!
    private var suspended = false
    private var bag = Set<AnyCancellable>()
    private var lastScreenFrame: CGRect = .null

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = statusItem.button {
            b.image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "Snowfall")
            b.toolTip = "Snowfall — панель управления"
            b.target = self
            b.action = #selector(togglePanel)
        }

        rebuildOverlay()

        panel = ControlPanel(settings: settings,
                             onClear: { [weak self] in self?.overlay?.view.engine.clear() },
                             onQuit: { NSApp.terminate(nil) })

        settings.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.applyRuntime() }
            .store(in: &bag)

        NotificationCenter.default.addObserver(
            self, selector: #selector(rebuildOverlay),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(thermalChanged),
            name: ProcessInfo.thermalStateDidChangeNotification, object: nil)

        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(suspend), name: .init("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(resume), name: .init("com.apple.screenIsUnlocked"), object: nil)

        let wnc = NSWorkspace.shared.notificationCenter
        wnc.addObserver(self, selector: #selector(suspend), name: NSWorkspace.screensDidSleepNotification, object: nil)
        wnc.addObserver(self, selector: #selector(resume), name: NSWorkspace.screensDidWakeNotification, object: nil)
        wnc.addObserver(self, selector: #selector(suspend), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        wnc.addObserver(self, selector: #selector(resume), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        overlay?.apply(visible: false, paused: true, fps: 30)
    }

    @objc private func togglePanel() {
        guard let b = statusItem.button else { return }
        panel?.toggle(under: b)
    }

    @objc private func rebuildOverlay() {
        guard let screen = NSScreen.screens.first else { return }
        if overlay != nil && screen.frame.equalTo(lastScreenFrame) { return }
        lastScreenFrame = screen.frame
        overlay?.apply(visible: false, paused: true, fps: 30)
        overlay = Overlay(screen: screen, settings: settings)
        applyRuntime()
    }

    @objc private func suspend() { suspended = true; panel?.hide(); applyRuntime() }
    @objc private func resume()  { suspended = false; applyRuntime() }

    @objc private func thermalChanged() {
        let st = ProcessInfo.processInfo.thermalState
        if (st == .serious || st == .critical) && settings.quality > 0 { settings.quality = 0 }
    }

    private func applyRuntime() {
        overlay?.apply(visible: !suspended, paused: settings.paused, fps: settings.fps)
        statusItem?.button?.contentTintColor = settings.paused ? .systemOrange : nil
    }
}
