import Foundation

/// Runtime tuning parameters. The management panel edits these live; they are
/// persisted to `settings.json` (or `~/.ba-click-mac-settings.json` for the
/// launch-at-login case) and applied to the renderer immediately.
///
/// The defaults below are the tuned "best" values (see README). An optional
/// `settings.json` overrides them; a template lives in `settings.example.json`.
struct FXSettings: Codable {
    // Tuned "best" defaults, kept as single-source constants shared by both
    // the default init and the lenient JSON decoder.
    // Only the custom editor is bounded. Further pointers use generated hues.
    static let customColorRange = 1...256
    static let defaultThemeColor = ThemeColor.classic
    static let defaultAutomaticPointerColors = true
    static let defaultTintedRings = false
    static let defaultDiskScale: Float = 0.8
    static let defaultRingScale: Float = 0.8
    static let defaultShardScale: Float = 0.8
    static let defaultTrailScale: Float = 2.2
    static let defaultShowInFullscreen: Bool = true
    static let defaultClickBloomStrength: Float = 0.1
    static let defaultTrailBloomStrength: Float = 3.5
    static let defaultBloomStrength: Float = 1.7
    static let defaultBloomLevels: Int = 16
    static let defaultBloomDiffusion: Float = 7.0
    static let defaultBloomThreshold: Float = 1.0
    static let defaultBloomFalloff: Float = 0.35
    static let defaultBloomBoost: Float = 1.2
    // Panel controls.
    static let defaultEnabled: Bool = true
    static let defaultTrailAlwaysVisible: Bool = true
    static let defaultRightClickEnabled: Bool = true
    static let defaultMiddleClickEnabled: Bool = true
    static let defaultPowerConnectedOnly: Bool = false
    static let defaultAutoUpdateCheck: Bool = true
    static let defaultLanguage: String = "auto"
    static let defaultClickCountEnabled: Bool = false
    static let defaultClickCount: Int = 0
    static let defaultForceTopmost: Bool = false
    static let defaultClickBrightness: Float = 1.0
    static let defaultClickDiskOpacity: Float = 1.0
    static let defaultTriangleOpacity: Float = 1.0
    static let defaultRefreshRate: Int = 60

    var themeColor: ThemeColor
    var automaticPointerColors: Bool
    var pointerColors: [Int: ThemeColor] = [:]
    var pointerRules: [String: PointerRule] = [:]
    var tintedRings: Bool
    var diskScale: Float
    var ringScale: Float
    var shardScale: Float
    var trailScale: Float
    var showInFullscreen: Bool
    var clickBloomStrength: Float
    var trailBloomStrength: Float
    var bloomStrength: Float
    var bloomLevels: Int
    var bloomDiffusion: Float
    var bloomThreshold: Float
    var bloomFalloff: Float
    var bloomBoost: Float
    // Panel controls.
    var enabled: Bool
    var trailAlwaysVisible: Bool
    var rightClickEnabled: Bool
    var middleClickEnabled: Bool
    /// Battery saver: when true, effects only run on AC power.
    var powerConnectedOnly: Bool
    /// Check GitHub for updates at app launch and when the panel opens.
    var autoUpdateCheck: Bool
    /// UI language override: "auto" / "zh" / "en" / "ja" (L10n.Language).
    var language: String
    /// Count how many click effects fire (persisted total).
    var clickCountEnabled: Bool
    var clickCount: Int
    /// Force-topmost: render above menus/Dock/launchers/lock screen via a
    /// dedicated high-level SkyLight space (private API, opt-in).
    var forceTopmost: Bool
    var clickBrightness: Float
    var clickDiskOpacity: Float
    var triangleOpacity: Float
    var refreshRate: Int

