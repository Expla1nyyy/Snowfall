import Foundation
import CoreGraphics
import simd

/// инстанс это прямоугольник
struct Instance {
    var rect:  SIMD4<Float>   // cx, cy, halfW, halfH
    var shape: SIMD4<Float>   // cornerRadius, alpha, -, -
    var color: SIMD4<Float>   // r, g, b, -
}

struct Flake {
    var x: Float, y: Float, vx: Float, vy: Float
    var r: Float, a: Float, phase: Float, spin: Float
}

private let kSnowColor = SIMD3<Float>(0.97, 0.98, 1.00)
private let kMaxLedges = 4      // сколько видимых кромок держим на колонку
private let kMaxIv = 8          // сколько окон-перекрывателей помним на колонку

final class SnowEngine {

    // MARK: параметры
    var intensity: Float = 1.0
    var maxSnow: Float   = 26
    var melt: Float      = 0.10
    let colW: Float      = 4
    private let repose: Float    = 2.2
    private let edgeLeak: Float  = 0.6
    private let topIgnore: Float = 12

    // MARK: состояние
    private(set) var w: Float = 0
    private(set) var h: Float = 0
    private(set) var cols = 0

    // слой ПОЛ (док поднимает его базу, сугроб едет вместе с ним)
    private var floorBase:   [Float] = []
    private var floorTarget: [Float] = []
    private var floorSnow:   [Float] = []
    private var sFloorTarget: [Float] = []

    // слой КРОМКИ: плоские массивы cols * kMaxLedges, внутри колонки сортировка сверху вниз
    private var lID:     [Int] = []
    private var lBase:   [Float] = []
    private var lTarget: [Float] = []
    private var lSnow:   [Float] = []
    private var lCount:  [Int] = []

    // скретч нового набора кромок
    private var nID:    [Int] = []
    private var nBase:  [Float] = []
    private var nCur:   [Float] = []
    private var nSnow:  [Float] = []
    private var nCount: [Int] = []

    // интервалы окон, стоящих спереди (для проверки видимости кромки)
    private var ivTop:   [Float] = []
    private var ivBot:   [Float] = []
    private var ivCount: [Int] = []

    private var flakes: [Flake] = []
    private var maxFlakes = 600
    private var t: Float = 0
    private var spawnAcc: Float = 0
    private var sweepAcc: Float = 0
    private var relaxAcc: Float = 0

    var flakeCount: Int { flakes.count }

    // MARK: геометрия

    func resize(width: Float, height: Float) {
        guard width > 0, height > 0 else { return }
        w = width; h = height
        cols = max(1, Int(ceil(width / colW)))
        let n = cols * kMaxLedges

        floorBase   = [Float](repeating: height, count: cols)
        floorTarget = floorBase
        floorSnow   = [Float](repeating: 0, count: cols)
        sFloorTarget = floorBase

        lID     = [Int](repeating: -1, count: n)
        lBase   = [Float](repeating: 0, count: n)
        lTarget = lBase
        lSnow   = [Float](repeating: 0, count: n)
        lCount  = [Int](repeating: 0, count: cols)

        nID = lID; nBase = lBase; nCur = lBase; nSnow = lSnow; nCount = lCount

        ivTop   = [Float](repeating: 0, count: cols * kMaxIv)
        ivBot   = ivTop
        ivCount = [Int](repeating: 0, count: cols)

        maxFlakes = min(1000, max(200, Int(width * height / 2000)))
        flakes.removeAll(keepingCapacity: true)
        flakes.reserveCapacity(maxFlakes + 128)
    }

    func clear() {
        for i in 0..<floorSnow.count { floorSnow[i] = 0 }
        for i in 0..<lSnow.count { lSnow[i] = 0 }
    }

    @inline(__always) private func col(_ x: Float) -> Int {
        let c = Int(x / colW)
        return c < 0 ? 0 : (c >= cols ? cols - 1 : c)
    }
    @inline(__always) private func colX(_ c: Int) -> Float { Float(c) * colW + colW * 0.5 }
    @inline(__always) private func li(_ c: Int, _ k: Int) -> Int { c * kMaxLedges + k }

    // MARK: симуляция

