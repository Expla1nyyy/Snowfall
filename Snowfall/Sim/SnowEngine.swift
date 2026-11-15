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
    var x: Float
    var y: Float
    var vx: Float
    var vy: Float
    var r: Float
    var a: Float
    var phase: Float
    var spin: Float
}

private let kSnowColor = SIMD3<Float>(0.97, 0.98, 1.00)

final class SnowEngine {

    // MARK: пармаетры
    var intensity: Float = 1.0
    var maxSnow: Float   = 26       // максимальная высота сугроба, px
    var melt: Float      = 0.10     // таяние, px/сек (0 = никогда)
    let colW: Float      = 4
    private let repose: Float    = 2.2   // перепад высот, при котором снег ползёт
    private let edgeLeak: Float  = 0.6   // скорость осыпания с края окна
    private let topIgnore: Float = 12    // поверхности выше этой линии игнорируем

    // MARK: - состояние
    private(set) var w: Float = 0
    private(set) var h: Float = 0
    private(set) var cols = 0

    private var baseY: [Float] = []       // поверхность под снегом
    private var snow:  [Float] = []       // высота сугроба в колонке
    private var surfID: [Int] = []        // ID окна поверхности (-1 = земля)
    private var scratchBase: [Float] = []
    private var scratchID: [Int] = []
    private var taken: [Bool] = []

    private var flakes: [Flake] = []
    private var maxFlakes = 800
    private var t: Float = 0
    private var spawnAcc: Float = 0
    private var sweepAcc: Float = 0

    var flakeCount: Int { flakes.count }

    // MARK: вспомнил, геометрия

    func resize(width: Float, height: Float) {
        guard width > 0, height > 0 else { return }
        w = width
        h = height
        cols = max(1, Int(ceil(width / colW)))
        baseY = [Float](repeating: height, count: cols)
        snow  = [Float](repeating: 0, count: cols)
        surfID = [Int](repeating: -1, count: cols)
        scratchBase = baseY
        scratchID = surfID
        taken = [Bool](repeating: false, count: cols)
        maxFlakes = min(1500, max(250, Int(width * height / 1800)))
        flakes.removeAll(keepingCapacity: true)
        flakes.reserveCapacity(maxFlakes + 128)
    }

    func clear() {
        for i in 0..<cols { snow[i] = 0 }
    }

    @inline(__always)
    private func col(_ x: Float) -> Int {
        let c = Int(x / colW)
        return c < 0 ? 0 : (c >= cols ? cols - 1 : c)
    }

    // MARK: симуляция

    func step(dt: Float, mouse m: SIMD2<Float>, mouseVel mv: SIMD2<Float>) {
        guard cols > 0 else { return }
        t += dt
        let wind = sin(t * 0.11) * 22 + sin(t * 0.43) * 9

        spawn(dt)
        updateFlakes(dt, wind, m, mv)
        relax(dt)
        sweep(dt, m, mv)

        if melt > 0 {
            for i in 0..<cols { snow[i] = max(0, snow[i] - melt * dt) }
        }
    }

    private func spawn(_ dt: Float) {
        spawnAcc += 70 * intensity * dt
        while spawnAcc >= 1 {
            spawnAcc -= 1
            if flakes.count >= maxFlakes { break }
            let r = Float.random(in: 0.9...3.0)
            flakes.append(Flake(x: Float.random(in: -60...(w + 60)),
                                y: -8,
                                vx: 0,
                                vy: 22 + r * 26 + Float.random(in: -6...6),
                                r: r,
                                a: Float.random(in: 0.45...0.95),
                                phase: Float.random(in: 0...6.28),
                                spin: Float.random(in: 0.6...1.8)))
        }
    }

