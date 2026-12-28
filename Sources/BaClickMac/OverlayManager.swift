import MetalKit

final class OverlayManager {
    /// One transparent overlay per attached display: window + renderer + the
    /// display frame its coordinates are local to. macOS does not reliably
    /// show one giant transparent window across every screen/Space
    /// configuration, so each display carries its own.
    final class Overlay {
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

    private let device: MTLDevice
    private var settings: FXSettings
    private var frames: [NSRect] = []
    private(set) var overlays: [Overlay] = [] {
        didSet { frames = overlays.map(\.screenFrame) }
    }
    private(set) var fullscreenHidden = false
    private var topmostDelegated = false
    var onWillReplace: (() -> Void)?
    var onDidReplace: (() -> Void)?

    init(device: MTLDevice, settings: FXSettings) {
        self.device = device
        self.settings = settings
        let screens = NSScreen.screens.isEmpty ? [NSScreen.main].compactMap { $0 } : NSScreen.screens
        install(screens)
        guard !overlays.isEmpty else { bail("Failed to initialize overlay windows") }
    }

    func apply(_ settings: FXSettings) {
        self.settings = settings
        overlays.forEach { $0.renderer.applySettings(settings) }
        applyTopmostState()
    }

    func restore() {
        guard !fullscreenHidden else { return }
        overlays.forEach { $0.window.orderFrontRegardless() }
        reapplyTransparency()
    }

    func setHidden(_ hidden: Bool) {
        fullscreenHidden = hidden
        if hidden {
            // alphaValue as well as orderOut: in force-topmost mode the
            // windows live in a SkyLight space that may ignore ordering.
            overlays.forEach { $0.window.alphaValue = 0 }
            overlays.forEach { $0.window.orderOut(nil) }
        } else {
            overlays.forEach {
                $0.window.alphaValue = 1
                if !settings.forceTopmost { $0.window.level = .floating }
            }
            restore()
        }
    }

    /// Route a global point to the overlay whose display contains it (the
    /// nearest display when the point falls into a gap between frames).
    func overlay(containing point: NSPoint) -> (overlay: Overlay, localPoint: SIMD2<Float>)? {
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

    func updateOverlayGeometry() {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        let changed = screens.count != overlays.count || zip(screens, overlays).contains { screen, overlay in
            screen.frame != overlay.screenFrame || screen.backingScaleFactor != overlay.backingScale ||
                (screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber) != overlay.displayID
        }
        if changed { install(screens) }
    }

    /// Build replacements before retiring the old windows and their display link.
    private func install(_ screens: [NSScreen]) {
        guard !screens.isEmpty else { return }
        let next = screens.compactMap { makeOverlay(screen: $0) }
        // On first launch use any working displays. On a rebuild keep the
        // complete previous set until all replacement windows are ready.
        guard overlays.isEmpty || next.count == screens.count else {
            next.forEach { $0.window.close() }
            return
        }
        let old = overlays
        onWillReplace?()
        overlays = next
        topmostDelegated = false
        old.forEach { $0.window.close() }
        applyTopmostState()
        if fullscreenHidden { setHidden(true) } else { restore() }
        onDidReplace?()
    }

    private func makeOverlay(screen: NSScreen) -> Overlay? {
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
        // let RenderLoop drive draw() directly. The MTKView link
        // stalls randomly after Space/fullscreen transitions; a self-driven
        // loop keeps rendering deterministic.
        view.isPaused = true
        view.enableSetNeedsDisplay = false

        guard let renderer = Renderer(view: view, settings: settings) else { return nil }
        panel.contentView = view
        return Overlay(window: panel, view: view, renderer: renderer, screen: screen)
    }

    /// Force-topmost: delegate the overlay windows into the high-level
    /// SkyLight space (above menus/Dock/launchers/lock screen). Turning it
    /// OFF cannot un-delegate, so the overlays are rebuilt fresh — same path
    /// as display changes, visible for a fraction of a second.
    private func applyTopmostState() {
        if settings.forceTopmost {
            guard SkyLightSpace.shared.available else { return }
            if !topmostDelegated {
                overlays.forEach { SkyLightSpace.shared.delegateWindow($0.window) }
                topmostDelegated = true
            }
        } else if topmostDelegated {
            install(NSScreen.screens)
        }
    }

    /// Force-topmost must survive sleep and WindowServer state resets: the
    /// SkyLight space assignment is session-scoped and gets dropped when the
    /// system sleeps, silently returning the overlays to their normal
    /// (floating) level while our "delegated" flag stays true. Every
    /// housekeeping tick, verify each overlay's reported CGWindowLayer and
    /// re-delegate into the high-level space when it fell back below the
    /// screen-lock level (300).
    func reassertTopmostIfNeeded() {
        guard settings.forceTopmost, topmostDelegated, !fullscreenHidden,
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
}