    func step(dt: Float, mouse m: SIMD2<Float>, mouseVel mv: SIMD2<Float>) {
        guard cols > 0 else { return }
        t += dt

        // плавность: базы догоняют цели (док выехал — сугроб поехал за ним)
        let k = min(1.0, dt * 15.0)
        for c in 0..<cols {
            floorBase[c] += (floorTarget[c] - floorBase[c]) * k
            for j in 0..<lCount[c] {
                let i = li(c, j)
                lBase[i] += (lTarget[i] - lBase[i]) * k
            }
        }

        let wind = sin(t * 0.11) * 22 + sin(t * 0.43) * 9
        spawn(dt)
        updateFlakes(dt, wind, m, mv)

        relaxAcc += dt
        if relaxAcc >= 0.05 {
            relax(relaxAcc)
            relaxAcc = 0
        }

        sweep(dt, m, mv)

        if melt > 0 {
            for c in 0..<cols {
                floorSnow[c] = max(0, floorSnow[c] - melt * dt)
                for j in 0..<lCount[c] {
                    let i = li(c, j)
                    lSnow[i] = max(0, lSnow[i] - melt * dt)
                }
            }
        }
    }

    private func spawn(_ dt: Float) {
        spawnAcc += 70 * intensity * dt
        while spawnAcc >= 1 {
            spawnAcc -= 1
            if flakes.count >= maxFlakes { break }
            let r = Float.random(in: 0.9...3.0)
            flakes.append(Flake(x: Float.random(in: -60...(w + 60)), y: -8, vx: 0,
                                vy: 22 + r * 26 + Float.random(in: -6...6), r: r,
                                a: Float.random(in: 0.45...0.95),
                                phase: Float.random(in: 0...6.28),
                                spin: Float.random(in: 0.6...1.8)))
        }
    }

    /// idx >= 0 — кромка, -1 — пол, -2 — пока летит
    private func hit(_ c: Int, _ y: Float, _ r: Float) -> Int {
        for j in 0..<lCount[c] {
            let i = li(c, j)
            let top = lBase[i] - lSnow[i]
            if top > y { return (y + r >= top) ? i : -2 }
        }
        let ft = floorBase[c] - floorSnow[c]
        if ft > y && y + r >= ft { return -1 }
        return -2
    }

    private func updateFlakes(_ dt: Float, _ wind: Float, _ m: SIMD2<Float>, _ mv: SIMD2<Float>) {
        var i = 0
        while i < flakes.count {
            var f = flakes[i]
            f.vx += (wind - f.vx) * min(1, dt * 1.2)
            f.x  += (f.vx + sin(t * f.spin + f.phase) * 10) * dt
            f.y  += f.vy * dt

            let dx = f.x - m.x, dy = f.y - m.y, d2 = dx * dx + dy * dy
            if d2 < 6400 {
                let k = (1 - sqrt(d2) / 80) * dt * 2.5
                f.vx += mv.x * k
                f.vy = min(f.vy + mv.y * k, 420)
            }

            if f.x < -70 { f.x += w + 140 } else if f.x > w + 70 { f.x -= w + 140 }

            let c = col(f.x)
            let idx = hit(c, f.y, f.r)
            if idx != -2 {
                deposit(c, idx >= 0 ? lID[idx] : -1, r: f.r)
                flakes[i] = flakes[flakes.count - 1]; flakes.removeLast(); continue
            }
            if f.y > h + 30 {
                flakes[i] = flakes[flakes.count - 1]; flakes.removeLast(); continue
            }
            flakes[i] = f; i += 1
        }
    }

    private func deposit(_ c: Int, _ id: Int, r: Float) {
        let vol = r * r * 3.1416 / colW * 0.5     // пушистость
        addSnow(c, id, vol * 0.6)
        addSnow(c - 1, id, vol * 0.2)
        addSnow(c + 1, id, vol * 0.2)
    }

    private func addSnow(_ c: Int, _ id: Int, _ v: Float) {
        guard c >= 0 && c < cols else { return }
        if id < 0 { floorSnow[c] = min(maxSnow, floorSnow[c] + v); return }
        for j in 0..<lCount[c] {
            let i = li(c, j)
            if lID[i] == id { lSnow[i] = min(maxSnow, lSnow[i] + v); return }
        }
    }

    // MARK: лавина

    private func relax(_ dt: Float) {
        let flow = min(1.0, dt * 12)
        var i = 0
        while i < cols - 1 {
            floorExchange(i, i + 1, flow, dt)
            ledgeExchange(i, i + 1, flow, dt)
            i += 1
        }
        var j = cols - 2
        while j >= 0 {
            floorExchange(j + 1, j, flow, dt)
            ledgeExchange(j + 1, j, flow, dt)
            j -= 1
        }
    }

    private func floorExchange(_ a: Int, _ b: Int, _ flow: Float, _ dt: Float) {
        if floorSnow[a] <= 0.05 { return }
        let ta = floorBase[a] - floorSnow[a], tb = floorBase[b] - floorSnow[b]
        let diff = tb - ta
        if diff <= repose { return }

        var move = min((diff - repose) * 0.25 * flow, floorSnow[a])
        if floorBase[b] - floorBase[a] > 12 {
            move = min(move, floorSnow[a] * edgeLeak * dt)
            floorSnow[a] -= move
            spill(x: colX(b), y: ta + 3, amount: move)
        } else {
            floorSnow[a] -= move
            floorSnow[b] = min(maxSnow, floorSnow[b] + move)
        }
    }

