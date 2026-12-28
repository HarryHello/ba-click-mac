import Foundation
import simd

/// A theme is one opaque sRGB color. Keep the JSON representation editable.
struct ThemeColor: Hashable, Codable {
    static let classic = ThemeColor(0x00A0FF)
    static let presets: [ThemeColor] = [.classic, ThemeColor(0x9850FF), ThemeColor(0xFF508C),
                                       ThemeColor(0x00DB99), ThemeColor(0xFFAA00)]
    let rgb: SIMD3<Float> // 0...255

    init(_ hex: UInt32) {
        rgb = SIMD3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255))
    }

    init(rgb: SIMD3<Float>) {
        self.rgb = simd_clamp(rgb.rounded(.toNearestOrAwayFromZero), .zero, SIMD3(repeating: 255))
    }

    var hex: String { String(format: "#%02X%02X%02X", Int(rgb.x), Int(rgb.y), Int(rgb.z)) }

    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard text.count == 7, text.first == "#", text.dropFirst().allSatisfy(\.isHexDigit),
              let value = UInt32(text.dropFirst(), radix: 16) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Expected #RRGGBB"))
        }
        self.init(value)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }

    /// First fill six evenly spaced hues, then bisect the gaps on each pass.
    /// A neutral or very dark primary still gives the extra pointers vivid hues.
    func alternate(_ index: Int) -> ThemeColor {
        guard index > 0 else { return self }
        let base = OKLCH(rgb)
        let offset: Float
        if index < 6 {
            offset = [0, 60, 120, -60, 180, -120][index]
        } else {
            var count = 6
            while index / 2 >= count { count *= 2 }
            offset = (Float(index - count) + 0.5) * 360 / Float(count)
        }
        let hue = base.chroma < 0.025 ? OKLCH(Self.classic.rgb).hue : base.hue
        let color = OKLCH(lightness: 0.69, chroma: 0.21, hue: hue + offset * .pi / 180)
        return ThemeColor(rgb: color.srgb)
    }
}

/// OKLab in cylindrical coordinates. All conversions happen when building a palette.
private struct OKLCH {
    let lightness: Float
    let chroma: Float
    let hue: Float

    init(lightness: Float, chroma: Float, hue: Float) {
        self.lightness = lightness
        self.chroma = chroma
        self.hue = hue
    }

    init(_ rgb: SIMD3<Float>) {
        func linear(_ channel: Float) -> Float {
            let c = channel / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let v = SIMD3(linear(rgb.x), linear(rgb.y), linear(rgb.z))
        let lms = SIMD3(
            cbrtf(dot(v, SIMD3(0.41222147, 0.53633254, 0.05144599))),
            cbrtf(dot(v, SIMD3(0.21190350, 0.68069955, 0.10739696))),
            cbrtf(dot(v, SIMD3(0.08830246, 0.28171884, 0.62997870)))
        )
        let a = dot(lms, SIMD3(1.97799850, -2.42859221, 0.45059371))
        let b = dot(lms, SIMD3(0.02590404, 0.78277177, -0.80867577))
        lightness = dot(lms, SIMD3(0.21045426, 0.79361779, -0.00407205))
        chroma = hypotf(a, b)
        hue = atan2f(b, a)
    }

    var srgb: SIMD3<Float> {
        let a = cosf(hue) * chroma, b = sinf(hue) * chroma
        let root = SIMD3(lightness + 0.39633778 * a + 0.21580376 * b,
                         lightness - 0.10556135 * a - 0.06385417 * b,
                         lightness - 0.08948418 * a - 1.29148555 * b)
        let v = root * root * root
        func gamma(_ channel: Float) -> Float {
            let c = BAEval.clamp01(channel)
            return 255 * (c <= 0.0031308 ? c * 12.92 : 1.055 * powf(c, 1 / 2.4) - 0.055)
        }
        return SIMD3(gamma(dot(v, SIMD3(4.07674166, -3.30771159, 0.23096993))),
                     gamma(dot(v, SIMD3(-1.26843800, 2.60975740, -0.34131940))),
                     gamma(dot(v, SIMD3(-0.00419609, -0.70341862, 1.70761470))))
    }
}

struct EffectPalette {
    let disk: [[Float]]
    let rings: [[Float]]
    let shards: [[Float]]
    let trail: SIMD3<Float>
    let highlightProtection: Float