    init() {
        themeColor = Self.defaultThemeColor
        automaticPointerColors = Self.defaultAutomaticPointerColors
        tintedRings = Self.defaultTintedRings
        diskScale = Self.defaultDiskScale
        ringScale = Self.defaultRingScale
        shardScale = Self.defaultShardScale
        trailScale = Self.defaultTrailScale
        showInFullscreen = Self.defaultShowInFullscreen
        clickBloomStrength = Self.defaultClickBloomStrength
        trailBloomStrength = Self.defaultTrailBloomStrength
        bloomStrength = Self.defaultBloomStrength
        bloomLevels = Self.defaultBloomLevels
        bloomDiffusion = Self.defaultBloomDiffusion
        bloomThreshold = Self.defaultBloomThreshold
        bloomFalloff = Self.defaultBloomFalloff
        bloomBoost = Self.defaultBloomBoost
        enabled = Self.defaultEnabled
        trailAlwaysVisible = Self.defaultTrailAlwaysVisible
        rightClickEnabled = Self.defaultRightClickEnabled
        middleClickEnabled = Self.defaultMiddleClickEnabled
        powerConnectedOnly = Self.defaultPowerConnectedOnly
        autoUpdateCheck = Self.defaultAutoUpdateCheck
        language = Self.defaultLanguage
        clickCountEnabled = Self.defaultClickCountEnabled
        clickCount = Self.defaultClickCount
        forceTopmost = Self.defaultForceTopmost
        clickBrightness = Self.defaultClickBrightness
        clickDiskOpacity = Self.defaultClickDiskOpacity
        triangleOpacity = Self.defaultTriangleOpacity
        refreshRate = Self.defaultRefreshRate
    }