    private func ledgeExchange(_ a: Int, _ b: Int, _ flow: Float, _ dt: Float) {
        for j in 0..<lCount[a] {
            let ia = li(a, j)
            if lSnow[ia] <= 0.05 { continue }
            let id = lID[ia]
            let ta = lBase[ia] - lSnow[ia]

            var ib = -1
            for k in 0..<lCount[b] where lID[li(b, k)] == id { ib = li(b, k); break }

            if ib >= 0 {
                let tb = lBase[ib] - lSnow[ib]
                let diff = tb - ta
                if diff <= repose { continue }
                let move = min((diff - repose) * 0.25 * flow, lSnow[ia])
                lSnow[ia] -= move
                lSnow[ib] = min(maxSnow, lSnow[ib] + move)
            } else {
                // у соседа этой кромки нет — край окна, сыплем вниз
                let move = lSnow[ia] * edgeLeak * dt
                lSnow[ia] -= move
                spill(x: colX(b), y: ta + 3, amount: move)
            }
        }
    }

    private func spill(x: Float, y: Float, amount: Float) {
        guard flakes.count < maxFlakes, Float.random(in: 0...1) < 0.3 else { return }
        let r = min(3.0, max(1.0, (amount * colW / 3.1416).squareRoot()))
        flakes.append(Flake(x: x, y: y, vx: Float.random(in: -12...12), vy: Float.random(in: 10...40),
                            r: r, a: 0.9, phase: Float.random(in: 0...6.28), spin: 1.2))
    }

    // MARK: курсор сметает

    private func sweep(_ dt: Float, _ m: SIMD2<Float>, _ mv: SIMD2<Float>) {
        let speed = simd_length(mv)
        if speed < 40 { return }
        let R: Float = 42
        var removed: Float = 0

        for c in col(m.x - R)...col(m.x + R) {
            let fall = 1 - abs(colX(c) - m.x) / R
            if fall <= 0 { continue }
            let rate = speed * dt * 0.35 * fall

            for j in 0..<lCount[c] {
                let i = li(c, j)
                if abs(lBase[i] - lSnow[i] - m.y) < 34 {
                    let take = min(lSnow[i], rate)
                    lSnow[i] -= take; removed += take
                }
            }
            if abs(floorBase[c] - floorSnow[c] - m.y) < 34 {
                let take = min(floorSnow[c], rate)
                floorSnow[c] -= take; removed += take
            }
        }

        sweepAcc += removed
        while sweepAcc > 3 {
            sweepAcc -= 3
            if flakes.count >= maxFlakes { break }
            flakes.append(Flake(x: m.x + Float.random(in: -18...18), y: m.y + Float.random(in: -10...10),
                                vx: mv.x * 0.35 + Float.random(in: -40...40),
                                vy: mv.y * 0.35 - Float.random(in: 20...90),
                                r: Float.random(in: 1.2...2.6), a: 0.95,
                                phase: Float.random(in: 0...6.28), spin: 1.5))
        }
    }

    // MARK: видимость кромок

    private func isCovered(_ c: Int, _ y: Float) -> Bool {
        for k in 0..<ivCount[c] {
            let i = c * kMaxIv + k
            if y >= ivTop[i] - 0.5 && y <= ivBot[i] + 0.5 { return true }
        }
        return false
    }

    private func addInterval(_ c: Int, _ t: Float, _ b: Float) {
        let n = ivCount[c]
        if n >= kMaxIv { return }
        ivTop[c * kMaxIv + n] = t
        ivBot[c * kMaxIv + n] = b
        ivCount[c] = n + 1
    }

    private func addLedge(_ c: Int, _ id: Int, _ base: Float) {
        let n = nCount[c]
        if n >= kMaxLedges { return }
        var pos = n
        while pos > 0 && nBase[li(c, pos - 1)] > base {
            nID[li(c, pos)] = nID[li(c, pos - 1)]
            nBase[li(c, pos)] = nBase[li(c, pos - 1)]
            pos -= 1
        }
        nID[li(c, pos)] = id
        nBase[li(c, pos)] = base
        nCount[c] = n + 1
    }

    // MARK: поверхности

