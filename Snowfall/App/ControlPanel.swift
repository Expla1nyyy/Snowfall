import AppKit
import SwiftUI

// MARK: - палитра

private enum P {
    static let bg0: Color = Color(red: 0.06, green: 0.07, blue: 0.17)
    static let bg1: Color = Color(red: 0.14, green: 0.16, blue: 0.38)
    static let bg2: Color = Color(red: 0.08, green: 0.09, blue: 0.24)
    static let accent: Color = Color(red: 0.42, green: 0.47, blue: 1.00)
    static let violet: Color = Color(red: 0.62, green: 0.42, blue: 1.00)
    static let ice: Color = Color(red: 0.55, green: 0.85, blue: 1.00)
    static let mint: Color = Color(red: 0.35, green: 0.95, blue: 0.75)
    static let amber: Color = Color(red: 1.00, green: 0.76, blue: 0.36)
    static let danger: Color = Color(red: 1.00, green: 0.38, blue: 0.45)
    static let text: Color = Color.white.opacity(0.93)
    static let dim: Color = Color.white.opacity(0.48)
    static let line: Color = Color.white.opacity(0.10)
}

// MARK: - выпадающая панель

final class ControlPanel {

    let panel: NSPanel
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private(set) var isVisible = false

    init(settings: SnowSettings, onClear: @escaping () -> Void, onQuit: @escaping () -> Void) {
        // сначала окно: после этого все свойства инициализированы и self можно захватывать
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 640),
                        styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
                        backing: .buffered, defer: false)

        let root = PanelRoot(s: settings,
                             onClear: onClear,
                             onQuit: onQuit,
                             onClose: { [weak self] in self?.hide() })
        let host = NSHostingView(rootView: root)

        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.contentView = host
        host.wantsLayer = true
        host.layer?.cornerRadius = 18
        host.layer?.masksToBounds = true
    }

    func toggle(under button: NSStatusBarButton) {
        isVisible ? hide() : show(under: button)
    }

    func show(under button: NSStatusBarButton) {
        guard let bw = button.window, let screen = NSScreen.screens.first else { return }
        let sf = screen.frame
        let w: CGFloat = 320, h: CGFloat = 640
        var x: CGFloat = bw.frame.midX - w / 2
        x = max(sf.minX + 8, min(x, sf.maxX - w - 8))
        let y: CGFloat = max(sf.minY + 8, bw.frame.minY - h - 6)
        panel.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
        panel.orderFrontRegardless()
        isVisible = true

        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.hide() }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            if ev.keyCode == 53 { self?.hide(); return nil }
            return ev
        }
    }

    func hide() {
        guard isVisible else { return }
        panel.orderOut(nil)
        isVisible = false
        if let m = globalMonitor { NSEvent.removeMonitor(m); globalMonitor = nil }
        if let m = localMonitor { NSEvent.removeMonitor(m); localMonitor = nil }
    }
}
// MARK: - корень

private struct PanelRoot: View {
    @ObservedObject var s: SnowSettings
    var onClear: () -> Void
    var onQuit: () -> Void
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            PanelHeader(s: s, onQuit: onQuit, onClose: onClose)
            ModeSection(s: s)
            ToolSection(s: s)
            WindSection(s: s)
            SlidersBlock(s: s)
            QualitySection(s: s)
            FooterBlock(s: s, onClear: onClear)
        }
        .padding(14)
        .frame(width: 320, height: 640, alignment: .top)
        .background(PanelBackground())
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(P.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .foregroundColor(P.text)
    }
}

private struct PanelBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(gradient: Gradient(colors: [P.bg1, P.bg0, P.bg2]),
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(gradient: Gradient(colors: [P.accent.opacity(0.28), Color.clear]),
                           center: .topTrailing, startRadius: 4, endRadius: 260)
            RadialGradient(gradient: Gradient(colors: [P.violet.opacity(0.20), Color.clear]),
                           center: .bottomLeading, startRadius: 4, endRadius: 240)
        }
    }
}

private struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .kerning(1.3)
            .foregroundColor(P.dim)
    }
}

private struct IconBtn: View {
    let name: String
    let tint: Color
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(P.line, lineWidth: 1))
        }
        .buttonStyle(PlainButtonStyle())
    }
}

private struct ChoiceBG: View {
    let selected: Bool
    let colors: [Color]
    let radius: CGFloat
    var body: some View {
        if selected {
            RoundedRectangle(cornerRadius: radius)
                .fill(LinearGradient(gradient: Gradient(colors: colors),
                                     startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: radius)
                    .stroke(Color.white.opacity(0.28), lineWidth: 1))
        } else {
            RoundedRectangle(cornerRadius: radius)
                .fill(Color.white.opacity(0.05))
                .overlay(RoundedRectangle(cornerRadius: radius).stroke(P.line, lineWidth: 1))
        }
    }
}

// MARK: - шапка

private struct PanelHeader: View {
    @ObservedObject var s: SnowSettings
    var onQuit: () -> Void
    var onClose: () -> Void

    private var subtitle: String { s.paused ? "Пауза" : "\(s.mode.title) · \(s.fps) FPS" }

    var body: some View {
        HStack(spacing: 9) {
            HeaderLogo()
            VStack(alignment: .leading, spacing: 1) {
                Text("Snowfall").font(.system(size: 13, weight: .semibold))
                Text(subtitle).font(.system(size: 9))
                    .foregroundColor(s.paused ? P.amber : P.dim)
            }
            Spacer()
            IconBtn(name: s.paused ? "play.fill" : "pause.fill",
                    tint: s.paused ? P.mint : P.ice) { s.paused.toggle() }
            IconBtn(name: "power", tint: P.danger, action: onQuit)
            IconBtn(name: "xmark", tint: P.dim, action: onClose)
        }
        .frame(height: 32)
    }
}

private struct HeaderLogo: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9)
                .fill(LinearGradient(gradient: Gradient(colors: [P.accent, P.violet]),
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "snowflake")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(Color.white)
        }
        .frame(width: 28, height: 28)
        .shadow(color: P.accent.opacity(0.6), radius: 7)
    }
}

// MARK: - снегопад

private struct ModeSection: View {
    @ObservedObject var s: SnowSettings
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionTitle(text: "СНЕГОПАД")
            HStack(spacing: 6) {
                ForEach(SnowMode.allCases, id: \.rawValue) { m in
                    ModeButton(mode: m, selected: s.mode == m) { s.mode = m }
                }
            }
        }
    }
}

private struct ModeButton: View {
    let mode: SnowMode
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: mode.icon).font(.system(size: 12, weight: .medium))
                Text(mode.title).font(.system(size: 9, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(ChoiceBG(selected: selected, colors: [P.accent, P.violet], radius: 9))
            .foregroundColor(selected ? Color.white : P.dim)
            .shadow(color: selected ? P.accent.opacity(0.5) : Color.clear, radius: 8)
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - инструмент

private struct ToolSection: View {
    @ObservedObject var s: SnowSettings
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionTitle(text: "ИНСТРУМЕНТ")
            HStack(spacing: 6) {
                ForEach(SnowTool.allCases, id: \.rawValue) { t in
                    ToolButton(tool: t, selected: s.tool == t) { s.tool = t }
                }
            }
        }
    }
}

