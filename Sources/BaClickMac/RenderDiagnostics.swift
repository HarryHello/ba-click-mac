import AppKit
import QuartzCore

final class RenderDiagnostics {
    private var statusLabel: NSTextField?
    private var lastHUDUpdate: TimeInterval = 0
    struct Counters {
        var ticks = 0
        var draws = 0
        var pacerSkips = 0
        var inFlightSkips = 0
        var emptySkips = 0
    }
    private var lastHUDCounters = Counters()
    var counters = Counters()

    func attach(to primaryOverlay: OverlayManager.Overlay) {
        statusLabel?.removeFromSuperview()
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
    }

    func update(overlays: [OverlayManager.Overlay], degraded: Bool, lastOverlayDrawTime: TimeInterval) {
        guard let label = statusLabel else { return }
        let now = CACurrentMediaTime()
        let elapsed = max(0.001, now - lastHUDUpdate)
        let prev = lastHUDCounters
        func rate(_ current: Int, _ previous: Int) -> Int {
            max(0, Int(Double(current - previous) / elapsed))
        }
        defer {
            lastHUDUpdate = now
            lastHUDCounters = counters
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
            rate(counters.ticks, prev.ticks),
            rate(counters.draws, prev.draws),
            rate(counters.pacerSkips, prev.pacerSkips),
            rate(counters.inFlightSkips, prev.inFlightSkips),
            rate(counters.emptySkips, prev.emptySkips),
            degraded ? 1 : 0,
            overlays.first?.renderer.bloomResolutionScale ?? 0.5,
            drawAgeText,
            bloomState,
            overlays.reduce(0) { $0 + $1.renderer.particleSystem.trailPointCount }
        )
    }
}
