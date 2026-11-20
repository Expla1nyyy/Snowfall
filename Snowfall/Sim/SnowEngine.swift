import Foundation
import CoreGraphics
import simd

struct Instance {
    var quad:  SIMD4<Float>
    var body:  SIMD4<Float>
    var fx:    SIMD4<Float>
    var color: SIMD4<Float>
}

struct Flake {
    var x: Float, y: Float, vx: Float, vy: Float
    var r: Float, a: Float, phase: Float, spin: Float
}

struct SnowParams {
    var windX: Float = 0
    var windY: Float = 0
    var gust: Float = 0.45
    var density: Float = 1
    var fallSpeed: Float = 1
    var sizeScale: Float = 1
    var maxSnow: Float = 26
    var melt: Float = 0.1
    var edgeLeak: Float = 0.6
    var glow: Float = 0.35
    var softness: Float = 1
    var shovel: Bool = false
    var qualityScale: Float = 1
}

private let kSnowColor   = SIMD3<Float>(0.97, 0.98, 1.00)
private let kShadowColor = SIMD3<Float>(0.30, 0.38, 0.62)
private let kMaxLedges = 4
private let kMaxIv = 8

final class SnowEngine {

    let colW: Float = 4
    private let repose: Float = 2.2
    private let topIgnore: Float = 12

    private(set) var w: Float = 0
    private(set) var h: Float = 0
    private(set) var cols = 0

    private var p = SnowParams()

    // пол (док поднимает базу)
    private var floorBase: [Float] = []
    private var floorTarget: [Float] = []
    private var floorSnow: [Float] = []
    private var sFloorTarget: [Float] = []

    // кромки окон
    private var lID: [Int] = []
    private var lBase: [Float] = []
    private var lTarget: [Float] = []
    private var lSnow: [Float] = []
    private var lCount: [Int] = []

    private var nID: [Int] = []
    private var nBase: [Float] = []
    private var nCur: [Float] = []
    private var nSnow: [Float] = []
    private var nCount: [Int] = []

    private var ivTop: [Float] = []
    private var ivBot: [Float] = []
    private var ivCount: [Int] = []

    private let dock = DockInfo()

    private var flakes: [Flake] = []
    private var baseBudget = 500
    private var maxFlakes = 500
    private var t: Float = 0
    private var spawnAcc: Float = 0
    private var sprayAcc: Float = 0
    private var relaxAcc: Float = 0

    var flakeCount: Int { flakes.count }

    // MARK: геометрия