    private func updateFlakes(_ dt: Float, _ wind: Float, _ m: SIMD2<Float>, _ mv: SIMD2<Float>) {
        var i = 0
        while i < flakes.count {
            var f = flakes[i]
            f.vx += (wind - f.vx) * min(1, dt * 1.2)
            f.x  += (f.vx + sin(t * f.spin + f.phase) * 10) * dt
            f.y  += f.vy * dt

            // курсор раздувает летящий снег в радиусе 80px
            let dx = f.x - m.x
            let dy = f.y - m.y
            let d2 = dx * dx + dy * dy
            if d2 < 6400 {
                let k = (1 - sqrt(d2) / 80) * dt * 2.5
                f.vx += mv.x * k
                f.vy = min(f.vy + mv.y * k, 420)
            }

            if f.x < -70 { f.x += w + 140 }
            else if f.x > w + 70 { f.x -= w + 140 }

            let c = col(f.x)
            if f.y + f.r >= baseY[c] - snow[c] {
                deposit(c, r: f.r)
                flakes[i] = flakes[flakes.count - 1]
                flakes.removeLast()
                continue
            }
            if f.y > h + 30 {
                flakes[i] = flakes[flakes.count - 1]
                flakes.removeLast()
                continue
            }
            flakes[i] = f
            i += 1
        }
    }

    private func deposit(_ c: Int, r: Float) {
        let vol = r * r * 3.1416 / colW * 0.5     // 0.5 — пуфыстость снега
        addSnow(c, vol * 0.6)
        addSnow(c - 1, vol * 0.2)
        addSnow(c + 1, vol * 0.2)
    }

    private func addSnow(_ c: Int, _ v: Float) {
        guard c >= 0 && c < cols else { return }
        snow[c] = min(maxSnow, snow[c] + v)
    }

    // MARK: снег сыпется с краев окон

    private func relax(_ dt: Float) {
        let flow = min(1, dt * 12)
        var i = 0
        while i < cols - 1 { exchange(i, i + 1, flow, dt); i += 1 }
        var j = cols - 2
        while j >= 0 { exchange(j + 1, j, flow, dt); j -= 1 }
    }

    private func exchange(_ a: Int, _ b: Int, _ flow: Float, _ dt: Float) {
        if snow[a] <= 0.05 { return }
        let ta = baseY[a] - snow[a]
        let tb = baseY[b] - snow[b]
        let diff = tb - ta
        if diff <= repose { return }

        var move = min((diff - repose) * 0.25 * flow, snow[a])
        if baseY[b] - baseY[a] > 12 {
            // у соседа поверхность резко ниже — край окна/дока, снег сыплется вниз
            move = min(move, snow[a] * edgeLeak * dt)
            snow[a] -= move
            spill(x: Float(b) * colW + colW * 0.5, y: ta, amount: move)
        } else {
            snow[a] -= move
            snow[b] = min(maxSnow, snow[b] + move)
        }
    }

    private func spill(x: Float, y: Float, amount: Float) {
        guard flakes.count < maxFlakes, Float.random(in: 0...1) < 0.3 else { return }
        let r = min(3, max(1, (amount * colW / 3.1416).squareRoot()))
        flakes.append(Flake(x: x, y: y - r,
                            vx: Float.random(in: -12...12),
                            vy: Float.random(in: 10...40),
                            r: r, a: 0.9,
                            phase: Float.random(in: 0...6.28),
                            spin: 1.2))
    }

    // MARK: курсор сметает снег

    private func sweep(_ dt: Float, _ m: SIMD2<Float>, _ mv: SIMD2<Float>) {
        let speed = simd_length(mv)
        if speed < 40 { return }
        let R: Float = 42
        var removed: Float = 0

        for c in col(m.x - R)...col(m.x + R) {
            let fall = 1 - abs(Float(c) * colW + colW * 0.5 - m.x) / R
            if fall <= 0 { continue }
            if abs(baseY[c] - snow[c] - m.y) > 34 { continue }
            let take = min(snow[c], speed * dt * 0.35 * fall)
            snow[c] -= take
            removed += take
        }

        sweepAcc += removed
        while sweepAcc > 3 {
            sweepAcc -= 3
            if flakes.count >= maxFlakes { break }
            flakes.append(Flake(x: m.x + Float.random(in: -18...18),
                                y: m.y + Float.random(in: -10...10),
                                vx: mv.x * 0.35 + Float.random(in: -40...40),
                                vy: mv.y * 0.35 - Float.random(in: 20...90),
                                r: Float.random(in: 1.2...2.6),
                                a: 0.95,
                                phase: Float.random(in: 0...6.28),
                                spin: 1.5))
        }
    }