private struct ToolButton: View {
    let tool: SnowTool
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: tool.icon).font(.system(size: 12, weight: .medium))
                VStack(alignment: .leading, spacing: 0) {
                    Text(tool.title).font(.system(size: 10, weight: .semibold))
                    Text(tool.subtitle).font(.system(size: 7.5)).opacity(0.75)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(ChoiceBG(selected: selected, colors: [P.ice, P.accent], radius: 9))
            .foregroundColor(selected ? P.bg0 : P.dim)
            .shadow(color: selected ? P.ice.opacity(0.45) : Color.clear, radius: 8)
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - ветер

private struct WindSection: View {
    @ObservedObject var s: SnowSettings
    var body: some View {
        VStack(spacing: 6) {
            WindHeader(s: s)
            WindCompass(s: s).frame(height: 104)
        }
    }
}

private struct WindHeader: View {
    @ObservedObject var s: SnowSettings
    private var readout: String { "\(s.windPercent)% · \(s.windLabel)" }
    var body: some View {
        HStack {
            SectionTitle(text: "ВЕТЕР")
            Spacer()
            Text(readout)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundColor(P.ice)
            IconBtn(name: "arrow.counterclockwise", tint: P.dim) { s.windStrength = 0 }
                .help("Обнулить ветер")
        }
    }
}

private struct CompassGeom {
    let center: CGPoint
    let radius: CGFloat
    let angle: Double
    let strength: Double

    init(size: CGSize, angle: Double, strength: Double) {
        self.center = CGPoint(x: size.width / 2, y: size.height / 2)
        self.radius = min(size.width, size.height) / 2 - 9
        self.angle = angle
        self.strength = strength
    }

    func point(_ ang: Double, _ r: CGFloat) -> CGPoint {
        let dx: CGFloat = CGFloat(sin(ang)) * r
        let dy: CGFloat = CGFloat(cos(ang)) * r
        return CGPoint(x: center.x + dx, y: center.y - dy)
    }

    var handle: CGPoint { point(angle, radius * CGFloat(strength)) }
}

private struct WindCompass: View {
    @ObservedObject var s: SnowSettings
    var body: some View {
        GeometryReader { geo in
            CompassLayers(size: geo.size, s: s)
        }
    }
}

private struct CompassLayers: View {
    let size: CGSize
    @ObservedObject var s: SnowSettings

    var body: some View {
        let g = CompassGeom(size: size, angle: s.windAngle, strength: s.windStrength)
        ZStack {
            CompassRings(g: g)
            CompassTicks(g: g)
            CompassWedge(g: g)
            CompassDots(g: g, paused: s.paused)
            CompassNeedle(g: g)
            CompassCardinals(g: g, activeLabel: s.windLabel)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            let dx: Double = Double(v.location.x - g.center.x)
            let dy: Double = Double(v.location.y - g.center.y)
            let dist: Double = (dx * dx + dy * dy).squareRoot()
            s.windAngle = atan2(dx, -dy)
            s.windStrength = min(1.0, dist / Double(g.radius))
        })
    }
}

private struct CompassRings: View {
    let g: CompassGeom
    var body: some View {
        ZStack {
            Circle().stroke(P.line, lineWidth: 1)
                .frame(width: g.radius * 2, height: g.radius * 2).position(g.center)
            Circle().stroke(P.line, lineWidth: 1)
                .frame(width: g.radius * 1.32, height: g.radius * 1.32).position(g.center)
            Circle().stroke(P.line, lineWidth: 1)
                .frame(width: g.radius * 0.66, height: g.radius * 0.66).position(g.center)
            CompassCross(g: g)
        }
    }
}

private struct CompassCross: View {
    let g: CompassGeom
    var body: some View {
        Path { p in
            p.move(to: g.point(Double.pi / 2, g.radius))
            p.addLine(to: g.point(Double.pi * 1.5, g.radius))
            p.move(to: g.point(0, g.radius))
            p.addLine(to: g.point(Double.pi, g.radius))
        }
        .stroke(P.line, lineWidth: 1)
    }
}

private struct CompassTicks: View {
    let g: CompassGeom

    private func tick(_ i: Int) -> Path {
        let ang: Double = Double(i) * Double.pi / 12
        let big: Bool = (i % 6 == 0)
        let inner: CGFloat = g.radius - (big ? 6 : 3)
        var p = Path()
        p.move(to: g.point(ang, g.radius))
        p.addLine(to: g.point(ang, inner))
        return p
    }

    var body: some View {
        ZStack {
            ForEach(0..<24, id: \.self) { i in
                tick(i).stroke(Color.white.opacity(i % 6 == 0 ? 0.28 : 0.13), lineWidth: 1)
            }
        }
    }
}

