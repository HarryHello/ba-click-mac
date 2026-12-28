import AppKit
import Metal
import Foundation
import simd
import Darwin

// Minimal assertion harness (kept dependency-free to match the project's
// raw-swiftc build style). Run via ./test.sh.

var passed = 0
var failures = 0

func expect(_ condition: Bool, _ name: String, file: String = #file, line: Int = #line) {
    if condition {
        passed += 1
    } else {
        failures += 1
        print("FAIL: \(name) (\(file):\(line))")
    }
}

func approx(_ a: Float, _ b: Float, _ eps: Float = 1e-4) -> Bool {
    abs(a - b) <= eps
}

// MARK: - BAEval keyframe evaluation

func testBAEval() {
    let linear: [[Float]] = [[0, 0], [0.5, 1], [1, 2]]
    expect(approx(BAEval.number(linear, 0.25), 0.5), "number: midpoint lerp")
    expect(BAEval.number(linear, 0) == 0, "number: at start")
    expect(BAEval.number(linear, 1) == 2, "number: at end")
    expect(BAEval.number(linear, 2) == 2, "number: clamps high")
    expect(BAEval.number(linear, -1) == 0, "number: clamps low")

    let smooth: [[Float]] = [[0, 0], [1, 10]]
    // smoothstep(0.25) = 3t^2-2t^3 = 0.15625 -> lerp(0,10,0.15625) = 1.5625
    expect(approx(BAEval.smoothNumber(smooth, 0.25), 1.5625), "smoothNumber: smoothstep")

    let hermite: [[Float]] = [[0, 0, 0, 0], [1, 10, 0, 0]]
    expect(approx(BAEval.hermite(hermite, 0.5), 5), "hermite: zero-slope midpoint")

    let color: [[Float]] = [[0, 255, 255, 255], [1, 0, 0, 0]]
    let c = BAEval.color(color, 0.5)
    expect(approx(c.x, 127.5) && approx(c.y, 127.5) && approx(c.z, 127.5), "color: midpoint lerp")
}

// MARK: - ParticleSystem simulation

func testParticleSystem() {
    let ps = ParticleSystem()
    ps.setViewportHeight(1080) // scale = 1

    expect(!ps.hasActiveParticles(), "empty system inactive")

    ps.addClick(at: SIMD2(100, 100))
    expect(ps.bursts.isEmpty, "click not processed until update")
    expect(ps.hasActiveParticles(), "pending click wakes an otherwise idle display")
    ps.update(now: 1000.0) // now is in seconds (CACurrentMediaTime style)
    expect(ps.bursts.count == 1, "click processed on update")
    expect(ps.bursts[0].ageMs == 0, "burst starts at age 0")
    expect(ps.shards.count == BAEffect.shards.clickCount, "click spawns shards")
    expect(ps.hasActiveParticles(), "system active after click")

    ps.update(now: 1000.016)
    let age = ps.bursts[0].ageMs
    expect(age >= 15.9 && age <= 16.1, "burst advances ~16ms per frame")

    // Bursts must be removed after rings lifetime (600ms); feed small steps so
    // the 33ms clamp is never hit (matches real 60fps behavior).
    for i in 2...40 {
        ps.update(now: 1000.0 + Double(i) * 0.016)
    }
    expect(ps.bursts.isEmpty, "bursts removed after rings lifetime")

    // Trail min-distance dedup (deterministic; no clock dependency).
    let ps2 = ParticleSystem()
    ps2.setViewportHeight(1080)
    ps2.addTrailPoint(at: SIMD2(0, 0))
    ps2.addTrailPoint(at: SIMD2(0, 0))
    expect(ps2.trailPointCount == 1, "identical trail points deduped")
    ps2.addTrailPoint(at: SIMD2(0, 100))
    expect(ps2.trailPointCount == 2, "distant trail point added")

    // clear() drops bursts, shards and trail immediately.
    let ps3 = ParticleSystem()
    ps3.setViewportHeight(1080)
    ps3.addClick(at: SIMD2(50, 50))
    ps3.addTrailPoint(at: SIMD2(10, 10))
    ps3.addTrailPoint(at: SIMD2(20, 10))
    ps3.update(now: 1000)
    expect(ps3.hasActiveParticles(), "system active before clear")
    ps3.clear()
    expect(ps3.bursts.isEmpty && ps3.shards.isEmpty && ps3.trails.isEmpty, "clear empties everything")
    expect(!ps3.hasActiveParticles(), "inactive after clear")
}

// MARK: - SettingsStore reset to defaults

func testSettingsResetToDefaults() {
    let store = SettingsStore()
    store.model.themeColor = ThemeColor(0xFF0000)
    store.model.automaticPointerColors = false
    store.model.tintedRings = true
    store.model.trailScale = 4.0
    store.model.refreshRate = 240
    store.model.enabled = false
    store.model.powerConnectedOnly = true
    store.model.clickCount = 42
    store.resetToDefaults()
    expect(store.model.themeColor == .classic && store.model.automaticPointerColors && !store.model.tintedRings,
           "restore default colors and highlight style")
    expect(store.model.trailScale == 2.2, "reset: trailScale back to default")
    expect(store.model.refreshRate == 60, "reset: refreshRate back to default")
    expect(store.model.enabled == true, "reset: enabled back to default")
    expect(store.model.powerConnectedOnly == false, "reset: powerConnectedOnly back to default")
    expect(store.model.clickCount == 42, "reset: statistics survive the reset")
}

// MARK: - Trail anchor staleness (cross-display shard storm)

func testTrailAnchorStale() {
    let ps = ParticleSystem()
    ps.setViewportHeight(1080)
    ps.addTrailPoint(at: SIMD2(100, 100), now: 1)
    // Simulate a display receiving no updates while the cursor is elsewhere.
    ps.addTrailPoint(at: SIMD2(1500, 900), now: 2)
    expect(ps.shards.isEmpty, "stale anchor: no shard storm after a long gap")
    expect(ps.trailPointCount == 1, "stale ribbon also starts fresh")
    ps.addTrailPoint(at: SIMD2(700, 900), now: 2.01)
    expect(!ps.shards.isEmpty, "fresh segment still spawns trail shards")
}

