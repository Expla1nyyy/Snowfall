import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var overlay: Overlay?
    private var statusItem: NSStatusItem!
    private var enabled = true
    private var ecoMode = false
    private var userIntensity: Float = 1.0     // что выбрал юзер в меню
    private var lastScreenFrame: CGRect = .null

    private var toggleItem: NSMenuItem!
    private var ecoItem: NSMenuItem!
    private var fpsItems: [NSMenuItem] = []

    // MARK: цикл жизненный

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        rebuildOverlay()

        NotificationCenter.default.addObserver(
            self, selector: #selector(rebuildOverlay),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        // следим за температурой процессора
        NotificationCenter.default.addObserver(
            self, selector: #selector(thermalChanged),
            name: ProcessInfo.thermalStateDidChangeNotification, object: nil)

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

        // уведомление прилетает и на выезд дока / смену visibleFrame.
        // пересоздаём только если реально изменился frame экрана
        if overlay != nil && screen.frame.equalTo(lastScreenFrame) { return }
        lastScreenFrame = screen.frame

        overlay?.hide()
        overlay = Overlay(screen: screen)
        applyQuality()
        if !enabled { overlay?.hide() }
    }

    @objc private func suspend() { overlay?.hide() }
    @objc private func resume()  { if enabled { overlay?.show() } }

    // MARK: температура

    @objc private func thermalChanged() {
        let state = ProcessInfo.processInfo.thermalState
        let needEco = (state == .serious || state == .critical)
        if needEco != ecoMode {
            ecoMode = needEco
            applyQuality()
            refreshMenuStates()
        }
    }

    private func applyQuality() {
        // эко режет и плотность, и частоту кадров, но выбор юзера не теряет
        overlay?.view.engine.intensity = userIntensity * (ecoMode ? 0.5 : 1.0)
        overlay?.view.preferredFramesPerSecond = ecoMode ? 24 : 30
    }

    // MARK: иконка в панели меню

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "snowflake",
                                           accessibilityDescription: "Snowfall")
        statusItem.button?.toolTip = "Snowfall"

        let menu = NSMenu()

        toggleItem = NSMenuItem(title: "Снегопад", action: #selector(toggleSnow(_:)), keyEquivalent: "s")
        toggleItem.target = self
        toggleItem.state = .on
        menu.addItem(toggleItem)

        menu.addItem(.separator())

        // --- Интенсивность ---
        let intensityMenu = NSMenu()
        for (i, title) in ["Лёгкий", "Обычный", "Метель"].enumerated() {
            let it = NSMenuItem(title: title, action: #selector(setIntensity(_:)), keyEquivalent: "")
            it.target = self
            it.tag = i
            it.state = (i == 1) ? .on : .off
            intensityMenu.addItem(it)
        }
        let intensityItem = NSMenuItem(title: "Интенсивность", action: nil, keyEquivalent: "")
        intensityItem.submenu = intensityMenu          // вот так, отдельной строкой
        menu.addItem(intensityItem)

        // --- Частота кадров ---
        let fpsMenu = NSMenu()
        for fps in [24, 30, 60] {
            let it = NSMenuItem(title: "\(fps) FPS", action: #selector(setFPS(_:)), keyEquivalent: "")
            it.target = self
            it.tag = fps
            it.state = (fps == 30) ? .on : .off
            fpsMenu.addItem(it)
            fpsItems.append(it)
        }
        let fpsItem = NSMenuItem(title: "Частота кадров", action: nil, keyEquivalent: "")
        fpsItem.submenu = fpsMenu                      // и здесь
        menu.addItem(fpsItem)

        ecoItem = NSMenuItem(title: "Эко-режим (бережем старичка)",
                             action: #selector(toggleEco(_:)), keyEquivalent: "e")
        ecoItem.target = self
        ecoItem.state = .off
        menu.addItem(ecoItem)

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

    private func refreshMenuStates() {
        ecoItem?.state = ecoMode ? .on : .off
        let current = overlay?.view.preferredFramesPerSecond ?? 30
        fpsItems.forEach { $0.state = ($0.tag == current) ? .on : .off }
    }

    // MARK: действия под иконкой в панели

    @objc private func toggleSnow(_ sender: NSMenuItem) {
        enabled.toggle()
        sender.state = enabled ? .on : .off
        enabled ? overlay?.show() : overlay?.hide()
    }

    @objc private func setIntensity(_ sender: NSMenuItem) {
        let values: [Float] = [0.4, 1.0, 2.2]
        userIntensity = values[sender.tag]
        applyQuality()
        sender.menu?.items.forEach { $0.state = ($0 == sender) ? .on : .off }
    }

    @objc private func setFPS(_ sender: NSMenuItem) {
        overlay?.view.preferredFramesPerSecond = sender.tag
        fpsItems.forEach { $0.state = ($0 == sender) ? .on : .off }
    }

    @objc private func toggleEco(_ sender: NSMenuItem) {
        ecoMode.toggle()
        applyQuality()
        refreshMenuStates()
    }

    @objc private func clearSnow() {
        overlay?.view.engine.clear()
    }
}