    /// Lenient decoding: a `settings.json` may contain only the keys the user
    /// wants to override; missing keys keep the defaults. (The synthesized
    /// decoder would require every key, silently dropping the whole file and
    /// falling back to defaults — so a partial edit would be lost.)
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        themeColor = (try? c.decode(ThemeColor.self, forKey: .themeColor)) ?? Self.defaultThemeColor
        automaticPointerColors = try c.decodeIfPresent(Bool.self, forKey: .automaticPointerColors) ?? Self.defaultAutomaticPointerColors
        if let colors = try? c.decode([String: Entry<ThemeColor>].self, forKey: .pointerColors) {
            for (key, entry) in colors {
                guard let index = Int(key), key == String(index), Self.customColorRange.contains(index),
                      let color = entry.value else { continue }
                pointerColors[index] = color
            }
        }
        if let rules = try? c.decode([String: Entry<PointerRule>].self, forKey: .pointerRules) {
            for (id, entry) in rules where !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pointerRules[id] = entry.value
            }
        }
        tintedRings = try c.decodeIfPresent(Bool.self, forKey: .tintedRings) ?? Self.defaultTintedRings
        diskScale = try c.decodeIfPresent(Float.self, forKey: .diskScale) ?? Self.defaultDiskScale
        ringScale = try c.decodeIfPresent(Float.self, forKey: .ringScale) ?? Self.defaultRingScale
        shardScale = try c.decodeIfPresent(Float.self, forKey: .shardScale) ?? Self.defaultShardScale
        trailScale = try c.decodeIfPresent(Float.self, forKey: .trailScale) ?? Self.defaultTrailScale
        showInFullscreen = try c.decodeIfPresent(Bool.self, forKey: .showInFullscreen) ?? Self.defaultShowInFullscreen
        clickBloomStrength = try c.decodeIfPresent(Float.self, forKey: .clickBloomStrength) ?? Self.defaultClickBloomStrength
        trailBloomStrength = try c.decodeIfPresent(Float.self, forKey: .trailBloomStrength) ?? Self.defaultTrailBloomStrength
        bloomStrength = try c.decodeIfPresent(Float.self, forKey: .bloomStrength) ?? Self.defaultBloomStrength
        bloomLevels = try c.decodeIfPresent(Int.self, forKey: .bloomLevels) ?? Self.defaultBloomLevels
        bloomDiffusion = try c.decodeIfPresent(Float.self, forKey: .bloomDiffusion) ?? Self.defaultBloomDiffusion
        bloomThreshold = try c.decodeIfPresent(Float.self, forKey: .bloomThreshold) ?? Self.defaultBloomThreshold
        bloomFalloff = try c.decodeIfPresent(Float.self, forKey: .bloomFalloff) ?? Self.defaultBloomFalloff
        bloomBoost = try c.decodeIfPresent(Float.self, forKey: .bloomBoost) ?? Self.defaultBloomBoost
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? Self.defaultEnabled
        trailAlwaysVisible = try c.decodeIfPresent(Bool.self, forKey: .trailAlwaysVisible) ?? Self.defaultTrailAlwaysVisible
        rightClickEnabled = try c.decodeIfPresent(Bool.self, forKey: .rightClickEnabled) ?? Self.defaultRightClickEnabled
        middleClickEnabled = try c.decodeIfPresent(Bool.self, forKey: .middleClickEnabled) ?? Self.defaultMiddleClickEnabled
        powerConnectedOnly = try c.decodeIfPresent(Bool.self, forKey: .powerConnectedOnly) ?? Self.defaultPowerConnectedOnly
        autoUpdateCheck = try c.decodeIfPresent(Bool.self, forKey: .autoUpdateCheck) ?? Self.defaultAutoUpdateCheck
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? Self.defaultLanguage
        clickCountEnabled = try c.decodeIfPresent(Bool.self, forKey: .clickCountEnabled) ?? Self.defaultClickCountEnabled
        clickCount = try c.decodeIfPresent(Int.self, forKey: .clickCount) ?? Self.defaultClickCount
        forceTopmost = try c.decodeIfPresent(Bool.self, forKey: .forceTopmost) ?? Self.defaultForceTopmost
        clickBrightness = try c.decodeIfPresent(Float.self, forKey: .clickBrightness) ?? Self.defaultClickBrightness
        clickDiskOpacity = try c.decodeIfPresent(Float.self, forKey: .clickDiskOpacity) ?? Self.defaultClickDiskOpacity
        triangleOpacity = try c.decodeIfPresent(Float.self, forKey: .triangleOpacity) ?? Self.defaultTriangleOpacity
        refreshRate = try c.decodeIfPresent(Int.self, forKey: .refreshRate) ?? Self.defaultRefreshRate
    }

    /// Keep valid siblings when a hand-edited dictionary entry is malformed.
    private struct Entry<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) { value = try? Value(from: decoder) }
    }

    /// Coding keys double as the single source for the "known keys" set used by
    /// unknown-key warnings, so adding a field can't leave the list stale.
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case themeColor, automaticPointerColors, tintedRings, pointerColors, pointerRules
        case diskScale, ringScale, shardScale, trailScale, showInFullscreen
        case clickBloomStrength, trailBloomStrength
        case bloomStrength, bloomLevels, bloomDiffusion, bloomThreshold
        case bloomFalloff, bloomBoost
        case enabled, trailAlwaysVisible, powerConnectedOnly, autoUpdateCheck
        case language, clickCountEnabled, clickCount, forceTopmost
        case rightClickEnabled, middleClickEnabled
        case clickBrightness, clickDiskOpacity, triangleOpacity, refreshRate
    }

    static let knownKeys: Set<String> = Set(CodingKeys.allCases.map(\.rawValue))

    static func load() -> FXSettings {
        let candidates = FXSettings.candidateURLs()
        var visited = Set<URL>()
        for url in candidates where visited.insert(url).inserted {
            guard let data = try? Data(contentsOf: url) else { continue }
            guard let decoded = try? JSONDecoder().decode(FXSettings.self, from: data) else {
                dlog("[settings] WARNING: could not parse \(url.path) — skipping file")
                continue
            }
            FXSettings.warnUnknownKeys(in: data, url: url)
            return decoded
        }
        let defaults = FXSettings()
        if !candidates.contains(where: { FileManager.default.fileExists(atPath: $0.path) }),
           let url = candidates.first {
            // Write a template so the user can find and edit it.
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(defaults) {
                try? data.write(to: url, options: .atomic)
            }
        }
        return defaults
    }

    /// Where settings should be persisted: the first existing candidate
    /// (matches load order); if none exists, fall back to the home-directory
    /// file so changes survive the launch-at-login case (cwd = "/" there).
    static func persistURL() -> URL {
        let candidates = FXSettings.candidateURLs()
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        if let home = ProcessInfo.processInfo.environment["HOME"] {
            return URL(fileURLWithPath: home)
                .appendingPathComponent(".ba-click-mac-settings.json")
        }
        return candidates[0]
    }

    /// Typo'd/unknown keys are silently ignored by Codable; warn so the user
    /// doesn't tune a key that does nothing.
    private static func warnUnknownKeys(in data: Data, url: URL) {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let dict = object as? [String: Any] else { return }
        for key in dict.keys where !knownKeys.contains(key) {
            dlog("[settings] WARNING: unknown key '\(key)' in \(url.path) (ignored)")
        }
    }

    private static func candidateURLs() -> [URL] {
        let exeURL = URL(fileURLWithPath: CommandLine.arguments[0])
        var urls = [
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("settings.json"),
            exeURL.deletingLastPathComponent().appendingPathComponent("settings.json")
        ]
        if let home = ProcessInfo.processInfo.environment["HOME"] {
            urls.append(
                URL(fileURLWithPath: home)
                    .appendingPathComponent(".ba-click-mac-settings.json")
            )
        }
        return urls
    }
}