    init(_ theme: ThemeColor) {
        let original = OKLCH(ThemeColor.classic.rgb)
        let selected = OKLCH(theme.rgb)
        // The classic theme keeps the original white-hot highlights. Smoothly
        // preserve more hue as the picker moves away from the original blue.
        highlightProtection = min(1, simd_distance(theme.rgb, ThemeColor.classic.rgb) / 120)
        func remap(_ keys: [[Float]]) -> [[Float]] {
            guard theme != .classic else { return keys }
            return keys.map { key in
                let source = OKLCH(SIMD3(key[1], key[2], key[3]))
                guard source.chroma > 0.001 else { return key } // initial white flashes
                let color = OKLCH(lightness: max(0.25, selected.lightness + source.lightness - original.lightness),
                                  chroma: source.chroma * selected.chroma / original.chroma,
                                  hue: selected.hue + source.hue - original.hue).srgb
                return [key[0], color.x, color.y, color.z]
            }
        }
        disk = remap(BAEffect.disk.colorKeys)
        rings = remap(BAEffect.rings.colorKeys)
        shards = remap(BAEffect.shards.colorKeys)
        trail = theme == .classic ? BAEval.color(BAEffect.trail.gradient, 0.98) : theme.rgb
    }
}

/// One assignment table for the entire app, independent of display and trail lifetime.
struct PointerColors {
    private var slots: [PointerSource: Int] = [:]
    private var lastUse: [PointerSource: UInt64] = [:]
    private var sequence: UInt64 = 0

    mutating func remove(pid: pid_t) {
        for source in slots.keys where source.pid == Int64(pid) {
            slots[source] = nil
            lastUse[source] = nil
        }
    }

    mutating func route(_ source: PointerSource, app: String?, settings: FXSettings)
        -> (source: PointerSource, slot: PointerSlot) {
        if let app {
            switch settings.rule(for: app) {
            case .primary: return (.system, .primary)
            case .fixed: return (source, .application(app))
            case .automatic: break
            }
        }
        return (source, slot(for: source))
    }

    mutating func slot(for source: PointerSource) -> PointerSlot {
        if source == .unknown || source == .system { return .primary }
        sequence &+= 1
        lastUse[source] = sequence
        if let existing = slots[source] { return .alternate(existing) }
        // Short-lived command-line senders may have no workspace exit event.
        // Recycle the oldest assignment, keeping other active cursors stable.
        if slots.count >= 512, let oldest = lastUse.min(by: { $0.value < $1.value })?.key {
            slots[oldest] = nil
            lastUse[oldest] = nil
        }
        let used = Set(slots.values)
        var next = 1
        while used.contains(next) { next += 1 }
        slots[source] = next
        return .alternate(next)
    }
}

struct PaletteCache {
    private var settings = FXSettings()
    private var palettes: [PointerSlot: EffectPalette] = [:]

    mutating func apply(_ settings: FXSettings) {
        if self.settings.themeColor != settings.themeColor ||
            self.settings.pointerColors != settings.pointerColors ||
            self.settings.pointerRules != settings.pointerRules {
            palettes.removeAll(keepingCapacity: true)
        }
        self.settings = settings
    }

    mutating func palette(for slot: PointerSlot) -> EffectPalette {
        let key: PointerSlot
        if case .alternate = slot, !settings.automaticPointerColors {
            key = .primary
        } else {
            key = slot
        }
        if let palette = palettes[key] { return palette }
        // Evict the derived keyframes only. Slot assignments stay stable.
        if palettes.count >= 128 { palettes.removeAll(keepingCapacity: true) }
        let palette = EffectPalette(settings.pointerColor(key))
        palettes[key] = palette
        return palette
    }
}
