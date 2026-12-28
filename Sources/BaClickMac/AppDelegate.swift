import AppKit
import Metal

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Single source of truth for settings (management panel + renderer).
    let store = SettingsStore()
    /// GitHub update check + self-update (wired into the panel).
    let updateManager = UpdateManager()
    /// Battery saver: tracks AC/battery so effects can pause on battery.
    private let powerMonitor = PowerMonitor()
    /// Last known AC-power state (updated by `powerMonitor`).
    private var onACPower = PowerMonitor.isOnACPower
    private var mouseMonitor: MouseMonitor?
    private var pointerColors = PointerColors()
    private var statusTimer: Timer?
    private var clickLoopTimer: Timer?
    /// Prevents App Nap from throttling the render timer while we are a
    /// non-activating background overlay.
    private var activityToken: NSObjectProtocol?
    private var settingsPanel: SettingsPanelController?
    private var statusMenu: StatusMenuController?
    private var displayObserver: DisplayObserver?
    private var loop: RenderLoop?

    func applicationWillTerminate(_ notification: Notification) {
        store.flushPendingChanges()
        displayObserver = nil
        mouseMonitor = nil
        loop?.stop()
        loop = nil
        statusTimer?.invalidate()
        clickLoopTimer?.invalidate()
        if let activityToken { ProcessInfo.processInfo.endActivity(activityToken) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        L10n.language = L10n.Language(rawValue: store.model.language) ?? .system

        guard let device = MTLCreateSystemDefaultDevice() else {
            bail("Metal is not supported on this Mac")
        }

        let displays = OverlayManager(device: device, settings: store.model)
        loop = RenderLoop(displays: displays, settings: store.model, onACPower: onACPower)
        let panel = SettingsPanelController(store: store, updateManager: updateManager)
        settingsPanel = panel
        statusMenu = StatusMenuController(store: store, settingsPanel: panel)
        displayObserver = DisplayObserver(displays: displays) { [weak self] in
            self?.loop?.recover()
            self?.settingsPanel?.fitToScreen()
        }
        store.onChange = { [weak self] in self?.applyCurrentSettings() }
        // Battery saver: re-evaluate effects whenever AC/battery state changes.
        powerMonitor.onPowerStateChanged = { [weak self] in
            guard let self else { return }
            self.onACPower = PowerMonitor.isOnACPower
            self.applyCurrentSettings()
        }
        powerMonitor.start()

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

        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.loop?.housekeeping()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.statusTimer = timer
        startMouseMonitor()
    }

    private func applyCurrentSettings() {
        loop?.apply(store.model, onACPower: onACPower)
    }

    private func startMouseMonitor() {
        store.pointerApps.onTermination = { [weak self] pid in self?.pointerColors.remove(pid: pid) }
        let monitor = MouseMonitor()
        monitor.start { [weak self] input in
            guard let self, let loop = self.loop, loop.acceptsInput else { return }
            let app = self.store.pointerApps.identify(input.source)
            guard let effect = input.effect(for: self.store.model) else { return }
            // Assign before coalescing. Dictionary iteration has no arrival order.
            let (source, assigned) = self.pointerColors.route(input.source, app: app, settings: self.store.model)
            let slot = input.inColorPanel ? self.settingsPanel?.previewSlot ?? assigned : assigned
            switch effect {
            case .click:
                // Keep color previews out of the user's click statistics.
                if input.origin == .global { self.store.registerClick() }
                loop.addClick(at: input.point, slot: slot)
            case .trail:
                loop.move(source, to: input.point, slot: slot)
            }
        }
        mouseMonitor = monitor

        // BA_CLICK_LOOP=1 auto-spawns a click at screen center every 0.9s so
        // the click animation (disk -> arcs -> shrink) can be inspected in
        // isolation without the cursor trail.
        if getenv("BA_CLICK_LOOP") != nil {
            let timer = Timer(timeInterval: 0.9, repeats: true) { [weak self] _ in
                guard let self, let loop = self.loop, loop.acceptsInput else { return }
                guard let screenFrame = NSScreen.main?.frame ?? NSScreen.screens.first?.frame else { return }
                self.store.registerClick()
                loop.addClick(at: NSPoint(x: screenFrame.midX, y: screenFrame.midY))
            }
            RunLoop.main.add(timer, forMode: .common)
            clickLoopTimer = timer
        }
    }
}