func testIndependentTrails() {
    let ps = ParticleSystem()
    ps.setViewportHeight(1080)
    let a = PointerSource(pid: 0, state: 1)
    let b = PointerSource(pid: 42, state: 1)
    let spacing = BAEffect.shards.trailSpacing
    ps.addTrailPoint(at: SIMD2(0, 0), source: a, now: 1)
    ps.addTrailPoint(at: SIMD2(1500, 800), source: b, now: 1)
    ps.addTrailPoint(at: SIMD2(spacing * 0.75, 0), source: a, now: 1.01)
    ps.addTrailPoint(at: SIMD2(1500, 800 + spacing * 0.75), source: b, now: 1.01)
    expect(ps.shards.isEmpty, "separate anchors and partial shard distances")
    expect(ps.trails[a]?.points.map { $0.position.y } == [0, 0], "first ribbon stays horizontal")
    expect(ps.trails[b]?.points.map { $0.position.x } == [1500, 1500], "second ribbon stays vertical")
    ps.addTrailPoint(at: SIMD2(spacing, 0), source: a, now: 1.2)
    expect(ps.shards.count == 1, "only the first cursor crossed a shard interval")
    ps.update(now: 1.35)
    expect(ps.trails[b] == nil && ps.trails[a]?.points.count == 1, "sources expire independently")
    ps.clear()
    ps.addTrailPoint(at: SIMD2(1800, 900), source: a, now: 1.36)
    expect(ps.shards.isEmpty && ps.trailPointCount == 1, "clear forgets every anchor")
    ps.update(now: 2)
    expect(!ps.hasActiveParticles(), "no stale sources keep the display awake")
}

func testMouseInput() {
    // Construct event snapshots only. Never post these into the user session.
    func input(_ type: CGEventType, _ button: CGMouseButton, pid: Int64, state: Int64) -> MouseInput {
        let cg = CGEvent(mouseEventSource: nil, mouseType: type,
                         mouseCursorPosition: CGPoint(x: -32, y: 64), mouseButton: button)!
        cg.setIntegerValueField(.eventSourceUnixProcessID, value: pid)
        cg.setIntegerValueField(.eventSourceStateID, value: state)
        let event = MouseInput(NSEvent(cgEvent: cg)!)
        expect(event.point == cg.unflippedLocation, "event location survives conversion on a secondary display")
        expect(event.source == PointerSource(pid: pid, state: state), "Quartz source fields survive conversion")
        return event
    }

    let move = input(.mouseMoved, .left, pid: 0, state: 1)
    let drag = input(.rightMouseDragged, .right, pid: 42, state: 0)
    let click = input(.leftMouseDown, .left, pid: 42, state: 0)
    let right = input(.rightMouseDown, .right, pid: 42, state: 0)
    let middle = input(.otherMouseDown, .center, pid: 0, state: 0)
    var settings = FXSettings()
    expect(move.source != middle.source, "different source states can separate the same PID")
    expect(move.effect(for: settings) == .trail, "free motion draws by default")
    expect(middle.effect(for: settings) == .click, "middle click draws by default")
    let forwarded = [input(.rightMouseDown, .right, pid: 101, state: 0),
                     input(.otherMouseDown, .center, pid: 101, state: 0)]
    var colors = PointerColors()
    let remapper = "cn.better365.BetterAndBetter"
    for event in forwarded {
        expect(event.effect(for: settings) == .click &&
               colors.route(event.source, app: remapper, settings: settings).slot == .primary,
               "remapped right and middle clicks use the system theme")
    }
    expect(colors.route(right.source, app: nil, settings: settings).slot == .alternate(1),
           "a separate pointer keeps the first alternate for its own right click")
    let restarted = PointerSource(pid: 8701, state: 0)
    expect(colors.route(restarted, app: remapper, settings: settings).source == move.source,
           "button remapping survives a process restart")
    expect(colors.route(restarted, app: "example.other", settings: settings).source == restarted,
           "other apps with the same source state stay separate")
    settings.trailAlwaysVisible = false
    settings.rightClickEnabled = false
    settings.middleClickEnabled = false
    expect(move.effect(for: settings) == nil, "another source dragging cannot enable free motion")
    expect(drag.effect(for: settings) == .trail, "drag works independently of right click toggle")
    expect(click.effect(for: settings) == .click, "left click still draws in drag-only mode")
    expect(right.effect(for: settings) == nil && middle.effect(for: settings) == nil, "button toggles respected")
}

func testLocalMouseMonitor() {
    // Dispatch only inside this process. The panel is never shown.
    let app = NSApplication.shared
    let panel = NSPanel(contentRect: NSRect(x: 40, y: 80, width: 200, height: 160),
                        styleMask: [.borderless], backing: .buffered, defer: false)
    panel.acceptsMouseMovedEvents = true
    let point = NSPoint(x: 55, y: 35)
    let types: [NSEvent.EventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved]
    var inputs: [MouseInput] = []
    var monitor: MouseMonitor? = MouseMonitor()
    monitor?.start { inputs.append($0) }
    func send(_ type: NSEvent.EventType) {
        let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: panel.windowNumber, context: nil,
                                       eventNumber: 1, clickCount: 1, pressure: 1)!
        app.sendEvent(event)
    }
    types.forEach(send)
    expect(inputs.map(\.type) == [.leftMouseDown, .leftMouseDragged, .mouseMoved],
           "panel receives one preview per click, drag and move")
    expect(inputs.allSatisfy { $0.origin == .local && $0.point == panel.convertPoint(toScreen: point) },
           "panel previews carry local origin and screen coordinates")
    monitor = nil
    send(.mouseMoved)
    expect(inputs.count == 3, "dropping monitor ends local previews")
}