private struct CompassWedge: View {
    let g: CompassGeom
    var body: some View {
        Path { p in
            p.move(to: g.center)
            p.addArc(center: g.center, radius: g.radius,
                     startAngle: Angle(radians: g.angle - Double.pi / 2 - 0.32),
                     endAngle: Angle(radians: g.angle - Double.pi / 2 + 0.32),
                     clockwise: false)
            p.closeSubpath()
        }
        .fill(LinearGradient(gradient: Gradient(colors: [P.accent.opacity(0.45), P.ice.opacity(0.04)]),
                             startPoint: .center, endPoint: .topTrailing))
    }
}

private struct CompassDots: View {
    let g: CompassGeom
    let paused: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.05, paused: paused)) { ctx in
            Canvas { c, size in
                let t: Double = ctx.date.timeIntervalSinceReferenceDate
                let cx: CGFloat = size.width / 2
                let cy: CGFloat = size.height / 2
                let rad: CGFloat = min(cx, cy) - 9
                let dx: Double = sin(g.angle)
                let dy: Double = -cos(g.angle)
                let sp: Double = 0.22 + g.strength * 1.15
                for i in 0..<7 {
                    let ph: Double = Double(i) / 7
                    var u: Double = (t * sp + ph).truncatingRemainder(dividingBy: 1)
                    u = u * 2 - 1
                    let perp: Double = Double((i % 3) - 1) * 0.4
                    let px: CGFloat = cx + CGFloat(dx * u - dy * perp) * rad
                    let py: CGFloat = cy + CGFloat(dy * u + dx * perp) * rad
                    let fade: Double = 1 - abs(u)
                    let rr: CGFloat = 1.7
                    let rect = CGRect(x: px - rr, y: py - rr, width: rr * 2, height: rr * 2)
                    c.fill(Path(ellipseIn: rect), with: .color(P.ice.opacity(0.2 + 0.6 * fade)))
                }
            }
        }
    }
}

private struct CompassNeedle: View {
    let g: CompassGeom
    var body: some View {
        ZStack {
            Path { p in
                p.move(to: g.center)
                p.addLine(to: g.handle)
            }
            .stroke(LinearGradient(gradient: Gradient(colors: [P.accent.opacity(0.3), P.ice]),
                                   startPoint: .center, endPoint: .topLeading), lineWidth: 2)
            Circle().fill(Color.white).frame(width: 4, height: 4).position(g.center)
            Circle()
                .fill(LinearGradient(gradient: Gradient(colors: [P.ice, P.accent]),
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 13, height: 13)
                .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1.5))
                .shadow(color: P.ice.opacity(0.9), radius: 6)
                .position(g.handle)
        }
    }
}

private struct CompassCardinals: View {
    let g: CompassGeom
    let activeLabel: String

    private func label(_ t: String, _ ang: Double) -> some View {
        let active: Bool = (t == activeLabel)
        return Text(t)
            .font(.system(size: 8.5, weight: active ? Font.Weight.bold : Font.Weight.regular))
            .foregroundColor(active ? P.ice : P.dim)
            .position(g.point(ang, g.radius + 7))
    }

    var body: some View {
        ZStack {
            label("С", 0)
            label("В", Double.pi / 2)
            label("Ю", Double.pi)
            label("З", Double.pi * 1.5)
        }
    }
}

// MARK: - слайдеры

private struct SlidersBlock: View {
    @ObservedObject var s: SnowSettings
    var body: some View {
        VStack(spacing: 4) {
            ParamSlider(label: "Порывы", value: $s.gustiness, lower: 0, upper: 1, tint: P.ice, unit: 0)
            ParamSlider(label: "Плотность", value: $s.density, lower: 0.2, upper: 2, tint: P.accent, unit: 1)
            ParamSlider(label: "Скорость", value: $s.fallSpeed, lower: 0.2, upper: 2.5, tint: P.violet, unit: 1)
            ParamSlider(label: "Размер", value: $s.flakeSize, lower: 0.4, upper: 2.2, tint: P.mint, unit: 1)
            ParamSlider(label: "Сугробы", value: $s.snowDepth, lower: 6, upper: 60, tint: P.ice, unit: 2)
            ParamSlider(label: "Свечение", value: $s.glow, lower: 0, upper: 1, tint: P.amber, unit: 0)
        }
    }
}

