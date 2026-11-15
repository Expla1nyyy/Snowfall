import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var overlay: Overlay?
    private var statusItem: NSStatusItem!
    private var enabled = true
    private var lastScreenFrame: CGRect = .null

    // MARK: цикл жизненный
    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        rebuildOverlay()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(rebuildOverlay),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil)

        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(suspend),
                        name: .init("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(resume),
                        name: .init("com.apple.screenIsUnlocked"), object: nil)

        let wnc = NSWorkspace.shared.notificationCenter
        wnc.addObserver(self, selector: #selector(suspend),
                        name: NSWorkspace.screensDidSleepNotification, object: nil)
        wnc.addObserver(self, selector: #selector(resume),
                        name: NSWorkspace.screensDidWakeNotification, object: nil)
        wnc.addObserver(self, selector: #selector(suspend),
                        name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        wnc.addObserver(self, selector: #selector(resume),
                        name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        overlay?.hide()
    }

    // MARK: оверлейчик

    @objc private func rebuildOverlay() {
        guard let screen = NSScreen.screens.first else { return }

        // Уведомление прилетает и на выезд дока / смену visibleFrame.
        // Пересоздаём оверлей только если реально изменился frame экрана,
        // иначе снег будет сбрасываться каждый раз, когда тронешь док.
        if overlay != nil && screen.frame.equalTo(lastScreenFrame) { return }
        lastScreenFrame = screen.frame

        overlay?.hide()
        overlay = Overlay(screen: screen)
        if !enabled { overlay?.hide() }
    }

    @objc private func suspend() { overlay?.hide() }
    @objc private func resume()  { if enabled { overlay?.show() } }

    // MARK: иконка в панели меню

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "snowflake",
                                           accessibilityDescription: "Snowfall")
        statusItem.button?.toolTip = "Snowfall"

        let menu = NSMenu()

        let toggle = NSMenuItem(title: "Снегопад", action: #selector(toggleSnow(_:)), keyEquivalent: "s")
        toggle.target = self
        toggle.state = .on
        menu.addItem(toggle)

        menu.addItem(.separator())

        let intensityMenu = NSMenu()
        for (i, title) in ["Лёгкий", "Обычный", "Метель"].enumerated() {
            let it = NSMenuItem(title: title, action: #selector(setIntensity(_:)), keyEquivalent: "")
            it.target = self
            it.tag = i
            it.state = (i == 1) ? .on : .off
            intensityMenu.addItem(it)
        }
        let intensityItem = NSMenuItem(title: "Интенсивность", action: nil, keyEquivalent: "")
        intensityItem.submenu = intensityMenu
        menu.addItem(intensityItem)

        let fpsMenu = NSMenu()
        for fps in [30, 60] {
            let it = NSMenuItem(title: "\(fps) FPS", action: #selector(setFPS(_:)), keyEquivalent: "")
            it.target = self
            it.tag = fps
            it.state = (fps == 60) ? .on : .off
            fpsMenu.addItem(it)
        }
        let fpsItem = NSMenuItem(title: "Частота кадров", action: nil, keyEquivalent: "")
        fpsItem.submenu = fpsMenu
        menu.addItem(fpsItem)

        menu.addItem(.separator())

        let clear = NSMenuItem(title: "Смести весь снег", action: #selector(clearSnow), keyEquivalent: "k")
        clear.target = self
        menu.addItem(clear)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Выход", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)

        statusItem.menu = menu
    }

    // MARK: действия под иконкой в панели

    @objc private func toggleSnow(_ sender: NSMenuItem) {
        enabled.toggle()
        sender.state = enabled ? .on : .off
        enabled ? overlay?.show() : overlay?.hide()
    }

    @objc private func setIntensity(_ sender: NSMenuItem) {
        let values: [Float] = [0.4, 1.0, 2.2]
        overlay?.view.engine.intensity = values[sender.tag]
        sender.menu?.items.forEach { $0.state = ($0 == sender) ? .on : .off }
    }

    @objc private func setFPS(_ sender: NSMenuItem) {
        overlay?.view.preferredFramesPerSecond = sender.tag
        sender.menu?.items.forEach { $0.state = ($0 == sender) ? .on : .off }
    }

    @objc private func clearSnow() {
        overlay?.view.engine.clear()
    }
}