// MARK: - Theme colors and pointer assignment

func testEffectPalettes() {
    let classic = EffectPalette(.classic)
    expect(classic.disk == BAEffect.disk.colorKeys && classic.rings == BAEffect.rings.colorKeys,
           "original disk and ring colors unchanged")
    expect(classic.shards == BAEffect.shards.colorKeys, "original shard colors unchanged")
    expect(classic.trail == BAEval.color(BAEffect.trail.gradient, 0.98), "original trail sampling unchanged")
    expect(classic.highlightProtection == 0, "original white highlights")

    for theme in ThemeColor.presets + [ThemeColor(0x000000), ThemeColor(0x888888), ThemeColor(0xFFFFFF)] {
        expect(ThemeColor(theme.color) == theme, "native picker sRGB round trip: \(theme.hex)")
        let palette = EffectPalette(theme)
        for (keys, original) in [(palette.disk, classic.disk), (palette.rings, classic.rings),
                                 (palette.shards, classic.shards)] {
            expect(keys.first == original.first, "initial flash stays white")
            expect(keys.map { $0[0] } == original.map { $0[0] }, "animation timings unchanged")
            expect(keys.allSatisfy { $0.dropFirst().allSatisfy { $0.isFinite && (0...255).contains($0) } },
                   "all keyframes stay in gamut")
        }
        let swatches = (0..<12).map { theme.alternate($0).hex }
        expect(Set(swatches).count == 12 && swatches.first == theme.hex, "distinct hue sequence: \(theme.hex)")
    }

    if let gpu = MTLCreateSystemDefaultDevice() {
        do {
            let library = try gpu.makeLibrary(source: ShaderSource.source, options: nil)
            for name in ["disk_fragment", "ring_fragment", "triangle_fragment", "trail_fragment", "bloom_add_fragment"] {
                expect(library.makeFunction(name: name) != nil, "compiled theme shader: \(name)")
            }
        } catch {
            expect(false, "Metal shader compilation failed: \(error)")
        }
    }

    let red = EffectPalette(ThemeColor(0xFF0000))
    expect(red.trail == SIMD3(255, 0, 0) && red.rings.last![1] > red.rings.last![3], "red controls trail and rings")
    let grey = EffectPalette(ThemeColor(0x888888))
    expect(grey.shards.allSatisfy { abs($0[1] - $0[3]) < 0.01 }, "neutral theme produces neutral particles")

    var settings = FXSettings()
    var cache = PaletteCache()
    cache.apply(settings)
    let alternate = cache.palette(for: .alternate(1))
    expect(alternate.trail == settings.themeColor.alternate(1).rgb, "preview matches renderer")
    for slot in 2...130 { _ = cache.palette(for: .alternate(slot)) }
    expect(cache.palette(for: .alternate(1)).trail == alternate.trail, "cache eviction keeps assigned colors")
    settings.automaticPointerColors = false
    cache.apply(settings)
    expect(cache.palette(for: .alternate(1)).trail == classic.trail, "disable automatic colors without merging paths")
    settings.themeColor = ThemeColor(0xFF0000)
    cache.apply(settings)
    expect(cache.palette(for: .alternate(1)).disk == red.disk, "live theme change updates all slots")
    settings.automaticPointerColors = true
    cache.apply(settings)
    expect(cache.palette(for: .alternate(1)).trail == settings.themeColor.alternate(1).rgb, "cached alternates also follow changes")
}

func testPointerColors() {
    let a = PointerSource(pid: 77, state: 0)
    let b = PointerSource(pid: 53, state: 0)
    let physical = PointerSource(pid: 0, state: 1)
    var colors = PointerColors()
    expect(colors.slot(for: a) == .alternate(1) && colors.slot(for: physical) == .primary, "automation arriving first leaves primary reserved")
    expect(colors.slot(for: b) == .alternate(2) && colors.slot(for: a) == .alternate(1), "assignment follows arrival order, not PID")
    expect(colors.slot(for: .unknown) == .primary, "missing Quartz event falls back to primary")
    expect(colors.slot(for: PointerSource(pid: 0, state: 0)) == .alternate(3), "real zero pair distinct from unavailable source")

    let ps = ParticleSystem()
    ps.addClick(at: SIMD2(50, 50), slot: colors.slot(for: b))
    ps.addClick(at: SIMD2(100, 50), slot: colors.slot(for: physical))
    ps.update(now: 1)
    expect(ps.bursts.map(\.slot) == [.alternate(2), .primary], "pending clicks preserve palette through disk and ring creation")
    expect(ps.shards.prefix(BAEffect.shards.clickCount).allSatisfy { $0.slot == .alternate(2) } &&
           ps.shards.suffix(BAEffect.shards.clickCount).allSatisfy { $0.slot == .primary }, "click shards follow their parent")
    ps.clear()
    for display in [ps, ParticleSystem()] {
        display.addTrailPoint(at: .zero, source: a, slot: colors.slot(for: a), now: 2)
        display.addTrailPoint(at: SIMD2(150, 0), source: a, slot: colors.slot(for: a), now: 2.05)
        expect(display.trails[a]?.slot == .alternate(1) && display.shards.first?.slot == .alternate(1), "consistent trail and shard hue across displays")
        display.update(now: 3)
    }
    expect(colors.slot(for: a) == .alternate(1), "trail expiry does not change assignment")
}