    func updateSurfaces(screenRect: CGRect) {
        guard cols > 0 else { return }
        for c in 0..<cols {
            nCount[c] = 0
            ivCount[c] = 0
            sFloorTarget[c] = h
        }

        let myPID = ProcessInfo.processInfo.processIdentifier
        let screenArea = Double(screenRect.width * screenRect.height)

        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] {
            for win in list {
                guard let layer = win[kCGWindowLayer as String] as? Int, layer >= 0, layer <= 25,
                      let pid = win[kCGWindowOwnerPID as String] as? Int32, pid != myPID,
                      let alpha = win[kCGWindowAlpha as String] as? Double, alpha > 0.1,
                      let num = win[kCGWindowNumber as String] as? Int,
                      let bd = win[kCGWindowBounds as String] as? [String: Any],
                      let x = bd["X"] as? Double, let y = bd["Y"] as? Double,
                      let ww = bd["Width"] as? Double, let hh = bd["Height"] as? Double
                else { continue }

                if ww < 60 || hh < 30 { continue }

                let ownerName = win[kCGWindowOwnerName as String] as? String ?? ""
                let r = CGRect(x: x, y: y, width: ww, height: hh).intersection(screenRect)
                if r.isNull || r.width < 10 { continue }

                let top = Float(r.minY - screenRect.minY)
                let bot = Float(r.maxY - screenRect.minY)
                let c0 = col(Float(r.minX - screenRect.minX))
                let c1 = col(Float(r.maxX - screenRect.minX) - 1)
                if c1 < c0 { continue }

                // --- ДОК: узкая полоса, прилипшая к краю экрана ---
                let atBottom = (r.maxY >= screenRect.maxY - 2) && r.height <= 300
                let atLeft   = (r.minX <= screenRect.minX + 2) && r.width <= 300
                let atRight  = (r.maxX >= screenRect.maxX - 2) && r.width <= 300
                if ownerName == "Dock" && (atBottom || atLeft || atRight)
                    && Double(r.width * r.height) <= screenArea * 0.35 {
                    for c in c0...c1 {
                        sFloorTarget[c] = max(top, topIgnore)
                        addInterval(c, top, bot)
                    }
                    continue
                }

                // --- обычные окна: кромка видна, если её не накрыло окно, стоящее спереди ---
                if top < topIgnore { continue }
                for c in c0...c1 {
                    if !isCovered(c, top) { addLedge(c, num, top) }
                    addInterval(c, top, bot)
                }
            }
        }

        applySurfaces()
    }

    private func applySurfaces() {
        for c in 0..<cols {
            floorTarget[c] = sFloorTarget[c]

            // та же кромка (по ID окна) — снег остаётся и едет вместе с окном
            for k in 0..<nCount[c] {
                let i = li(c, k)
                let id = nID[i]
                var s: Float = 0
                var cur = nBase[i]
                for j in 0..<lCount[c] {
                    let o = li(c, j)
                    if lID[o] == id { s = lSnow[o]; cur = lBase[o]; break }
                }
                nSnow[i] = s
                nCur[i] = cur
            }

            // кромки, которых больше нет — осыпаем вниз
            for j in 0..<lCount[c] {
                let o = li(c, j)
                let id = lID[o]
                var still = false
                for k in 0..<nCount[c] where nID[li(c, k)] == id { still = true; break }
                if !still && lSnow[o] > 1 {
                    spill(x: colX(c), y: lBase[o] - lSnow[o] + 3, amount: lSnow[o] * 0.5)
                }
            }

            let n = nCount[c]
            for k in 0..<n {
                let i = li(c, k)
                lID[i] = nID[i]
                lBase[i] = nCur[i]
                lTarget[i] = nBase[i]
                lSnow[i] = nSnow[i]
            }
            lCount[c] = n
        }
    }

    // MARK: сборка для гпу

    func buildInstances(_ p: UnsafeMutablePointer<Instance>, capacity: Int) -> Int {
        var n = 0
        func push(_ x: Float, _ y: Float, _ hw: Float, _ hh: Float,
                  _ cr: Float, _ a: Float, _ c: SIMD3<Float>) {
            if n >= capacity { return }
            p[n] = Instance(rect: SIMD4(x, y, hw, hh), shape: SIMD4(cr, a, 0, 0), color: SIMD4(c.x, c.y, c.z, 0))
            n += 1
        }
        func cap(_ x: Float, _ base: Float, _ s: Float) {
            let hh = (s + 3) * 0.5, hw = colW * 0.78
            push(x, base - s + hh - 1.5, hw, hh, min(hw, hh), 1.0, kSnowColor)
        }

        for c in 0..<cols {
            let x = colX(c)
            for j in 0..<lCount[c] {
                let i = li(c, j)
                if lSnow[i] > 0.4 { cap(x, lBase[i], lSnow[i]) }
            }
            if floorSnow[c] > 0.4 { cap(x, floorBase[c], floorSnow[c]) }
        }

        for f in flakes { push(f.x, f.y, f.r, f.r, f.r, f.a, kSnowColor) }
        return n
    }
}
