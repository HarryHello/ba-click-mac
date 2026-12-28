import AppKit
import MetalKit
import QuartzCore
import CoreGraphics
import simd

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    /// One transparent overlay per attached display: window + renderer + the
    /// display frame its coordinates are local to. macOS does not reliably
    /// show one giant transparent window across every screen/Space
    /// configuration, so each display carries its own.
    private final class Overlay {
        let window: NSWindow
        let view: TransparentMTKView
        let renderer: Renderer
        let screenFrame: NSRect
        let displayID: NSNumber?
        let backingScale: CGFloat

        init(window: NSWindow, view: TransparentMTKView, renderer: Renderer, screen: NSScreen) {
            self.window = window
            self.view = view
            self.renderer = renderer
            screenFrame = screen.frame
            displayID = screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber
            backingScale = screen.backingScaleFactor
        }
    }

    private var overlays: [Overlay] = []
    private var mouseMonitor: MouseMonitor?
    private var pointerColors = PointerColors()
    private var pendingMoves: [PointerSource: (point: NSPoint, slot: PointerSlot)] = [:]
    private var statusLabel: NSTextField?
    private var statusTimer: Timer?
    private var spaceObserver: NSObjectProtocol?
    private var clickLoopTimer: Timer?
    /// Menu bar (status) item so the overlay can be quit without the Dock.
    private var statusItem: NSStatusItem?
    /// Quick enable/disable item in the status menu; its label flips with
    /// the master switch.
    private var effectsMenuItem: NSMenuItem?
    private var openMenuItem: NSMenuItem?
    private var quitMenuItem: NSMenuItem?
    /// Manual render loop driver: a vsync-synced CADisplayLink. We call
    /// MTKView.draw() ourselves so rendering never depends on the MTKView's
    /// own (fragile) display-link lifecycle.
    private var renderDisplayLink: CADisplayLink?
    /// Prevents App Nap from throttling the render timer while we are a
    /// non-activating background overlay.
    private var activityToken: NSObjectProtocol?
    /// Set when we intentionally hid+paused the overlay for a fullscreen app,
    /// so recover()/checkStall() don't fight the hidden state.
    private var fullscreenHidden = false

    /// Single source of truth for settings (management panel + renderer).
    let store = SettingsStore()
    /// GitHub update check + self-update (wired into the panel).
    let updateManager = UpdateManager()
    /// Battery saver: tracks AC/battery so effects can pause on battery.
    private let powerMonitor = PowerMonitor()
    /// Last known AC-power state (updated by `powerMonitor`).
    private var onACPower = PowerMonitor.isOnACPower
    /// True while the overlay windows live in the force-topmost SkyLight
    /// space; toggling OFF rebuilds them to return to normal Spaces.
    private var topmostDelegated = false
    /// Adaptive draw pacing: under GPU contention (other apps squeezing the
    /// GPU) ticks slow down and the trail head would lag the cursor — this
    /// skips every second DRAW while sampling stays full-rate.
    private var drawPacer = DrawPacer()
    /// Last renderTick timestamp — the stall watchdog judges by this, NOT by
    /// lastDrawTime: skipped draws are intentional, a silent tick loop is not.
    private var lastRenderTickTime: TimeInterval = 0
    // Diagnostic HUD counters (BA_SHOW_HUD=1): cumulative, rates derived per
    // housekeeping update.
    private var hudTicks = 0
    private var hudDraws = 0
    private var hudPacerSkips = 0
    private var hudInFlightSkips = 0
    private var hudEmptySkips = 0
    private var lastHUDUpdate: TimeInterval = 0
    private struct HUDCounters {
        var ticks = 0
        var draws = 0
        var pacerSkips = 0
        var inFlightSkips = 0
        var emptySkips = 0
    }
    private var lastHUDCounters = HUDCounters()
    private var lastOverlayDrawTime: TimeInterval = 0
    /// Bloom-resolution degradation: when the VISIBLE frame goes stale (EMA of
    /// time-since-last-draw sustained over 100ms, or the pacer degraded) the
    /// bloom/scene textures drop from 0.5x to 0.25x native — glow only. The
    /// core particles are always drawn at full drawable resolution, so the
    /// trail/click content itself never pixelates.
    private var drawStalenessEMA: Double = 0
    private var settingsPanel: SettingsPanelController?
    /// Current render timer interval; follows the effect refresh rate.
    private var currentRenderInterval: TimeInterval = 1.0 / 60.0

    private static let housekeepingInterval: TimeInterval = 0.5
    private static let stallThreshold: TimeInterval = 0.5

    func applicationWillTerminate(_ notification: Notification) {
        store.flushPendingChanges()
        stopRenderTimer()
        statusTimer?.invalidate()
        clickLoopTimer?.invalidate()
        if let activityToken { ProcessInfo.processInfo.endActivity(activityToken) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        L10n.language = L10n.Language(rawValue: store.model.language) ?? .system
        setupStatusItem()

        guard !NSScreen.screens.isEmpty || NSScreen.main != nil else {
            bail("No screen available")
        }

        guard let device = MTLCreateSystemDefaultDevice() else {
            bail("Metal is not supported on this Mac")
        }

        overlays = makeOverlays(device: device)
        guard let primaryOverlay = overlays.first else {
            bail("Failed to initialize overlay windows")
        }
        overlays.forEach { $0.window.orderFrontRegardless() }

        self.reapplyTransparency()

        // Management panel + live settings wiring: every panel change applies
        // to the renderer immediately and (if the render timer is running)
        // restarts it at the new refresh rate.
        settingsPanel = SettingsPanelController(store: store, updateManager: updateManager)
        currentRenderInterval = 1.0 / Double(max(1, store.model.refreshRate))
        store.onChange = { [weak self] in
            guard let self else { return }
            self.applyCurrentSettings()
        }

        // Battery saver: re-evaluate effects whenever AC/battery state changes.
        powerMonitor.onPowerStateChanged = { [weak self] in
            guard let self else { return }
            self.onACPower = PowerMonitor.isOnACPower
            self.applyCurrentSettings()
        }
        powerMonitor.start()
        applyTopmostState()

        // Auto update check shortly after launch (opt-out; throttled + silent).
        if store.model.autoUpdateCheck {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                self?.updateManager.autoCheckIfDue()
            }
        }

        // This overlay usually runs in the background, so App Nap could throttle
        // its timers/rendering randomly. Assert an activity so clicks are
        // always processed and frames always drawn.
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated],
            reason: "ba-click overlay: keep rendering and mouse handling live"
        )

        startRenderTimer()

        // Some macOS Spaces switches demote or hide the overlay window even
        // though it joins all spaces; re-assert ordering + transparency after
        // every active-space / screen change so the effect doesn't vanish.
        let recover: (Notification) -> Void = { [weak self] _ in
            guard let self else { return }
            DispatchQueue.main.async {
                // Display layout may have changed: realign one overlay with
                // every attached display.
                self.updateOverlayGeometry()
                self.settingsPanel?.fitToScreen()
                self.updateFullscreenState()
                guard !self.fullscreenHidden else { return }
                self.startRenderTimer()
                self.reapplyTransparency()
                self.overlays.forEach { $0.window.orderFrontRegardless() }
            }
        }
        self.spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main,
            using: recover
        )
        // Resolution/configuration changes and windows moving between
        // screens also re-attach the layer and can stall the overlay.
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main,
            using: recover
        )
        _ = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeScreenNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let changed = note.object as? NSWindow,
                  self?.overlays.contains(where: { $0.window === changed }) == true else { return }
            recover(note)
        }
        // Every time another app becomes frontmost (including entering
        // fullscreen), re-assert the overlay above it. Fullscreen apps take
        // over a Space; the .fullScreenAuxiliary overlay needs to re-order
        // onto that Space or it stays hidden behind the fullscreen content.
        _ = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main,
            using: recover
        )

        // Debug HUD: hidden by default; enable with BA_SHOW_HUD=1. The 0.5s
        // housekeeping timer always runs (fullscreen state + stall watchdog);
        // it only touches the label when the HUD is actually shown.
        if getenv("BA_SHOW_HUD") != nil {
            let label = NSTextField(labelWithString: "ba-click status")
            label.frame = NSRect(x: 20, y: primaryOverlay.screenFrame.height - 50, width: 800, height: 26)
            label.isBezeled = false
            label.drawsBackground = false
            label.textColor = .white
            label.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .medium)
            primaryOverlay.view.addSubview(label)
            self.statusLabel = label
        }
        let timer = Timer(timeInterval: Self.housekeepingInterval, repeats: true) { [weak self] _ in
            self?.updateStatus()
            self?.updateFullscreenState()
            self?.reassertTopmostIfNeeded()
            self?.checkStall()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.statusTimer = timer
        updateStatus()

        store.pointerApps.onTermination = { [weak self] pid in self?.pointerColors.remove(pid: pid) }
        let monitor = MouseMonitor()
        monitor.start { [weak self] input in
            guard let self, self.effectsAllowed, !self.fullscreenHidden else { return }
            let app = self.store.pointerApps.identify(input.source)
            guard let effect = input.effect(for: self.store.model) else { return }
            // Assign before coalescing. Dictionary iteration has no arrival order.
            let (source, assigned) = self.pointerColors.route(input.source, app: app, settings: self.store.model)
            let slot = input.inColorPanel ? self.settingsPanel?.previewSlot ?? assigned : assigned
            switch effect {
            case .click:
                // Keep color previews out of the user's click statistics.
                self.addClick(at: input.point, slot: slot, count: input.origin == .global)
            case .trail:
                // Coalesce high-rate motion per source, never across cursors.
                self.pendingMoves[source] = (input.point, slot)
            }
            self.startRenderTimer()
        }
        mouseMonitor = monitor

        // BA_CLICK_LOOP=1 auto-spawns a click at screen center every 0.9s so
        // the click animation (disk -> arcs -> shrink) can be inspected in
        // isolation without the cursor trail.
        if getenv("BA_CLICK_LOOP") != nil {
            let loop = Timer(timeInterval: 0.9, repeats: true) { [weak self] _ in
                guard let self, self.effectsAllowed, !self.fullscreenHidden else { return }
                guard let screenFrame = NSScreen.main?.frame ?? NSScreen.screens.first?.frame else { return }
                self.startRenderTimer()
                self.addClick(at: NSPoint(x: screenFrame.midX, y: screenFrame.midY))
            }
            RunLoop.main.add(loop, forMode: .common)
            clickLoopTimer = loop
        }
    }

    private func makeOverlays(device: MTLDevice) -> [Overlay] {
        let screens = NSScreen.screens.isEmpty ? [NSScreen.main].compactMap { $0 } : NSScreen.screens
        return screens.compactMap { screen in
            makeOverlay(device: device, screen: screen)
        }
    }

    private func makeOverlay(device: MTLDevice, screen: NSScreen) -> Overlay? {
        let frame = screen.frame
        let panel = NSPanel(
            // When a specific NSScreen is supplied, AppKit treats contentRect
            // as screen-local. Passing the global screen frame would apply the
            // screen origin twice for displays left/below the main screen.
            contentRect: NSRect(origin: .zero, size: frame.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        panel.setFrame(frame, display: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        // fullScreenAuxiliary: macOS carries the panel INTO the fullscreen
        // app's Space automatically — no detection/switch needed.
        // .stationary and .ignoresCycle keep the normal-desktop behavior
        // as close to the original overlay as possible.
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false

        let view = TransparentMTKView(frame: NSRect(origin: .zero, size: frame.size), device: device)
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.layer?.isOpaque = false
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.framebufferOnly = true
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 60
        // Manual render loop: pause the MTKView's internal display link and
        // drive draw() ourselves (see startRenderTimer). The MTKView link
        // stalls randomly after Space/fullscreen transitions; a self-driven
        // loop keeps rendering deterministic.
        view.isPaused = true
        view.enableSetNeedsDisplay = false

        guard let renderer = Renderer(view: view, settings: store.model) else { return nil }
        panel.contentView = view
        return Overlay(window: panel, view: view, renderer: renderer, screen: screen)
    }

    private func applySettingsToRenderers() {
        overlays.forEach { $0.renderer.applySettings(store.model) }
    }

    /// Feed a click (global point) to the overlay that owns that display.
    private func addClick(at globalPoint: NSPoint, slot: PointerSlot = .primary, count: Bool = true) {
        if count { store.registerClick() }
        guard let routed = overlay(containing: globalPoint) else { return }
        routed.overlay.renderer.particleSystem.addClick(at: routed.localPoint, slot: slot)
    }

    /// Route a global point to the overlay whose display contains it (the
    /// nearest display when the point falls into a gap between frames).
    private func overlay(containing point: NSPoint) -> (overlay: Overlay, localPoint: SIMD2<Float>)? {
        let frames = overlays.map(\.screenFrame)
        guard let index = ScreenGeometry.frameIndex(for: point, in: frames) else { return nil }
        let overlay = overlays[index]
        return (overlay, ScreenGeometry.shared.convert(point, in: overlay.screenFrame))
    }

    /// Re-assert the CAMetalLayer transparency. The layer can reset its
    /// opaque/background state when the view is re-attached (after a Spaces
    /// switch or when moved between primary window and fullscreen panel),
    /// which otherwise makes the overlay disappear.
    private func reapplyTransparency() {
        DispatchQueue.main.async {
            for overlay in self.overlays {
                overlay.view.wantsLayer = true
                overlay.view.layer?.isOpaque = false
                overlay.view.layer?.backgroundColor = NSColor.clear.cgColor
            }
        }
    }

    /// Build replacements before retiring the old windows and their display link.
    private func rebuildOverlays(device: MTLDevice) {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        let next = screens.compactMap { makeOverlay(device: device, screen: $0) }
        guard next.count == screens.count, let primary = next.first else {
            next.forEach { $0.window.close() }
            return
        }
        let old = overlays
        stopRenderTimer()
        overlays = next
        topmostDelegated = false
        if let label = statusLabel {
            label.removeFromSuperview()
            label.frame.origin.y = primary.screenFrame.height - 50
            primary.view.addSubview(label)
        }
        old.forEach { $0.window.close() }
        applyTopmostState()
        if !fullscreenHidden {
            overlays.forEach { $0.window.orderFrontRegardless() }
            startRenderTimer()
        }
    }

    private func updateOverlayGeometry() {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        let changed = screens.count != overlays.count || zip(screens, overlays).contains { screen, overlay in
            screen.frame != overlay.screenFrame || screen.backingScaleFactor != overlay.backingScale ||
                (screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber) != overlay.displayID
        }
        if changed, let device = overlays.first?.view.device ?? MTLCreateSystemDefaultDevice() {
            rebuildOverlays(device: device)
        }
    }

    /// Force-topmost must survive sleep and WindowServer state resets: the
    /// SkyLight space assignment is session-scoped and gets dropped when the
    /// system sleeps, silently returning the overlays to their normal
    /// (floating) level while our "delegated" flag stays true. Every
    /// housekeeping tick, verify each overlay's reported CGWindowLayer and
    /// re-delegate into the high-level space when it fell back below the
    /// screen-lock level (300).
    private func reassertTopmostIfNeeded() {
        guard store.model.forceTopmost, topmostDelegated, !fullscreenHidden,
              SkyLightSpace.shared.available else { return }
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly], kCGNullWindowID
        ) as? [[String: Any]] else { return }
        let layers = Dictionary(uniqueKeysWithValues: list.compactMap { info -> (Int, Int)? in
            guard let n = info[kCGWindowNumber as String] as? Int,
                  let l = info[kCGWindowLayer as String] as? Int else { return nil }
            return (n, l)
        })
        let stale = overlays.contains { overlay in
            layers[overlay.window.windowNumber].map { $0 < 300 } ?? true
        }
        if stale {
            overlays.forEach { SkyLightSpace.shared.delegateWindow($0.window) }
        }
    }

    /// Watchdog: draws are non-blocking and skipped intentionally (pacer,
    /// in-flight, empty display), so a stale lastDrawTime is NOT a stall —
    /// treating it as one used to force a full-pipeline redraw of EVERY
    /// display every 0.5s (including empty ones), which was itself a major
    /// freeze source under GPU contention. The only real stall is the tick
    /// loop going silent (dead display link), detected via renderTick's
    /// timestamp.
    private func checkStall() {
        guard !overlays.isEmpty else { return }
        if fullscreenHidden { return }
        guard renderDisplayLink != nil else { return }
        let now = CACurrentMediaTime()
        guard now - lastRenderTickTime > Self.stallThreshold else { return }
        stopRenderTimer()
        startRenderTimer()
        renderTick()
        overlays.forEach { $0.window.orderFrontRegardless() }
        reapplyTransparency()
    }

    /// Effects availability: the master switch AND, when the battery-saver
    /// toggle is on, AC power (desktops without a battery always count as AC).
    private var effectsAllowed: Bool {
        store.model.enabled && (!store.model.powerConnectedOnly || onACPower)
    }

    /// Apply the current settings and refresh the render loop. Called on any
    /// settings change and on power-state changes (battery saver).
    private func applyCurrentSettings() {
        applySettingsToRenderers()
        syncRenderTimer()
        applyTopmostState()
        if fullscreenHidden && store.model.showInFullscreen { updateFullscreenState() }
        if !effectsAllowed {
            pendingMoves.removeAll()
            overlays.forEach { $0.renderer.particleSystem.clear() }
            if overlays.contains(where: { $0.renderer.frame.needsTick }) { startRenderTimer() }
        }
    }

    /// Force-topmost: delegate the overlay windows into the high-level
    /// SkyLight space (above menus/Dock/launchers/lock screen). Turning it
    /// OFF cannot un-delegate, so the overlays are rebuilt fresh — same path
    /// as display changes, visible for a fraction of a second.
    private func applyTopmostState() {
        if store.model.forceTopmost {
            guard SkyLightSpace.shared.available else { return }
            if !topmostDelegated {
                overlays.forEach { SkyLightSpace.shared.delegateWindow($0.window) }
                topmostDelegated = true
            }
        } else if topmostDelegated {
            if let device = overlays.first?.view.device ?? MTLCreateSystemDefaultDevice() {
                rebuildOverlays(device: device)
            }
        }
    }

    /// Start the manual render loop at the configured refresh rate
    /// (idempotent). Uses a vsync-synced CADisplayLink (smooth, no
    /// frame-phase jitter). The MTKView keeps its own display link paused;
    /// we call draw() ourselves so rendering never depends on the MTKView's
    /// fragile display-link lifecycle.
    ///
    /// Power saving: the loop stops itself as soon as nothing is on screen
    /// (idle -> zero GPU work). Clicks / mouse moves / the click-loop wake it
    /// up again.
    private func startRenderTimer() {
        guard !fullscreenHidden, renderDisplayLink == nil, let overlayView = overlays.first?.view else { return }
        lastRenderTickTime = CACurrentMediaTime()
        lastOverlayDrawTime = 0
        overlays.forEach { $0.view.isPaused = true }
        let link = overlayView.displayLink(target: self, selector: #selector(renderTick))
        link.preferredFrameRateRange = frameRateRange(for: store.model.refreshRate)
        link.add(to: .main, forMode: .common)
        renderDisplayLink = link
    }

    private func stopRenderTimer() {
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
        lastRenderTickTime = now
        hudTicks += 1

        // Visible-frame staleness as of tick start (before this tick's draws
        // refresh it): the pressure signal for render-scale degradation.
        if effectsAllowed, lastOverlayDrawTime > 0 {
            let staleness = max(0, min(now - lastOverlayDrawTime, 0.5))
            drawStalenessEMA = drawStalenessEMA * 0.9 + staleness * 0.1
        }

        let drawNow = drawPacer.shouldDraw(at: now, budget: currentRenderInterval)
        for (source, move) in pendingMoves {
            if let routed = overlay(containing: move.point) {
                routed.overlay.renderer.particleSystem.addTrailPoint(
                    at: routed.localPoint, source: source, slot: move.slot, now: now
                )
            }
        }
        pendingMoves.removeAll(keepingCapacity: true)
        if !drawNow { hudPacerSkips += 1 }
        for overlay in overlays {
            let renderer = overlay.renderer
            let active = renderer.particleSystem.hasActiveParticles()
            switch renderer.frame.action(active: active, paced: drawNow) {
            case .idle:
                hudEmptySkips += 1
            case .wait:
                if renderer.frame.inFlight { hudInFlightSkips += 1 }
            case .draw, .clear:
                overlay.view.draw()
                if renderer.frame.inFlight {
                    lastOverlayDrawTime = now
                    hudDraws += 1
                }
            }
        }

        // Render-scale pressure: sustained visible staleness (>100ms EMA) or
        // a degraded pacer. Only the GLOW degrades — the bloom/scene
        // textures drop from 0.5x to 0.25x native (a pure blur either way)
        // while the core particles stay at full drawable resolution, so
        // there is no pixelation on the trail/click content itself.
        let underPressure = drawPacer.degraded || drawStalenessEMA > 0.1
        let targetBloomRes: CGFloat = underPressure ? 0.25 : 0.5
        for overlay in overlays where overlay.renderer.bloomResolutionScale != targetBloomRes {
            overlay.renderer.bloomResolutionScale = targetBloomRes
            overlay.renderer.refreshBloomResolution()
        }
        // Nothing left on any screen -> stop until the next interaction.
        if !overlays.contains(where: { $0.renderer.frame.needsTick || $0.renderer.particleSystem.hasActiveParticles() }) {
            stopRenderTimer()
        }
    }

    /// Update the driver if the effect refresh rate changed while it is
    /// running (idle-stopped drivers pick up the new rate on their next wake).
    private func syncRenderTimer() {
        let interval = 1.0 / Double(max(1, store.model.refreshRate))
        if abs(interval - currentRenderInterval) > 0.0001 {
            currentRenderInterval = interval
            drawPacer.reset(budget: interval)
            renderDisplayLink?.preferredFrameRateRange = frameRateRange(for: store.model.refreshRate)
        }
    }

    /// Fullscreen handling for the persistent per-screen NSPanels:
    ///  - showInFullscreen=true (default): each panel is already a
    ///    fullScreenAuxiliary member of every Space, so macOS carries it into
    ///    the fullscreen app's Space automatically — nothing to do here.
    ///  - showInFullscreen=false: when a fullscreen app is active, hide + stop
    ///    rendering so no GPU work happens behind it; resume on desktop.
    private func updateFullscreenState() {
        let fullscreen = !store.model.showInFullscreen && isFullscreenAppActive()
        guard fullscreen != fullscreenHidden else { return }
        fullscreenHidden = fullscreen
        if fullscreen {
            stopRenderTimer()
            pendingMoves.removeAll()
            overlays.forEach { $0.renderer.particleSystem.clear() }
            // alphaValue as well as orderOut: in force-topmost mode the
            // windows live in a SkyLight space that may ignore ordering.
            overlays.forEach { $0.window.alphaValue = 0 }
            overlays.forEach { $0.window.orderOut(nil) }
        } else {
            startRenderTimer()
            overlays.forEach {
                $0.window.alphaValue = 1
                if !store.model.forceTopmost { $0.window.level = .floating }
                $0.window.orderFrontRegardless()
            }
            reapplyTransparency()
        }
    }

    /// Best-effort detection of whether the frontmost app has a fullscreen
    /// window covering any attached display (layer 0, on-screen, screen-sized
    /// bounds). Bounds/layer need no screen-recording permission (only names
    /// do).
    private func isFullscreenAppActive() -> Bool {
        // CGWindow bounds use a top-left origin, unlike NSScreen.frame.
        let screenFrames = NSScreen.screens.compactMap { screen -> CGRect? in
            guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber else { return nil }
            return CGDisplayBounds(id.uint32Value)
        }
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly], kCGNullWindowID
        ) as? [[String: Any]] else { return false }
        let frontPID = Int(
            NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1
        )
        for info in list {
            guard let pid = info[kCGWindowOwnerPID as String] as? Int,
                  pid == frontPID else { continue }
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0 else { continue }
            guard let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { continue }
            if screenFrames.contains(where: { ScreenGeometry.isFullscreen(rect, on: $0) }) { return true }
        }
        return false
    }

    private func updateStatus() {
        guard let label = statusLabel else { return }
        let now = CACurrentMediaTime()
        let elapsed = max(0.001, now - lastHUDUpdate)
        let prev = lastHUDCounters
        func rate(_ current: Int, _ previous: Int) -> Int {
            max(0, Int(Double(current - previous) / elapsed))
        }
        defer {
            lastHUDUpdate = now
            lastHUDCounters = HUDCounters(
                ticks: hudTicks, draws: hudDraws, pacerSkips: hudPacerSkips,
                inFlightSkips: hudInFlightSkips, emptySkips: hudEmptySkips
            )
        }

        // Visible-frame staleness: time since the last real draw. This is the
        // metric that reflects perceived trail lag (sampling is always fresh;
        // the SCREEN is only as old as the last draw).
        var drawAgeText = "n/a"
        if lastOverlayDrawTime > 0 {
            drawAgeText = String(format: "%.0f", (now - lastOverlayDrawTime) * 1000)
        }
        let bloomState = overlays.first?.renderer.bloomEnabled == true ? "ON" : "OFF"
        label.stringValue = String(
            format: "tick=%d/s draw=%d/s skip(pacer=%d inflight=%d empty=%d) deg=%d bloomRes=%.2f drawAge=%@ms | bloom=%@ trail=%d",
            rate(hudTicks, prev.ticks),
            rate(hudDraws, prev.draws),
            rate(hudPacerSkips, prev.pacerSkips),
            rate(hudInFlightSkips, prev.inFlightSkips),
            rate(hudEmptySkips, prev.emptySkips),
            drawPacer.degraded ? 1 : 0,
            overlays.first?.renderer.bloomResolutionScale ?? 0.5,
            drawAgeText,
            bloomState,
            overlays.reduce(0) { $0 + $1.renderer.particleSystem.trailPointCount }
        )
    }

    /// Menu bar (status) icon using the Blue Archive bar icon.
    /// Rendered at 22pt (chosen for clarity). The bar icon artwork was shrunk
    /// inside the SVG canvas so the glyph reads well at this size;
    /// 22px = 1x, 44px = 2x at 22pt.
    /// Clicking the icon shows a menu: open/close the management panel, quit.
    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let image = NSImage(size: NSSize(width: 22, height: 22))
            if let rep = loadIcon(name: "bar_icon_22")?.representations.first {
                rep.size = NSSize(width: 22, height: 22)
                image.addRepresentation(rep)
            }
            if let rep = loadIcon(name: "bar_icon_44")?.representations.first {
                rep.size = NSSize(width: 22, height: 22)
                image.addRepresentation(rep)
            }
            image.isTemplate = true
            button.image = image
        }
        let menu = NSMenu()
        // Quick toggle: flip the master switch without opening the panel.
        let effectsItem = NSMenuItem(
            title: store.model.enabled ? L10n.t("disableEffects") : L10n.t("enableEffects"),
            action: #selector(toggleEffectsEnabled(_:)),
            keyEquivalent: ""
        )
        effectsItem.target = self
        menu.addItem(effectsItem)
        effectsMenuItem = effectsItem
        menu.addItem(.separator())
        // Static "open" item: the panel is closed via its own traffic-light
        // button, so the menu item never toggles its label.
        let openItem = NSMenuItem(
            title: L10n.t("openPanel"),
            action: #selector(openPanel(_:)),
            keyEquivalent: "o"
        )
        openMenuItem = openItem
        openItem.target = self
        menu.addItem(openItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: L10n.t("quit"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitMenuItem = quitItem
        quitItem.target = NSApp
        menu.addItem(quitItem)
        // Refresh the toggle label every time the menu opens.
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    @objc private func toggleEffectsEnabled(_ sender: Any?) {
        store.binding(\.enabled).wrappedValue.toggle()
    }

    /// Keep the quick-toggle label in sync with the current state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        openMenuItem?.title = L10n.t("openPanel")
        quitMenuItem?.title = L10n.t("quit")
        effectsMenuItem?.title = store.model.enabled
            ? L10n.t("disableEffects")
            : L10n.t("enableEffects")
    }

    @objc private func openPanel(_ sender: Any?) {
        // Idempotent: opens the panel, or brings it forward if already open.
        settingsPanel?.show()
    }

    private func loadIcon(name: String) -> NSImage? {
        guard let url = findResourceURL(name: name, ext: "png") else { return nil }
        return NSImage(contentsOf: url)
    }
}