    func resize(width: Float, height: Float) {
        guard width > 0, height > 0 else { return }
        w = width; h = height
        cols = max(1, Int(ceil(width / colW)))
        let n = cols * kMaxLedges

        floorBase = [Float](repeating: height, count: cols)
        floorTarget = floorBase
        floorSnow = [Float](repeating: 0, count: cols)
        sFloorTarget = floorBase

        lID = [Int](repeating: -1, count: n)
        lBase = [Float](repeating: 0, count: n)
        lTarget = lBase
        lSnow = [Float](repeating: 0, count: n)
        lCount = [Int](repeating: 0, count: cols)

        nID = lID; nBase = lBase; nCur = lBase; nSnow = lSnow; nCount = lCount

        ivTop = [Float](repeating: 0, count: cols * kMaxIv)
        ivBot = ivTop
        ivCount = [Int](repeating: 0, count: cols)

        baseBudget = min(1000, max(200, Int(width * height / 2000)))
        maxFlakes = baseBudget
        flakes.removeAll(keepingCapacity: true)
        flakes.reserveCapacity(maxFlakes + 256)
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

    // MARK: шаг

    func step(dt: Float, mouse m: SIMD2<Float>, mouseVel mv: SIMD2<Float>,
              mouseDown: Bool, params: SnowParams) {
        guard cols > 0 else { return }
        p = params
        t += dt
        maxFlakes = max(80, Int(Float(baseBudget) * p.qualityScale))

        let k = min(1.0, dt * 15.0)
        for c in 0..<cols {
            floorBase[c] += (floorTarget[c] - floorBase[c]) * k
            for j in 0..<lCount[c] {
                let i = li(c, j)
                lBase[i] += (lTarget[i] - lBase[i]) * k
            }
        }

        spawn(dt)
        updateFlakes(dt, m, mv)

        relaxAcc += dt
        if relaxAcc >= 0.05 { relax(relaxAcc); relaxAcc = 0 }

        interact(dt, m, mv, mouseDown)

        if p.melt > 0 {
            for c in 0..<cols {
                floorSnow[c] = max(0, floorSnow[c] - p.melt * dt)
                for j in 0..<lCount[c] {
                    let i = li(c, j)
                    lSnow[i] = max(0, lSnow[i] - p.melt * dt)
                }
            }
        }
    }

    private func spawn(_ dt: Float) {
        spawnAcc += 70 * p.density * p.qualityScale * dt
        let fromBottom = p.windY < -25
        while spawnAcc >= 1 {
            spawnAcc -= 1
            if flakes.count >= maxFlakes { break }
            let r = Float.random(in: 0.9...3.0) * p.sizeScale
            flakes.append(Flake(x: Float.random(in: -60...(w + 60)),
                                y: fromBottom ? h + 8 : -8,
                                vx: p.windX * 0.5,
                                vy: (22 + r * 26) * p.fallSpeed + p.windY,
                                r: r,
                                a: Float.random(in: 0.45...0.95),
                                phase: Float.random(in: 0...6.28),
                                spin: Float.random(in: 0.6...1.8)))
        }
    }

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

    private func updateFlakes(_ dt: Float, _ m: SIMD2<Float>, _ mv: SIMD2<Float>) {
        let gustX = (sin(t * 0.7) * 0.6 + sin(t * 1.93) * 0.4) * p.gust * 80
        let gustY = sin(t * 0.53 + 1.7) * 0.5 * p.gust * 40

        var i = 0
        while i < flakes.count {
            var f = flakes[i]
            let sway = sin(t * f.spin + f.phase) * (6 + p.gust * 26)
            let tvx = p.windX + gustX + sway
            let tvy = (22 + f.r * 26) * p.fallSpeed + p.windY + gustY
            f.vx += (tvx - f.vx) * min(1, dt * 1.8)
            f.vy += (tvy - f.vy) * min(1, dt * 1.5)
            f.x += f.vx * dt
            f.y += f.vy * dt

            let dx = f.x - m.x, dy = f.y - m.y, d2 = dx * dx + dy * dy
            if d2 < 6400 {
                let k = (1 - sqrt(d2) / 80) * dt * 2.5
                f.vx += mv.x * k
                f.vy += mv.y * k
            }

            if f.x < -70 { f.x += w + 140 } else if f.x > w + 70 { f.x -= w + 140 }

            let c = col(f.x)
            // снизу снег не прилипает — только когда падает
            if f.vy >= -5 {
                let idx = hit(c, f.y, f.r)
                if idx != -2 {
                    deposit(c, idx >= 0 ? lID[idx] : -1, r: f.r)
                    flakes[i] = flakes[flakes.count - 1]; flakes.removeLast(); continue
                }
            }
            if f.y > h + 70 || f.y < -70 {
                flakes[i] = flakes[flakes.count - 1]; flakes.removeLast(); continue
            }
            flakes[i] = f; i += 1
        }
    }

    private func deposit(_ c: Int, _ id: Int, r: Float) {
        let vol = r * r * 3.1416 / colW * 0.5
        addSnow(c, id, vol * 0.6)
        addSnow(c - 1, id, vol * 0.2)
        addSnow(c + 1, id, vol * 0.2)
    }

    private func addSnow(_ c: Int, _ id: Int, _ v: Float) {
        guard c >= 0 && c < cols else { return }
        if id < 0 { floorSnow[c] = min(p.maxSnow, floorSnow[c] + v); return }
        for j in 0..<lCount[c] {
            let i = li(c, j)
            if lID[i] == id { lSnow[i] = min(p.maxSnow, lSnow[i] + v); return }
        }
    }

    // MARK: лавина

    private func relax(_ dt: Float) {
        let flow = min(1.0, dt * 12)
        var i = 0
        while i < cols - 1 {
            floorExchange(i, i + 1, flow, dt); ledgeExchange(i, i + 1, flow, dt); i += 1
        }
        var j = cols - 2
        while j >= 0 {
            floorExchange(j + 1, j, flow, dt); ledgeExchange(j + 1, j, flow, dt); j -= 1
        }
    }

    private func floorExchange(_ a: Int, _ b: Int, _ flow: Float, _ dt: Float) {
        if floorSnow[a] <= 0.05 { return }
        let ta = floorBase[a] - floorSnow[a], tb = floorBase[b] - floorSnow[b]
        let diff = tb - ta
        if diff <= repose { return }
        var move = min((diff - repose) * 0.25 * flow, floorSnow[a])
        if floorBase[b] - floorBase[a] > 12 {
            move = min(move, floorSnow[a] * p.edgeLeak * dt)
            floorSnow[a] -= move
            spill(x: colX(b), y: ta + 3, amount: move)
        } else {
            floorSnow[a] -= move
            floorSnow[b] = min(p.maxSnow, floorSnow[b] + move)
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
                let diff = (lBase[ib] - lSnow[ib]) - ta
                if diff <= repose { continue }
                let move = min((diff - repose) * 0.25 * flow, lSnow[ia])
                lSnow[ia] -= move
                lSnow[ib] = min(p.maxSnow, lSnow[ib] + move)
            } else {
                let move = lSnow[ia] * p.edgeLeak * dt
                lSnow[ia] -= move
                spill(x: colX(b), y: ta + 3, amount: move)
            }
        }
    }

