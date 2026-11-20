import Foundation
import Combine
import AppKit
import UniformTypeIdentifiers

enum SnowMode: Int, CaseIterable, Codable {
    case light = 0, steady = 1, blizzard = 2
    var title: String { ["Лёгкий", "Ровный", "Метель"][rawValue] }
    var icon: String { ["snowflake", "cloud.snow", "wind"][rawValue] }
    var density: Float { [0.45, 1.0, 2.1][rawValue] }
    var speed: Float { [0.8, 1.0, 1.35][rawValue] }
    var gust: Float { [0.25, 0.45, 0.95][rawValue] }
}

enum SnowTool: Int, CaseIterable, Codable {
    case mitten = 0, shovel = 1
    var title: String { ["Варежка", "Лопата"][rawValue] }
    var subtitle: String { ["Аккуратно смахнуть", "Убрать всё"][rawValue] }
    var icon: String { ["hand.raised.fill", "wand.and.stars"][rawValue] }
    var hint: String {
        switch self {
        case .mitten: return "Варежка смахивает снег быстрым движением курсора"
        case .shovel: return "Лопата убирает снег под курсором — даже медленным движением"
        }
    }
}

final class SnowSettings: ObservableObject {

    @Published var mode: SnowMode = .steady
    @Published var tool: SnowTool = .mitten

    /// 0 = север (вверх), по часовой стрелке
    @Published var windAngle: Double = .pi * 1.25
    @Published var windStrength: Double = 0.56

    @Published var gustiness: Double = 0.45
    @Published var density: Double = 1.0
    @Published var fallSpeed: Double = 1.0
    @Published var flakeSize: Double = 1.0
    @Published var snowDepth: Double = 26
    @Published var glow: Double = 0.35

    @Published var quality: Int = 1          // 0 эко · 1 обычное · 2 максимум
    @Published var paused = false

    var fps: Int { [24, 30, 60][clampQ] }
    private var clampQ: Int { max(0, min(2, quality)) }

    private static let dirs = ["С", "СВ", "В", "ЮВ", "Ю", "ЮЗ", "З", "СЗ"]

    var windLabel: String {
        var i = Int((windAngle / (.pi / 4)).rounded()) % 8
        if i < 0 { i += 8 }
        return Self.dirs[i]
    }
    var windPercent: Int { Int((windStrength * 100).rounded()) }

    func makeParams() -> SnowParams {
        let s = Float(windStrength), a = Float(windAngle)
        return SnowParams(
            windX: sin(a) * s * 190,
            windY: -cos(a) * s * 130,
            gust: Float(gustiness) * mode.gust,
            density: Float(density) * mode.density,
            fallSpeed: Float(fallSpeed) * mode.speed,
            sizeScale: Float(flakeSize),
            maxSnow: Float(snowDepth),
            melt: 0.10,
            edgeLeak: mode == .blizzard ? 1.1 : 0.6,
            glow: Float(glow),
            softness: 1.0,
            shovel: tool == .shovel,
            qualityScale: [0.55, 1.0, 1.35][clampQ]
        )
    }

    // MARK: пресеты

    struct Preset: Codable {
        var mode: Int, tool: Int
        var windAngle: Double, windStrength: Double
        var gustiness: Double, density: Double, fallSpeed: Double
        var flakeSize: Double, snowDepth: Double, glow: Double
        var quality: Int
    }

    func snapshot() -> Preset {
        Preset(mode: mode.rawValue, tool: tool.rawValue,
               windAngle: windAngle, windStrength: windStrength,
               gustiness: gustiness, density: density, fallSpeed: fallSpeed,
               flakeSize: flakeSize, snowDepth: snowDepth, glow: glow, quality: quality)
    }

    func apply(_ p: Preset) {
        mode = SnowMode(rawValue: p.mode) ?? .steady
        tool = SnowTool(rawValue: p.tool) ?? .mitten
        windAngle = p.windAngle
        windStrength = min(1, max(0, p.windStrength))
        gustiness = min(1, max(0, p.gustiness))
        density = min(2, max(0.2, p.density))
        fallSpeed = min(2.5, max(0.2, p.fallSpeed))
        flakeSize = min(2.2, max(0.4, p.flakeSize))
        snowDepth = min(60, max(6, p.snowDepth))
        glow = min(1, max(0, p.glow))
        quality = min(2, max(0, p.quality))
    }

    func reset() {
        apply(Preset(mode: 1, tool: 0, windAngle: .pi * 1.25, windStrength: 0.56,
                     gustiness: 0.45, density: 1, fallSpeed: 1,
                     flakeSize: 1, snowDepth: 26, glow: 0.35, quality: 1))
    }

    func randomize() {
        mode = SnowMode.allCases.randomElement() ?? .steady
        windAngle = Double.random(in: 0...(2 * .pi))
        windStrength = Double.random(in: 0.1...0.95)
        gustiness = Double.random(in: 0.1...0.9)
        density = Double.random(in: 0.5...1.7)
        fallSpeed = Double.random(in: 0.6...1.8)
        flakeSize = Double.random(in: 0.7...1.8)
        snowDepth = Double.random(in: 14...48)
        glow = Double.random(in: 0.1...0.8)
    }

    func exportPreset() {
        let sp = NSSavePanel()
        sp.allowedContentTypes = [UTType.json]
        sp.nameFieldStringValue = "Snowfall-пресет.json"
        sp.begin { [weak self] resp in
            guard resp == .OK, let url = sp.url, let self = self else { return }
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? enc.encode(self.snapshot()) { try? data.write(to: url) }
        }
    }

    func importPreset() {
        let op = NSOpenPanel()
        op.allowedContentTypes = [UTType.json]
        op.allowsMultipleSelection = false
        op.begin { [weak self] resp in
            guard resp == .OK, let url = op.urls.first else { return }
            if let p = try? JSONDecoder().decode(Preset.self, from: Data(contentsOf: url)) {
                self?.apply(p)
            }
        }
    }
}
