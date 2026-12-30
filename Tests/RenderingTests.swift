import AppKit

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
        expect(approx(ParticlePass.clickEmission(settings, sceneTarget: true), value * settings.clickBloomStrength),
               "HDR click brightness scales through zero")
        expect(approx(ParticlePass.clickEmission(settings, sceneTarget: false), max(value, 1)),
               "visible core stays colored at low brightness")
    }
}

func testRenderTiming() {
    var timing = RenderTiming(rate: 60)
    timing.wake(at: 1)
    expect(!timing.isStalled(at: 1.5), "watchdog allows half a second")
    expect(timing.isStalled(at: 1.51), "watchdog detects a silent link")
    timing.wake(at: 2)
    expect(timing.tick(at: 2, effectsAllowed: true), "wake allows immediate drawing")
    timing.didDraw(at: 2)
    for i in 1...45 {
        _ = timing.tick(at: 2 + Double(i) / 60, effectsAllowed: true)
    }
    expect(!timing.isStalled(at: 2.76), "a busy GPU with live display ticks needs no restart")
    expect(!timing.degraded && timing.bloomScale == 0.25, "old frame reduces glow even at healthy tick rate")
    for i in 46...90 {
        let now = 2 + Double(i) / 60
        _ = timing.tick(at: now, effectsAllowed: true)
        timing.didDraw(at: now)
    }
    expect(timing.bloomScale == 0.5, "fresh frames restore glow")
    expect(timing.setRate(120) && !timing.setRate(120), "refresh rate change applies once")
    timing.wake(at: 10)
    expect(timing.lastDraw == 0 && !timing.isStalled(at: 10), "idle time is excluded on wake")
    _ = timing.tick(at: 10, effectsAllowed: true)
    _ = timing.tick(at: 10.04, effectsAllowed: true)
    expect(timing.degraded && timing.bloomScale == 0.25, "slow ticks also reduce glow")
}

func testFullscreenDetector() {
    let left = CGRect(x: -1280, y: 100, width: 1280, height: 800)
    let main = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    func matches(pid: Int, layer: Int, rect: CGRect) -> Bool {
        let window: [String: Any] = [kCGWindowOwnerPID as String: pid,
                                     kCGWindowLayer as String: layer,
                                     kCGWindowBounds as String: rect.dictionaryRepresentation]
        return FullscreenDetector.isFullscreen(frontPID: 7, windows: [[:], window], screenFrames: [main, left])
    }
    expect(matches(pid: 7, layer: 0, rect: left), "front app covers the second screen")
    expect(!matches(pid: 8, layer: 0, rect: left), "background windows cannot hide effects")
    expect(!matches(pid: 7, layer: 2, rect: main), "floating windows cannot hide effects")
    expect(!matches(pid: 7, layer: 0, rect: left.offsetBy(dx: 1280, dy: 0)), "size alone is insufficient")
}

func testParticleGeometry() {
    let ps = ParticleSystem()
    var settings = FXSettings()
    let geometry = ParticleGeometry(particles: ps, settings: settings)
    geometry.setViewportHeight(800)
    let ring = RingParticle(radius: 40, rotation: 0.27, angularBlend: 0.8, angularVelocity: 0.2)
    ps.bursts = [ClickBurst(slot: .alternate(1), position: SIMD2(240, 250), ageMs: 40,
                            diskRotation: 0.2, rings: [ring])]
    for i in 0...5 {
        ps.addTrailPoint(at: SIMD2(Float(10 + i * 55), 50), source: .system, slot: .primary,
                         now: 10 + Double(i) * 0.01)
    }
    // Motion spawns random shards. Replace them with a fixed snapshot.
    ps.shards = [ShardParticle(slot: .primary, position: SIMD2(47, 32), velocity: .zero,
                               ageMs: 40, lifetimeMs: 300, size: 9, textureFrame: 0)]
    var disks: [TexturedVertex] = [], rings: [RingVertex] = []
    var triangles: [TexturedVertex] = [], trails: [TexturedVertex] = []
    func build() {
        geometry.build(at: 10.06, disks: &disks, rings: &rings, triangles: &triangles, trails: &trails)
    }
    build()
    expect(disks.count == 6 && triangles.count == 6, "disk and shard each produce one quad")
    expect(!rings.isEmpty && !trails.isEmpty, "ring and trail batches both present")
    let disk = disks.first, trail = trails.first
    settings.pointerColors[1] = ThemeColor(0x23AB59)
    geometry.apply(settings)
    build()
    expect(disks.count == 6 && disks.first?.a == disk?.a, "palette update preserves geometry")
    expect(disks.first?.c != disk?.c, "alternate disk uses updated color")
    expect(trails.first?.c == trail?.c, "primary trail keeps its own color")

    // Bypass the input distance filter to exercise degenerate cap geometry.
    let start = TrailPoint(position: SIMD2(10, 50), time: 10.04)
    let end = TrailPoint(position: SIMD2(65, 50), time: 10.05)
    for points in [[start, start, end], [start, end, end]] {
        ps.trails[.system]?.points = points
        build()
        expect(trails.count == 9, "keep one valid segment and its nondegenerate cap")
        expect(trails.allSatisfy { $0.a.x.isFinite && $0.a.y.isFinite }, "trail cap positions stay finite")
    }

    ps.clear()
    build()
    expect(disks.isEmpty && rings.isEmpty && triangles.isEmpty && trails.isEmpty,
           "reused batches drop expired vertices")
}