    private func spill(x: Float, y: Float, amount: Float) {
        guard flakes.count < maxFlakes, Float.random(in: 0...1) < 0.3 else { return }
        let r = min(3.0, max(1.0, (amount * colW / 3.1416).squareRoot())) * p.sizeScale
        flakes.append(Flake(x: x, y: y, vx: Float.random(in: -12...12), vy: Float.random(in: 10...40),
                            r: r, a: 0.9, phase: Float.random(in: 0...6.28), spin: 1.2))
    }

    // MARK: варежка / лопата

    private func interact(_ dt: Float, _ m: SIMD2<Float>, _ mv: SIMD2<Float>, _ down: Bool) {
        let speed = simd_length(mv)
        var removed: Float = 0

        if p.shovel {
            if speed < 8 && !down { return }
            let R: Float = 54
            let rate = min(1, dt * 14)
            for c in col(m.x - R)...col(m.x + R) {
                let fall = 1 - abs(colX(c) - m.x) / R
                if fall <= 0 { continue }
                for j in 0..<lCount[c] {
                    let i = li(c, j)
                    if abs(lBase[i] - lSnow[i] - m.y) < 46 {
                        let take = lSnow[i] * rate * fall
                        lSnow[i] -= take; removed += take
                    }
                }
                if abs(floorBase[c] - floorSnow[c] - m.y) < 46 {
                    let take = floorSnow[c] * rate * fall
                    floorSnow[c] -= take; removed += take
                }
            }
            spray(removed, m, mv, boost: 1.5)
        } else {
            if speed < 40 { return }
            let R: Float = 42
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
            spray(removed, m, mv, boost: 1.0)
        }
    }

