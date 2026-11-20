import Foundation
import AppKit
import Darwin

/// Геометрия дока.
/// CGWindowList её не отдаёт: док рисует внутри полноэкранного окна layer=20.
/// Поэтому: полосу берём из CoreDockGetRect (приватный SPI, без разрешений),
/// а «выехал / спрятан» вычисляем по положению курсора.
final class DockInfo {

    private typealias RectFn = @convention(c) (UnsafeMutablePointer<CGRect>) -> Void
    private typealias AutoFn = @convention(c) () -> UInt8

    private let getRect: RectFn?
    private let getAuto: AutoFn?

    private var orientation = "bottom"
    private var autohide = false
    private var tilesize: Double = 48
    private var prefsTime: TimeInterval = 0

    private var armed = false
    private var lastNear: TimeInterval = -100

    /// полоса дока в CG-координатах (сверху-слева) и показывается ли она сейчас
    private(set) var rect: CGRect = .null
    private(set) var visible = false

    init() {
        // на случай если HIServices ещё не загружен в процесс
        _ = dlopen("/System/Library/Frameworks/ApplicationServices.framework/"
                 + "Frameworks/HIServices.framework/HIServices", RTLD_NOW)
        let h = dlopen(nil, RTLD_NOW)
        if let s = dlsym(h, "CoreDockGetRect") {
            getRect = unsafeBitCast(s, to: RectFn.self)
        } else { getRect = nil }
        if let s = dlsym(h, "CoreDockGetAutoHideEnabled") {
            getAuto = unsafeBitCast(s, to: AutoFn.self)
        } else { getAuto = nil }
        readPrefs()
    }

    // MARK: настройки дока

    private func pref(_ key: String) -> Any? {
        CFPreferencesCopyAppValue(key as CFString, "com.apple.dock" as CFString) as Any?
    }

    private func readPrefs() {
        orientation = (pref("orientation") as? String) ?? "bottom"
        let ts = (pref("tilesize") as? Double) ?? 48
        tilesize = ts >= 16 ? ts : 48
        if let f = getAuto {
            autohide = (f() != 0)
        } else {
            autohide = (pref("autohide") as? Bool) ?? false
        }
    }

    // MARK: обновление

    func update(screenRect: CGRect) {
        let now = CACurrentMediaTime()
        if now - prefsTime > 5 { prefsTime = now; readPrefs() }

        var raw = CGRect.null
        if let f = getRect {
            var tmp = CGRect.zero
            f(&tmp)
            if tmp.width > 1 && tmp.height > 1 { raw = tmp }
        }
        if raw.isNull { raw = estimate(screenRect) }

        // нормализуем: для нижнего дока верх = низ экрана минус толщина,
        // это не зависит от того, в каких координатах SPI вернул прямоугольник
        let sw = screenRect.width, sh = screenRect.height
        var strip = CGRect.null
        switch orientation {
        case "left":
            let dw = min(max(raw.width, 30), 300)
            strip = CGRect(x: screenRect.minX, y: screenRect.minY + 25, width: dw, height: sh - 25)
        case "right":
            let dw = min(max(raw.width, 30), 300)
            strip = CGRect(x: screenRect.maxX - dw, y: screenRect.minY + 25, width: dw, height: sh - 25)
        default:
            let dh = min(max(raw.height, 20), 200)
            let dw = min(max(raw.width, 100), sw)
            let x0 = (raw.width > 1 && raw.width <= sw) ? raw.minX : (sw - dw) * 0.5
            strip = CGRect(x: screenRect.minX + x0, y: screenRect.maxY - dh, width: dw, height: dh)
        }
        rect = strip

        if !autohide {
            visible = true
            armed = true
            return
        }

        // курсор в CG-координатах
        let g = NSEvent.mouseLocation
        let ph = NSScreen.screens.first?.frame.height ?? sh
        let m = CGPoint(x: g.x, y: ph - g.y)

        let nearEdge: Bool
        switch orientation {
        case "left":  nearEdge = m.x <= screenRect.minX + 3
        case "right": nearEdge = m.x >= screenRect.maxX - 3
        default:      nearEdge = m.y >= screenRect.maxY - 3
        }

        // док выезжает только от тычка в край, дальше держится пока курсор на нём
        if nearEdge { armed = true; lastNear = now }
        if armed {
            if strip.insetBy(dx: -8, dy: -8).contains(m) { lastNear = now }
            if now - lastNear > 0.2 { armed = false }
        }
        visible = armed
    }

    // MARK: запасной вариант, если SPI не нашёлся

    private func estimate(_ screenRect: CGRect) -> CGRect {
        let apps = (pref("persistent-apps") as? [Any])?.count ?? 12
        let others = (pref("persistent-others") as? [Any])?.count ?? 2
        let showRecents = (pref("show-recents") as? Bool) ?? true
        let recents = showRecents ? ((pref("recent-apps") as? [Any])?.count ?? 0) : 0
        let tiles = CGFloat(apps + others + recents + 1)   // +1 = корзина
        let len = tiles * CGFloat(tilesize) * 1.12 + 30
        let thick = CGFloat(tilesize) + 16

        switch orientation {
        case "left", "right":
            return CGRect(x: 0, y: 0, width: thick, height: min(len, screenRect.height))
        default:
            let w = min(len, screenRect.width)
            return CGRect(x: (screenRect.width - w) * 0.5,
                          y: screenRect.height - thick, width: w, height: thick)
        }
    }
}
