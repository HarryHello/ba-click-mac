import Foundation

/// Time-based decisions are independent of AppKit, display links and Metal.
struct RenderTiming {
    private var pacer = DrawPacer()
    private var budget: TimeInterval
    private var lastTick: TimeInterval = 0
    private(set) var lastDraw: TimeInterval = 0
    private var drawAgeEMA: TimeInterval = 0

    var degraded: Bool { pacer.degraded }
    // Only glow changes resolution. The particle pass stays at native resolution.
    var bloomScale: CGFloat { degraded || drawAgeEMA > 0.1 ? 0.25 : 0.5 }

    init(rate: Int) {
        budget = 1 / Double(max(1, rate))
    }

    mutating func setRate(_ rate: Int) -> Bool {
        let interval = 1 / Double(max(1, rate))
        guard abs(interval - budget) > 0.0001 else { return false }
        budget = interval
        pacer.reset(budget: interval)
        return true
    }

    mutating func wake(at now: TimeInterval) {
        lastTick = now
        lastDraw = 0
    }

    /// A quiet display link can stall. Intentional skips and busy GPUs can
    /// leave a frame visible for many ticks without requiring a restart.
    func isStalled(at now: TimeInterval) -> Bool { now - lastTick > 0.5 }

    mutating func tick(at now: TimeInterval, effectsAllowed: Bool) -> Bool {
        lastTick = now
        if effectsAllowed, lastDraw > 0 {
            let age = max(0, min(now - lastDraw, 0.5))
            drawAgeEMA = drawAgeEMA * 0.9 + age * 0.1
        }
        return pacer.shouldDraw(at: now, budget: budget)
    }

    mutating func didDraw(at now: TimeInterval) { lastDraw = now }
}