    private func spray(_ removed: Float, _ m: SIMD2<Float>, _ mv: SIMD2<Float>, boost: Float) {
        sprayAcc += removed
        while sprayAcc > 3 {
            sprayAcc -= 3
            if flakes.count >= maxFlakes { break }
            flakes.append(Flake(x: m.x + Float.random(in: -20...20),
                                y: m.y + Float.random(in: -12...12),
                                vx: mv.x * 0.35 * boost + Float.random(in: -50...50),
                                vy: mv.y * 0.35 * boost - Float.random(in: 20...100),
                                r: Float.random(in: 1.2...2.6) * p.sizeScale, a: 0.95,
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

    func updateSurfaces(screenRect: CGRect) {
        guard cols > 0 else { return }
        for c in 0..<cols { nCount[c] = 0; ivCount[c] = 0; sFloorTarget[c] = h }

        dock.update(screenRect: screenRect)
        if dock.visible && !dock.rect.isNull {
            let dr = dock.rect.intersection(screenRect)
            if !dr.isNull && dr.width > 10 {
                let dtop = max(Float(dr.minY - screenRect.minY), topIgnore)
                let dbot = Float(dr.maxY - screenRect.minY)
                let d0 = col(Float(dr.minX - screenRect.minX))
                let d1 = col(Float(dr.maxX - screenRect.minX) - 1)
                if d1 >= d0 {
                    for c in d0...d1 { sFloorTarget[c] = dtop; addInterval(c, dtop, dbot) }
                }
            }
        }

        let myPID = ProcessInfo.processInfo.processIdentifier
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
                if ownerName == "Dock" { continue }

                let r = CGRect(x: x, y: y, width: ww, height: hh).intersection(screenRect)
                if r.isNull || r.width < 10 { continue }

                let top = Float(r.minY - screenRect.minY)
                let bot = Float(r.maxY - screenRect.minY)
                let c0 = col(Float(r.minX - screenRect.minX))
                let c1 = col(Float(r.maxX - screenRect.minX) - 1)
                if c1 < c0 { continue }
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

            for k in 0..<nCount[c] {
                let i = li(c, k)
                let id = nID[i]
                var s: Float = 0
                var cur = nBase[i]
                for j in 0..<lCount[c] {
                    let o = li(c, j)
                    if lID[o] == id { s = lSnow[o]; cur = lBase[o]; break }
                }
                nSnow[i] = s; nCur[i] = cur
            }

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
                lID[i] = nID[i]; lBase[i] = nCur[i]
                lTarget[i] = nBase[i]; lSnow[i] = nSnow[i]
            }
            lCount[c] = n
        }
    }

    // MARK: сглаживание для рендера (сплошное одеяло вместо пилы)

    private func smoothLedge(_ c: Int, _ j: Int) -> Float {
        let i = li(c, j), id = lID[i]
        var sum = lSnow[i] * 2, wgt: Float = 2
        if c > 0 {
            for k in 0..<lCount[c - 1] where lID[li(c - 1, k)] == id {
                sum += lSnow[li(c - 1, k)]; wgt += 1; break
            }
        }
        if c < cols - 1 {
            for k in 0..<lCount[c + 1] where lID[li(c + 1, k)] == id {
                sum += lSnow[li(c + 1, k)]; wgt += 1; break
            }
        }
        return sum / wgt
    }

    private func smoothFloor(_ c: Int) -> Float {
        var sum = floorSnow[c] * 2, wgt: Float = 2
        if c > 0 && abs(floorBase[c - 1] - floorBase[c]) < 6 { sum += floorSnow[c - 1]; wgt += 1 }
        if c < cols - 1 && abs(floorBase[c + 1] - floorBase[c]) < 6 { sum += floorSnow[c + 1]; wgt += 1 }
        return sum / wgt
    }

    // MARK: сборка для гпу

    func buildInstances(_ out: UnsafeMutablePointer<Instance>, capacity: Int) -> Int {
        var n = 0
        let g = p.glow, sf = p.softness

        func push(_ x: Float, _ y: Float, _ hw: Float, _ hh: Float,
                  _ cr: Float, _ alpha: Float, _ glow: Float, _ soft: Float, _ c: SIMD3<Float>) {
            if n >= capacity { return }
            let pad = glow * 4 + soft
            out[n] = Instance(quad: SIMD4(x, y, hw + pad, hh + pad),
                              body: SIMD4(hw, hh, cr, alpha),
                              fx: SIMD4(glow, soft, 0, 0),
                              color: SIMD4(c.x, c.y, c.z, 0))
            n += 1
        }

        func cap(_ x: Float, _ base: Float, _ s: Float) {
            let hh = (s + 4) * 0.5, hw = colW * 1.35
            push(x, base - s + hh - 2, hw, hh, min(hw, hh), 1.0, g * 0.3, sf, kSnowColor)
        }
        func shade(_ x: Float, _ base: Float, _ s: Float) {
            let hh = (s + 4) * 0.5, hw = colW * 1.35 + 1
            push(x, base - s + hh + 1, hw, hh, min(hw, hh), 0.16, 0, sf + 1.5, kShadowColor)
        }

        // мягкая тень под одеялом
        for c in 0..<cols {
            let x = colX(c)
            for j in 0..<lCount[c] {
                let s = smoothLedge(c, j)
                if s > 0.4 { shade(x, lBase[li(c, j)], s) }
            }
            let fs = smoothFloor(c)
            if fs > 0.4 { shade(x, floorBase[c], fs) }
        }
        // само одеяло
        for c in 0..<cols {
            let x = colX(c)
            for j in 0..<lCount[c] {
                let s = smoothLedge(c, j)
                if s > 0.4 { cap(x, lBase[li(c, j)], s) }
            }
            let fs = smoothFloor(c)
            if fs > 0.4 { cap(x, floorBase[c], fs) }
        }
        // снежинки
        for f in flakes {
            push(f.x, f.y, f.r, f.r, f.r, f.a, g, sf, kSnowColor)
        }
        return n
    }
}