func testPointerRules() {
    let store = SettingsStore()
    store.model = FXSettings()
    let id = "test.agent"
    let remapper = "cn.better365.BetterAndBetter"
    let pointer = PointerSource(pid: 87, state: 0)
    var colors = PointerColors()
    var cache = PaletteCache()
    let red = ThemeColor(0xFF1122)
    store.setColor(red, for: .alternate(1))
    store.setColor(ThemeColor(0xFFAA55), for: .application(id))
    store.setRule(.automatic, for: remapper)
    store.setRule(.primary, for: "test.mouse")
    let saved = try! JSONDecoder().decode(FXSettings.self, from: JSONEncoder().encode(store.model))
    expect(saved.pointerRules == store.model.pointerRules && saved.pointerColors == [1: red],
           "persist fixed colors, default overrides and custom slots")
    let route = colors.route(pointer, app: id, settings: saved)
    expect(route.source == pointer && route.slot == .application(id), "fixed app keeps its own trail")
    expect(colors.route(pointer, app: "test.mouse", settings: saved).source == .system, "primary mapping shares system trail")
    expect(colors.route(.init(pid: 99, state: 0), app: remapper, settings: saved).slot == .alternate(1),
           "fixed and primary do not consume slots, automatic overrides the built-in rule")
    cache.apply(saved)
    expect(cache.palette(for: .alternate(1)).trail == red.rgb, "custom alternate used by renderer")
    store.model.automaticPointerColors = false
    cache.apply(store.model)
    expect(cache.palette(for: route.slot).trail == ThemeColor(0xFFAA55).rgb, "fixed color overrides auto switch")
    store.setColor(red, for: route.slot)
    cache.apply(store.model)
    expect(cache.palette(for: route.slot).trail == red.rgb, "editing fixed color refreshes active effects")
    store.setColor(nil, for: .alternate(1))
    store.setRule(.primary, for: remapper)
    expect(store.model.pointerColors.isEmpty && store.model.pointerRules[remapper] == nil, "reset removes overrides")
    let ps = ParticleSystem()
    ps.addTrailPoint(at: .zero, source: pointer, slot: .alternate(1), now: 0)
    ps.addTrailPoint(at: SIMD2(15, 0), source: pointer, slot: route.slot, now: 0.01)
    expect(ps.trails[pointer]?.slot == route.slot, "changing a rule updates a continuous trail")
    store.resetToDefaults()
    expect(store.model.pointerRules.isEmpty && store.model.pointerColors.isEmpty, "reset rules and colors")
}

