import MetalKit
import QuartzCore

/// Owns the display link and samples each pointer independently of GPU pacing.
final class RenderLoop: NSObject {
    private let displays: OverlayManager
    private let hud = RenderDiagnostics()
    private var overlays: [OverlayManager.Overlay] { displays.overlays }
    private var settings: FXSettings
    private var onACPower: Bool
    private var pendingMoves: [PointerSource: (point: NSPoint, slot: PointerSlot)] = [:]
    private var renderDisplayLink: CADisplayLink?
    private var timing: RenderTiming

    init(displays: OverlayManager, settings: FXSettings, onACPower: Bool) {
        self.displays = displays
        self.settings = settings
        self.onACPower = onACPower
        timing = RenderTiming(rate: settings.refreshRate)
        super.init()
        // The display link belongs to the old view. Invalidate it before
        // closing that window, then bind to the new primary display.
        displays.onWillReplace = { [weak self] in self?.stop() }
        displays.onDidReplace = { [weak self] in self?.attach() }
        updateFullscreenState()
        attach()
    }

    private func attach() {
        if let primary = overlays.first { hud.attach(to: primary) }
        wake()
    }

    /// Effects availability: the master switch AND, when the battery-saver
    /// toggle is on, AC power (desktops without a battery always count as AC).
    private var effectsAllowed: Bool {
        settings.enabled && (!settings.powerConnectedOnly || onACPower)
    }

    var acceptsInput: Bool { effectsAllowed && !displays.fullscreenHidden }

    func addClick(at point: NSPoint, slot: PointerSlot = .primary) {
        guard let routed = displays.overlay(containing: point) else { return }
        routed.overlay.renderer.particleSystem.addClick(at: routed.localPoint, slot: slot)
        wake()
    }

    func move(_ source: PointerSource, to point: NSPoint, slot: PointerSlot) {
        pendingMoves[source] = (point, slot)
        wake()
    }

    func apply(_ settings: FXSettings, onACPower: Bool) {
        self.settings = settings
        self.onACPower = onACPower
        displays.apply(settings)
        if timing.setRate(settings.refreshRate) {
            renderDisplayLink?.preferredFrameRateRange = frameRateRange(for: settings.refreshRate)
        }
        if displays.fullscreenHidden && settings.showInFullscreen { updateFullscreenState() }
        if !effectsAllowed {
            clearParticles()
            if overlays.contains(where: { $0.renderer.frame.needsTick }) { wake() }
        }
    }

    private func clearParticles() {
        pendingMoves.removeAll()
        overlays.forEach { $0.renderer.particleSystem.clear() }
    }

    func recover() {
        displays.updateOverlayGeometry()
        updateFullscreenState()
        displays.restore()
        wake()
    }

    func housekeeping() {
        hud.update(overlays: overlays, degraded: timing.degraded, lastOverlayDrawTime: timing.lastDraw)
        updateFullscreenState()
        displays.reassertTopmostIfNeeded()
        checkStall()
    }

    private func updateFullscreenState() {
        let hide = !settings.showInFullscreen && FullscreenDetector.isFullscreenAppActive()
        guard hide != displays.fullscreenHidden else { return }
        if hide {
            stop()
            clearParticles()
        }
        displays.setHidden(hide)
        if !hide { wake() }
    }

    private func checkStall() {
        guard renderDisplayLink != nil, !displays.fullscreenHidden,
              timing.isStalled(at: CACurrentMediaTime()) else { return }
        stop()
        wake()
        renderTick()
        displays.restore()
    }

    /// Keep the view's own link paused across Spaces. A single manual
    /// display link drives all overlays until the last one clears.
    private func wake() {
        guard !displays.fullscreenHidden, renderDisplayLink == nil, let overlayView = overlays.first?.view else { return }
        timing.wake(at: CACurrentMediaTime())
        overlays.forEach { $0.view.isPaused = true }
        let link = overlayView.displayLink(target: self, selector: #selector(renderTick))
        link.preferredFrameRateRange = frameRateRange(for: settings.refreshRate)
        link.add(to: .main, forMode: .common)
        renderDisplayLink = link
    }

    func stop() {
        renderDisplayLink?.invalidate()
        renderDisplayLink = nil
    }

    private func frameRateRange(for rate: Int) -> CAFrameRateRange {
        CAFrameRateRange(minimum: 24, maximum: 240, preferred: Float(max(1, rate)))
    }

    /// Sample each moving source once per tick, even when drawing is paced.
    @objc private func renderTick() {
        guard !overlays.isEmpty else { return }
        let now = CACurrentMediaTime()
        hud.counters.ticks += 1
        let drawNow = timing.tick(at: now, effectsAllowed: effectsAllowed)
        for (source, move) in pendingMoves {
            if let routed = displays.overlay(containing: move.point) {
                routed.overlay.renderer.particleSystem.addTrailPoint(
                    at: routed.localPoint, source: source, slot: move.slot, now: now
                )
            }
        }
        pendingMoves.removeAll(keepingCapacity: true)
        if !drawNow { hud.counters.pacerSkips += 1 }
        for overlay in overlays {
            let renderer = overlay.renderer
            let active = renderer.particleSystem.hasActiveParticles()
            switch renderer.frame.action(active: active, paced: drawNow) {
            case .idle:
                hud.counters.emptySkips += 1
            case .wait:
                if renderer.frame.inFlight { hud.counters.inFlightSkips += 1 }
            case .draw, .clear:
                overlay.view.draw()
                if renderer.frame.inFlight {
                    timing.didDraw(at: now)
                    hud.counters.draws += 1
                }
            }
        }

        for overlay in overlays { overlay.renderer.setBloomResolution(timing.bloomScale) }
        // Nothing left on any screen -> stop until the next interaction.
        if !overlays.contains(where: { $0.renderer.frame.needsTick || $0.renderer.particleSystem.hasActiveParticles() }) {
            stop()
        }
    }
}