    // MARK: поверхности

    func updateSurfaces(screenRect: CGRect) {
        guard cols > 0 else { return }
        for i in 0..<cols {
            scratchBase[i] = h
            scratchID[i] = -1
            taken[i] = false
        }

        let myPID = ProcessInfo.processInfo.processIdentifier
        let screenArea = Double(screenRect.width * screenRect.height)

        // список идёт СПЕРЕДИ НАЗАД — сначала первое окно накрывшее колонку.
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] {
            for win in list {
                guard let layer = win[kCGWindowLayer as String] as? Int, layer >= 0, layer <= 20,
                      let pid = win[kCGWindowOwnerPID as String] as? Int32, pid != myPID,
                      let alpha = win[kCGWindowAlpha as String] as? Double, alpha > 0.1,
                      let num = win[kCGWindowNumber as String] as? Int,
                      let bd = win[kCGWindowBounds as String] as? [String: Any],
                      let x = bd["X"] as? Double,
                      let y = bd["Y"] as? Double,
                      let ww = bd["Width"] as? Double,
                      let hh = bd["Height"] as? Double
                else { continue }

                if ww < 60 || hh < 30 { continue }

                let ownerName = win[kCGWindowOwnerName as String] as? String ?? ""
                let r = CGRect(x: x, y: y, width: ww, height: hh).intersection(screenRect)
                if r.isNull || r.width < 10 { continue }

                let top = Float(r.minY - screenRect.minY)

                // поверхность в зоне спавна — снег умрёт, не родившись.
                //     полноэкранные приложения, например
                if top < topIgnore { continue }

                // служебные окна finder во весь экран (док, cmd+tab).
                if ownerName == "Dock" && Double(r.width * r.height) > screenArea * 0.25 { continue }

                let c0 = col(Float(r.minX - screenRect.minX))
                let c1 = col(Float(r.maxX - screenRect.minX) - 1)
                if c1 < c0 { continue }
                for c in c0...c1 where !taken[c] {
                    scratchBase[c] = top
                    scratchID[c] = num
                    taken[c] = true
                }
            }
        }

        for c in 0..<cols {
            let oldTop = baseY[c] - snow[c]
            let newBase = scratchBase[c]
            let newID = scratchID[c]

            if newID != surfID[c] {
                // если поверхность сменилась чтобы снег не телепортировало туда сюда
                if snow[c] > 1 && oldTop < newBase - 4 {
                    // старая шапка была ВЫШЕ новой поверхности — осыпалась
                    spill(x: Float(c) * colW + colW * 0.5, y: oldTop, amount: snow[c] * 0.4)
                }
                snow[c] = 0
            }
            // если окно осталось то снег просто едет вместе с ним

            baseY[c] = newBase
            surfID[c] = newID
        }
    }

    // MARK: сборка для гпу

    func buildInstances(_ p: UnsafeMutablePointer<Instance>, capacity: Int) -> Int {
        var n = 0

        func push(_ x: Float, _ y: Float, _ hw: Float, _ hh: Float,
                  _ cr: Float, _ a: Float, _ c: SIMD3<Float>) {
            if n >= capacity { return }
            p[n] = Instance(rect:  SIMD4<Float>(x, y, hw, hh),
                            shape: SIMD4<Float>(cr, a, 0, 0),
                            color: SIMD4<Float>(c.x, c.y, c.z, 0))
            n += 1
        }

        // сугробы: вертикальные капсулы, соседние перекрываются -> сплошная шапка
        for c in 0..<cols where snow[c] > 0.4 {
            let hh = (snow[c] + 3) * 0.5
            let hw = colW * 0.78
            push(Float(c) * colW + colW * 0.5,
                 baseY[c] - snow[c] + hh - 1.5,
                 hw, hh, min(hw, hh), 1.0, kSnowColor)
        }

        // снежинки
        for f in flakes {
            push(f.x, f.y, f.r, f.r, f.r, f.a, kSnowColor)
        }

        return n
    }
}