func testThemeSettings() {
    let decoder = JSONDecoder()
    let old = try! decoder.decode(FXSettings.self, from: Data("{}".utf8))
    expect(old.themeColor == .classic && old.automaticPointerColors && !old.tintedRings, "beta1 settings migrate")
    let data = Data(##"{"themeColor":"#fe3190","automaticPointerColors":false,"tintedRings":true}"##.utf8)
    let settings = try! decoder.decode(FXSettings.self, from: data)
    let roundTrip = try! decoder.decode(FXSettings.self, from: JSONEncoder().encode(settings))
    expect(roundTrip.themeColor.hex == "#FE3190" && !roundTrip.automaticPointerColors && roundTrip.tintedRings,
           "theme settings round-trip")
    let bad = try! decoder.decode(FXSettings.self, from: Data(#"{"themeColor":"bad","enabled":false}"#.utf8))
    expect(bad.themeColor == .classic && !bad.enabled, "invalid color does not reset other preferences")
}

// MARK: - SettingsStore

func testSettingsStore() {
    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("baclick-store-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let oldCwd = FileManager.default.currentDirectoryPath
    defer {
        FileManager.default.changeCurrentDirectoryPath(oldCwd)
        try? FileManager.default.removeItem(at: tmp)
    }
    FileManager.default.changeCurrentDirectoryPath(tmp.path)

    let store = SettingsStore()

    // binding writes through to the model.
    store.binding(\.trailScale).wrappedValue = 5.5
    expect(store.model.trailScale == 5.5, "binding updates model")

    // clickScaleBinding writes disk/ring/shard together.
    store.clickScaleBinding().wrappedValue = 1.25
    expect(store.model.diskScale == 1.25, "clickScale sets diskScale")
    expect(store.model.ringScale == 1.25, "clickScale sets ringScale")
    expect(store.model.shardScale == 1.25, "clickScale sets shardScale")

    // persist writes JSON to the cwd settings.json (persistURL picks it).
    try? "{}".write(to: tmp.appendingPathComponent("settings.json"), atomically: true, encoding: .utf8)
    store.flushPendingChanges()
    guard let data = try? Data(contentsOf: tmp.appendingPathComponent("settings.json")),
          let roundtrip = try? JSONDecoder().decode(FXSettings.self, from: data) else {
        expect(false, "persist wrote readable JSON")
        return
    }
    expect(roundtrip.trailScale == 5.5, "persisted trailScale round-trips")
}

// MARK: - L10n

func testL10n() {
    expect(L10n.strings.isEmpty == false, "L10n has strings")
    for (key, pair) in L10n.strings {
        expect(!pair.zh.isEmpty, "L10n zh non-empty: \(key)")
        expect(!pair.en.isEmpty, "L10n en non-empty: \(key)")
    }
    expect(!L10n.t("quit").isEmpty, "L10n.t returns non-empty")
    // The two variants must actually differ (real translation, not a no-op).
    for (key, pair) in L10n.strings where key != "panelTitle" {
        expect(pair.zh != pair.en, "L10n zh/en differ: \(key)")
    }
}

// MARK: - UpdateManager version parsing (pure functions)

func testVersionCompare() {
    expect(UpdateManager.normalizeVersion("v1.2.3") == [1, 2, 3], "normalize: strips leading v")
    expect(UpdateManager.normalizeVersion("1.2.3") == [1, 2, 3], "normalize: plain version")
    expect(UpdateManager.normalizeVersion("v0.1.1") == [0, 1, 1], "normalize: 0.x version")
    expect(UpdateManager.normalizeVersion("  V2.0 ") == [2, 0], "normalize: trims + uppercase V")

    expect(UpdateManager.compare([1, 0, 0], [1, 0, 0]) == 0, "compare: equal")
    expect(UpdateManager.compare([1, 0, 0], [1, 0, 1]) == -1, "compare: older")
    expect(UpdateManager.compare([2, 0, 0], [1, 9, 9]) == 1, "compare: newer")
    expect(UpdateManager.compare([1, 2], [1, 2, 0]) == 0, "compare: missing components are zero")
    expect(UpdateManager.compare([1, 2], [1, 2, 1]) == -1, "compare: shorter is older")

    // Pre-release suffixes (semver-ish): newer core wins, own release wins.
    expect(UpdateManager.compare("0.2.2-beta1", "0.2.1") == 1, "compare: beta above older release")
    expect(UpdateManager.compare("0.2.2-beta1", "0.2.2") == -1, "compare: beta below its own release")
    expect(UpdateManager.compare("0.2.2", "0.2.2-beta1") == 1, "compare: release above its beta")
    expect(UpdateManager.compare("1.0.0-alpha", "1.0.0-alpha") == 0, "compare: identical betas equal")
    expect(UpdateManager.compare("v0.2.1", "0.2.2-beta1") == -1, "compare: tag with v-prefix handled")
    expect(UpdateManager.normalizeVersion("0.2.2-beta1") == [0, 2, 2], "normalize: core keeps suffix-segment")
}

// MARK: - L10n Japanese + language override

func testL10nJapanese() {
    // Every zh/en key must have a Japanese translation.
    for (key, pair) in L10n.strings {
        let ja = L10n.ja[key]
        expect(ja != nil, "L10n ja key exists: \(key)")
        expect(!(ja ?? "").isEmpty, "L10n ja non-empty: \(key)")
        expect(ja != pair.en, "L10n ja differs from en: \(key)")
    }
    // Explicit overrides dispatch correctly (system default untouched).
    L10n.language = .ja
    expect(L10n.t("quit").hasSuffix("終了"), "L10n: ja override resolves")
    L10n.language = .en
    expect(L10n.t("quit") == "Quit BA Click", "L10n: en override resolves")
    L10n.language = .zh
    expect(L10n.t("quit") == "退出 BA Click", "L10n: zh override resolves")
    L10n.language = .system
}

// MARK: - GitHub proxy URL construction (pure)

func testProxyURLs() {
    for prefix in GitHubProxy.api {
        expect(
            URL(string: prefix + AppInfo.latestReleaseAPI.absoluteString) != nil,
            "proxy API URL builds: \(prefix)"
        )
        expect(prefix.hasSuffix("/"), "proxy API prefix ends with /: \(prefix)")
    }
    for prefix in GitHubProxy.download {
        expect(
            URL(string: prefix + "https://github.com/x/y/releases/download/v1/a.dmg") != nil,
            "proxy download URL builds: \(prefix)"
        )
        expect(prefix.hasSuffix("/"), "proxy download prefix ends with /: \(prefix)")
    }
}

// MARK: - Update helper script safety invariants (pure)

/// The helper script replaces the running app, so its safety behavior is
/// release-critical: pin the invariants here (it runs detached after the app
/// quits, where nothing else guards it).
func testUpdateHelperScript() {
    let script = UpdateManager.helperScriptText()

    expect(script.hasPrefix("#!/bin/bash"), "helper: shebang")

    // Signature gate: only replace the app with a build signed by the same
    // certificate (designated requirement = identifier + pinned cert hash).
    expect(script.contains("designated => "), "helper: extracts running app's requirement")
    expect(script.contains("codesign --verify --strict -R="), "helper: verifies new app against requirement")
    expect(script.contains("-z \"$REQ\""), "helper: refuses when no requirement can be extracted")

    // Atomic swap with rollback: stage a copy first, rename-swap, restore the
    // old app if the swap fails. The old delete-then-copy must stay gone.
    expect(script.contains(".ba-click-update-stage"), "helper: stages the new app beside the old one")
    expect(script.contains(".ba-click-update-old"), "helper: keeps the old app until the swap succeeds")
    expect(script.contains("mv \"$OLD\" \"$CURRENT_APP\""), "helper: rolls back on failed swap")
    expect(!script.contains("rm -rf \"$CURRENT_APP\""), "helper: never deletes the running app up front")

    // Args are positional; $1..$7 must stay in sync with spawnDetached.
    expect(script.contains("APP_PID=\"$1\""), "helper: reads pid argument")
    expect(script.contains("SELF=\"$7\""), "helper: reads self-path argument")
}

// MARK: - DrawPacer adaptive pacing

func testDrawPacer() {
    let budget = 1.0 / 240.0

    // Healthy pacing: ticks exactly on budget -> always draws, no degrade.
    var pacer = DrawPacer()
    var t = 0.0
    for _ in 0..<60 {
        t += budget
        expect(pacer.shouldDraw(at: t, budget: budget), "pacer: healthy ticks always draw")
    }
    expect(!pacer.degraded, "pacer: healthy pacing never degrades")

    // Sustained 4x-over-budget ticks -> degrade to every-second-tick draws.
    t = 0
    pacer = DrawPacer()
    var sawSkip = false
    for _ in 0..<40 {
        t += budget * 4
        if !pacer.shouldDraw(at: t, budget: budget) { sawSkip = true }
    }
    expect(sawSkip, "pacer: sustained over-budget ticks skip draws")
    expect(pacer.degraded, "pacer: degrades under sustained contention")

    // Contention ends (ticks back to budget): degraded mode alternates
    // draw/skip at first, then 3 good draw deltas restore full rate, which
    // then holds — regardless of the parity when recovery happened.
    var recovered = false
    var allDrewAfterRecovery = true
    for _ in 0..<40 {
        t += budget
        let drew = pacer.shouldDraw(at: t, budget: budget)
        if !pacer.degraded { recovered = true }
        if recovered { allDrewAfterRecovery = allDrewAfterRecovery && drew }
    }
    expect(recovered, "pacer: recovers once contention stops")
    expect(allDrewAfterRecovery, "pacer: stays full rate after recovery")

    // A huge tick gap (idle stop / sleep) is a restart, not contention:
    // the EMA resets so no false degrade follows.
    pacer = DrawPacer()
    t = 0
    for _ in 0..<30 {
        t += budget * 4
        _ = pacer.shouldDraw(at: t, budget: budget)
    }
    expect(pacer.degraded, "pacer: degraded before the restart gap")
    t += 1.0
    _ = pacer.shouldDraw(at: t, budget: budget)
    t += budget
    _ = pacer.shouldDraw(at: t, budget: budget)
    expect(abs(pacer.ema - budget) < 1e-9, "pacer: EMA reset by the restart gap")
}

// MARK: - ScreenGeometry routing (multi-display)

func testScreenGeometryRouting() {
    // Two 1920x1080 displays side by side; the left one is "main" (origin 0),
    // so the right display's global frame starts at x=1920.
    let left = NSRect(x: 0, y: 0, width: 1920, height: 1080)
    let right = NSRect(x: 1920, y: 0, width: 1920, height: 1080)
    let frames = [left, right]

    expect(ScreenGeometry.frameIndex(for: NSPoint(x: 100, y: 100), in: frames) == 0, "routing: point on left display")
    expect(ScreenGeometry.frameIndex(for: NSPoint(x: 2000, y: 500), in: frames) == 1, "routing: point on right display")
    // Edges are inclusive, so a point exactly on a shared edge belongs to
    // the first containing frame — imperceptible either way.
    expect(ScreenGeometry.frameIndex(for: NSPoint(x: 1920, y: 0), in: frames) == 0, "routing: shared edge belongs to the first containing frame")
    // No frame contains the point -> nearest display wins.
    expect(ScreenGeometry.frameIndex(for: NSPoint(x: 3900, y: 500), in: frames) == 1, "routing: nearest display on miss (right)")
    expect(ScreenGeometry.frameIndex(for: NSPoint(x: -50, y: 500), in: frames) == 0, "routing: nearest display on miss (left)")
    expect(ScreenGeometry.frameIndex(for: NSPoint(x: 1, y: 1), in: []) == nil, "routing: no screens at all")

    // Local conversion subtracts the display origin — under the old
    // single-overlay math, secondary-display clicks stayed offset by the
    // main screen's frame.
    let local = ScreenGeometry.shared.convert(NSPoint(x: 2000, y: 500), in: right)
    expect(local.x == 80 && local.y == 500, "routing: local point subtracts the display origin")
}

// MARK: - SingleInstance lock (filesystem)

func testSingleInstanceLock() {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("baclick-tests-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let lock = dir.appendingPathComponent("instance.lock")

    expect(SingleInstance.acquire(lockURL: lock), "first acquire wins the lock")
    expect(!SingleInstance.acquire(lockURL: lock), "second acquire on the same lock is refused")
    expect(
        SingleInstance.acquire(lockURL: dir.appendingPathComponent("other.lock")),
        "a different lock file is independent"
    )
}

// MARK: - Up-to-date label formatting (pure)

func testUpToDateLabel() {
    // The label must show the RUNNING version: a beta build (newer than the
    // release feed) previously displayed the feed's older release number.
    let original = L10n.language
    defer { L10n.language = original }
    for lang in [L10n.Language.zh, .en, .ja] {
        L10n.language = lang
        let label = L10n.upToDateLabel(currentVersion: "0.3.0-beta1")
        expect(label.hasPrefix("v0.3.0-beta1"), "single version prefix for \(lang)")
    }
}

// MARK: - Automatic update check throttling (pure)

func testAutoCheckThrottle() {
    let now = Date()
    expect(UpdateManager.isAutoCheckDue(lastCheck: nil, now: now), "auto check: first check always due")
    expect(
        !UpdateManager.isAutoCheckDue(lastCheck: now.addingTimeInterval(-10), now: now),
        "auto check: throttled within the window"
    )
    expect(
        UpdateManager.isAutoCheckDue(lastCheck: now.addingTimeInterval(-61), now: now),
        "auto check: due again after the window"
    )
    // A custom (shorter) throttle must be honored.
    expect(
        UpdateManager.isAutoCheckDue(lastCheck: now.addingTimeInterval(-10), now: now, throttle: 5),
        "auto check: honors a custom throttle"
    )
}

// MARK: - Homebrew install detection (pure)

func testHomebrewInstallDetection() {
    // Cask installs live in the versioned Caskroom, symlinked into
    // /Applications — self-update must be refused for those paths.
    expect(
        UpdateManager.isHomebrewInstall(
            bundlePath: "/opt/homebrew/Caskroom/ba-click/1.0.0/BA Click.app"
        ),
        "homebrew: Apple Silicon Caskroom path detected"
    )
    expect(
        UpdateManager.isHomebrewInstall(
            bundlePath: "/usr/local/Caskroom/ba-click/1.0.0/BA Click.app"
        ),
        "homebrew: Intel Caskroom path detected"
    )
    expect(
        !UpdateManager.isHomebrewInstall(bundlePath: "/Applications/BA Click.app"),
        "homebrew: plain /Applications install not detected"
    )
    expect(
        !UpdateManager.isHomebrewInstall(bundlePath: "/tmp/build/BA Click.app"),
        "homebrew: dev bundle location not detected"
    )
}

// MARK: - Update check (live network; opt-in via BA_TEST_NETWORK=1)

/// Exercises the real GitHub latest-release API + proxy fallback. Skipped
/// unless BA_TEST_NETWORK is set (unauthenticated API is rate-limited to 60/hr).
func testUpdateCheckLive() {
    guard getenv("BA_TEST_NETWORK") != nil else { return }

    // Full checkForUpdates() flow: direct, then proxies.
    let manager = UpdateManager()
    manager.checkForUpdates()
    let deadline = Date().addingTimeInterval(20)
    while manager.state == .checking && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }
    expect(
        manager.state == .upToDate || manager.state == .updateAvailable,
        "live update check resolves (state=\(manager.state))"
    )

    // Live-verify the primary proxy forwards the latest-release API JSON.
    guard let proxyURL = URL(string: GitHubProxy.api[0] + AppInfo.latestReleaseAPI.absoluteString) else { return }
    var request = URLRequest(url: proxyURL)
    request.timeoutInterval = 15
    let semaphore = DispatchSemaphore(value: 0)
    var proxyOK = false
    URLSession.shared.dataTask(with: request) { data, _, _ in
        if let data,
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           object["tag_name"] as? String != nil {
            proxyOK = true
        }
        semaphore.signal()
    }.resume()
    _ = semaphore.wait(timeout: .now() + 20)
    expect(proxyOK, "gh-proxy.org forwards the latest-release API")
}

// MARK: - FXSettings defaults + loading

func testFXSettings() {
    let defaults = FXSettings()
    expect(defaults.trailScale == 2.2, "default trailScale = 2.2 (tuned best)")
    expect(defaults.diskScale == 0.8, "default diskScale = 0.8")
    expect(defaults.clickBloomStrength == 0.1, "default clickBloomStrength = 0.1")
    expect(defaults.trailBloomStrength == 3.5, "default trailBloomStrength = 3.5")
    expect(defaults.showInFullscreen == true, "default showInFullscreen = true")
    expect(defaults.enabled == true, "default enabled = true")
    expect(defaults.trailAlwaysVisible == true, "default trailAlwaysVisible = true")
    expect(defaults.rightClickEnabled == true, "default rightClickEnabled = true")
    expect(defaults.middleClickEnabled == true, "default middleClickEnabled = true")
    expect(defaults.powerConnectedOnly == false, "default powerConnectedOnly = false (effects on battery)")
    expect(defaults.autoUpdateCheck == true, "default autoUpdateCheck = true")
    expect(defaults.clickBrightness == 1.0, "default clickBrightness = 1.0")
    expect(defaults.clickDiskOpacity == 1.0, "default clickDiskOpacity = 1.0")
    expect(defaults.triangleOpacity == 1.0, "default triangleOpacity = 1.0")
    expect(defaults.refreshRate == 60, "default refreshRate = 60")

    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("baclick-tests-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let oldCwd = FileManager.default.currentDirectoryPath
    defer {
        FileManager.default.changeCurrentDirectoryPath(oldCwd)
        try? FileManager.default.removeItem(at: tmp)
    }
    FileManager.default.changeCurrentDirectoryPath(tmp.path)
    let settingsURL = tmp.appendingPathComponent("settings.json")

    // Valid settings override defaults; unset keys keep defaults.
    try? "{\"trailScale\": 9.9, \"diskScale\": 0.5}".write(to: settingsURL, atomically: true, encoding: .utf8)
    let loaded = FXSettings.load()
    expect(loaded.trailScale == 9.9, "valid settings override trailScale")
    expect(loaded.diskScale == 0.5, "valid settings override diskScale")
    expect(loaded.bloomStrength == 1.7, "unset keys keep defaults")

    // Unknown keys are tolerated (ignored) without breaking decode.
    try? "{\"trailScale\": 3.0, \"bloomStrength\": 2.0, \"bogusKey\": 123}".write(to: settingsURL, atomically: true, encoding: .utf8)
    let loaded2 = FXSettings.load()
    expect(loaded2.trailScale == 3.0, "unknown keys tolerated")
    expect(loaded2.bloomStrength == 2.0, "known keys still decode with unknown present")

    // Invalid JSON falls back to defaults.
    try? "{not json".write(to: settingsURL, atomically: true, encoding: .utf8)
    let loaded3 = FXSettings.load()
    expect(loaded3.trailScale == 2.2, "invalid JSON falls back to defaults")

    expect((try? String(contentsOf: settingsURL, encoding: .utf8)) == "{not json", "launch preserves malformed input")
    let recovered = SettingsStore()
    recovered.binding(\.trailScale).wrappedValue = 2.5
    recovered.flushPendingChanges()
    let backups = try! FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)
        .filter { $0.lastPathComponent.contains("settings.json.invalid-") }
    expect(backups.count == 1 && (try? String(contentsOf: backups[0], encoding: .utf8)) == "{not json",
           "first edit preserves the original before atomic replacement")
    expect(FXSettings.load().trailScale == 2.5, "quit flush writes pending edit")

    // 0.2.1 toggles decode from a minimal file and round-trip through encode.
    let fragment = Data(#"{"powerConnectedOnly": true, "autoUpdateCheck": false}"#.utf8)
    let decoded = try! JSONDecoder().decode(FXSettings.self, from: fragment)
    expect(decoded.powerConnectedOnly == true, "powerConnectedOnly decodes")
    expect(decoded.autoUpdateCheck == false, "autoUpdateCheck decodes")
    expect(decoded.enabled == true, "absent toggles keep defaults")
    let roundtrip = try! JSONDecoder().decode(
        FXSettings.self,
        from: try! JSONEncoder().encode(decoded)
    )
    expect(
        roundtrip.powerConnectedOnly == true && roundtrip.autoUpdateCheck == false,
        "new toggles round-trip through encode/decode"
    )

    // 0.3.2: language + click statistics fields.
    let fragment2 = Data(#"{"language": "ja", "clickCountEnabled": true, "clickCount": 42, "forceTopmost": true}"#.utf8)
    let decoded2 = try! JSONDecoder().decode(FXSettings.self, from: fragment2)
    expect(decoded2.language == "ja", "language decodes")
    expect(decoded2.clickCountEnabled == true, "clickCountEnabled decodes")
    expect(decoded2.clickCount == 42, "clickCount decodes")
    expect(decoded2.forceTopmost == true, "forceTopmost decodes")
    let roundtrip2 = try! JSONDecoder().decode(
        FXSettings.self,
        from: try! JSONEncoder().encode(decoded2)
    )
    expect(
        roundtrip2.language == "ja" && roundtrip2.clickCount == 42 && roundtrip2.forceTopmost == true,
        "language + click count + forceTopmost round-trip"
    )

    // persistURL prefers an existing cwd settings.json. (Build the expected URL
    // the same way persistURL does — the cwd is /private/var/... while the
    // temp dir URL is /var/..., so a direct string comparison would differ.)
    try? "{}".write(to: settingsURL, atomically: true, encoding: .utf8)
    let expectedCwdURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("settings.json")
    expect(FXSettings.persistURL() == expectedCwdURL, "persistURL prefers existing cwd file")
}

func testDisplayFrames() {
    var left = DisplayFrameState()
    var right = DisplayFrameState()
    expect(left.action(active: false, paced: true) == .idle && !left.needsTick, "clean screen sleeps")
    expect(left.action(active: true, paced: true) == .draw, "active display draws")
    left.submit(hasContent: true)
    expect(left.action(active: false, paced: true) == .wait && left.needsTick, "disable during GPU work keeps ticking")
    left.complete(success: true)
    expect(left.action(active: true, paced: false) == .wait, "pacer skip never triggers a second draw")
    right.submit(hasContent: true)
    right.complete(success: true)
    expect(left.action(active: false, paced: false) == .clear && right.action(active: true, paced: false) == .wait,
           "only the expired screen needs a blank frame")
    left.submit(hasContent: false)
    expect(left.needsTick && left.action(active: false, paced: true) == .wait, "wait for erase completion")
    left.complete(success: false)
    expect(left.action(active: false, paced: true) == .clear, "failed erase retries")
    left.submit(hasContent: false)
    left.complete(success: true)
    expect(!left.needsTick && right.needsTick, "screens sleep independently")
    right.submit(hasContent: false)
    right.complete(success: true)
    expect(!right.needsTick, "natural expiry can finish with an already blank frame")

    let small = CGRect(x: -1280, y: 100, width: 1280, height: 800)
    expect(!ScreenGeometry.isFullscreen(CGRect(x: 0, y: 0, width: 1500, height: 900), on: small),
           "a large window on another display does not hide effects")
    expect(ScreenGeometry.isFullscreen(small, on: small), "negative display origins work")
    var settings = FXSettings()
    for value: Float in [0, 0.5, 1, 2] {
        settings.clickBrightness = value
        expect(approx(Renderer.clickEmission(settings, sceneTarget: true), value * settings.clickBloomStrength),
               "HDR click brightness scales through zero")
        expect(approx(Renderer.clickEmission(settings, sceneTarget: false), max(value, 1)),
               "visible core stays colored at low brightness")
    }
}

func testPartialPointerSettings() {
    let json = ##"""
    {"pointerColors":{"1":"#ABCDEF","2":"bad","3":42,"-1":"#FF0000","0":"#112233","999999":"#123456","4":"#112233"},
     "pointerRules":{"test.one":"primary","test.two":"#123456","bad":"oops","bad2":false,"":"primary"}}
    """##
    let model = try! JSONDecoder().decode(FXSettings.self, from: Data(json.utf8))
    expect(model.pointerColors == [1: ThemeColor(0xABCDEF), 4: ThemeColor(0x112233)], "keep valid colors and reject invalid indices")
    expect(model.pointerRules == ["test.one": .primary, "test.two": .fixed(ThemeColor(0x123456))],
           "malformed app rules leave siblings intact")
    var assignment = PointerColors()
    let first = PointerSource(pid: 99, state: 0)
    _ = assignment.slot(for: first)
    var stable = true
    for pid in 100...620 {
        _ = assignment.slot(for: PointerSource(pid: Int64(pid), state: 0))
        if assignment.slot(for: first) != .alternate(1) { stable = false }
    }
    expect(stable, "active assignment survives transient senders")
    assignment.remove(pid: 99)
    expect(assignment.slot(for: PointerSource(pid: 901, state: 0)) == .alternate(1), "terminated source releases its slot")
}

func testDownloadStaging() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }
    let source = tmp.appendingPathComponent("download")
    func response(_ status: Int, _ mime: String = "application/octet-stream") -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: "https://example.invalid/test.dmg")!, statusCode: status,
                        httpVersion: "HTTP/1.1", headerFields: ["Content-Type": mime])!
    }
    try Data(repeating: 65, count: 1024).write(to: source)
    expect(UpdateManager.stageDownload(source, response: response(200)) == nil, "200 with non-image content falls back")
    var image = Data(repeating: 0, count: 1024)
    image.replaceSubrange(512..<516, with: "koly".utf8)
    if let path = ProcessInfo.processInfo.environment["BA_TEST_DMG"] {
        image = try Data(contentsOf: URL(fileURLWithPath: path))
    }
    try image.write(to: source)
    for status in [403, 502, 206] {
        expect(UpdateManager.stageDownload(source, response: response(status)) == nil, "HTTP \(status) is rejected")
    }
    expect(UpdateManager.stageDownload(source, response: response(200, "text/html")) == nil, "HTML proxy response rejected")
    expect(UpdateManager.stageDownload(source, response: nil) == nil, "requires HTTP status")
    guard let staged = UpdateManager.stageDownload(source, response: response(200)) else {
        expect(false, "stage valid DMG")
        return
    }
    defer { try? fm.removeItem(at: staged) }
    expect(!fm.fileExists(atPath: source.path) && (try? Data(contentsOf: staged)) == image,
           "moved image survives URLSession cleanup")
}

testDisplayFrames()
testPartialPointerSettings()
try testDownloadStaging()

testBAEval()
testParticleSystem()
testTrailAnchorStale()
testIndependentTrails()
testMouseInput()
testLocalMouseMonitor()
testEffectPalettes()
testPointerColors()
testPointerRules()
testThemeSettings()
testFXSettings()
testL10n()
testL10nJapanese()
testSettingsStore()
testSettingsResetToDefaults()
testVersionCompare()
testProxyURLs()
testDrawPacer()
testScreenGeometryRouting()
testSingleInstanceLock()
testUpToDateLabel()
testAutoCheckThrottle()
testHomebrewInstallDetection()
testUpdateHelperScript()
testUpdateCheckLive()

print("passed: \(passed), failed: \(failures)")
if failures > 0 {
    exit(1)
}