private struct ParamSlider: View {
    let label: String
    @Binding var value: Double
    let lower: Double
    let upper: Double
    let tint: Color
    let unit: Int          // 0 проценты · 1 множитель · 2 пиксели

    private var frac: CGFloat { CGFloat((value - lower) / (upper - lower)) }

    private var valueText: String {
        if unit == 0 { return "\(Int((value * 100).rounded()))%" }
        if unit == 1 { return String(format: "%.1f×", value) }
        return "\(Int(value.rounded())) px"
    }

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(label).font(.system(size: 9.5)).foregroundColor(P.dim)
                Spacer()
                Text(valueText)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(tint)
            }
            GeometryReader { geo in
                SliderTrack(frac: frac, tint: tint, width: geo.size.width)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                        let k: Double = max(0, min(1, Double(v.location.x / geo.size.width)))
                        value = lower + k * (upper - lower)
                    })
            }
            .frame(height: 13)
        }
        .frame(height: 26)
    }
}

private struct SliderTrack: View {
    let frac: CGFloat
    let tint: Color
    let width: CGFloat

    private var fillW: CGFloat { max(4, width * frac) }
    private var knobX: CGFloat { max(0, min(width - 11, width * frac - 5.5)) }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.08)).frame(height: 4)
            Capsule()
                .fill(LinearGradient(gradient: Gradient(colors: [tint.opacity(0.5), tint]),
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: fillW, height: 4)
            Circle().fill(Color.white).frame(width: 11, height: 11)
                .shadow(color: tint.opacity(0.9), radius: 5)
                .offset(x: knobX)
        }
    }
}

// MARK: - качество

private struct QualitySection: View {
    @ObservedObject var s: SnowSettings
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionTitle(text: "КАЧЕСТВО")
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    QualityButton(index: i, selected: s.quality == i) { s.quality = i }
                }
            }
        }
    }
}

private struct QualityButton: View {
    let index: Int
    let selected: Bool
    let action: () -> Void
    private var title: String { ["Эко", "Обычное", "Максимум"][index] }
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 7)
                    .fill(selected ? P.mint.opacity(0.22) : Color.white.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 7)
                    .stroke(selected ? P.mint.opacity(0.7) : P.line, lineWidth: 1))
                .foregroundColor(selected ? P.mint : P.dim)
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - низ

private struct FooterBlock: View {
    @ObservedObject var s: SnowSettings
    var onClear: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ClearButton(action: onClear)
                IconBtn(name: "arrow.counterclockwise", tint: P.dim) { s.reset() }
                    .help("Сбросить настройки")
                IconBtn(name: "shuffle", tint: P.violet) { s.randomize() }
                    .help("Случайная погода")
                IconBtn(name: "square.and.arrow.down", tint: P.ice) { s.exportPreset() }
                    .help("Экспорт пресета")
                IconBtn(name: "square.and.arrow.up", tint: P.mint) { s.importPreset() }
                    .help("Импорт пресета")
            }
            Text(s.tool.hint)
                .font(.system(size: 8.5))
                .foregroundColor(P.dim)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }
}

private struct ClearButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "sparkles").font(.system(size: 11, weight: .semibold))
                Text("Очистить").font(.system(size: 11, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 9)
                .fill(LinearGradient(gradient: Gradient(colors: [P.accent, P.violet]),
                                     startPoint: .leading, endPoint: .trailing)))
            .foregroundColor(Color.white)
            .shadow(color: P.accent.opacity(0.55), radius: 9)
        }
        .buttonStyle(PlainButtonStyle())
    }
}
