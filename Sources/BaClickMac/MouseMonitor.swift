import AppKit

/// Quartz exposes the posting process and source state, not a unique cursor ID.
/// Inputs with the same pair intentionally share a trail.
struct PointerSource: Hashable {
    let pid: Int64
    let state: Int64

    static let unknown = PointerSource(pid: -1, state: -1)
    static let system = PointerSource(pid: 0, state: 1)

    /// BetterAndBetter reposts button presses under its own PID while the
    /// system sends motion and drags. Resolve only clicks, never the move stream.
    func clickSource(bundleID: (pid_t) -> String? = {
        NSRunningApplication(processIdentifier: $0)?.bundleIdentifier
    }) -> PointerSource {
        guard pid > 0, let process = pid_t(exactly: pid),
              bundleID(process) == "cn.better365.BetterAndBetter" else { return self }
        return .system
    }
}

struct MouseInput {
    enum Origin { case global, local }
    let origin: Origin
    let source: PointerSource
    let point: NSPoint
    let type: NSEvent.EventType
    private let isMiddleButton: Bool

    init(_ event: NSEvent, origin: Origin = .global) {
        self.origin = origin
        type = event.type
        isMiddleButton = (type == .otherMouseDown || type == .otherMouseDragged) && event.buttonNumber == 2
        if let cg = event.cgEvent {
            source = PointerSource(
                pid: cg.getIntegerValueField(.eventSourceUnixProcessID),
                state: cg.getIntegerValueField(.eventSourceStateID)
            )
            // AppKit global coordinates, captured at the time of this event.
            point = cg.unflippedLocation
        } else {
            source = .unknown
            point = event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
        }
    }

    enum Effect { case click, trail }

    func effect(for settings: FXSettings) -> Effect? {
        switch type {
        case .leftMouseDown: return .click
        case .rightMouseDown: return settings.rightClickEnabled ? .click : nil
        case .otherMouseDown: return isMiddleButton && settings.middleClickEnabled ? .click : nil
        case .leftMouseDragged, .rightMouseDragged: return .trail
        case .otherMouseDragged: return isMiddleButton ? .trail : nil
        case .mouseMoved: return settings.trailAlwaysVisible ? .trail : nil
        default: return nil
        }
    }
}

/// AppKit's global monitor excludes events delivered to our own panels.
final class MouseMonitor {
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private let debugSources = ProcessInfo.processInfo.environment["BA_DEBUG_POINTERS"] == "1"
    private var lastSource: PointerSource?
    private var lastType: NSEvent.EventType?

    func start(handler: @escaping (MouseInput) -> Void) {
        let mask: NSEvent.EventTypeMask = [
            .leftMouseDown, .leftMouseDragged,
            .rightMouseDown, .rightMouseDragged,
            .otherMouseDown, .otherMouseDragged,
            .mouseMoved
        ]
        let observe = { [weak self] (event: NSEvent, origin: MouseInput.Origin) in
            guard let self else { return }
            let input = MouseInput(event, origin: origin)
            if self.debugSources, self.lastSource != input.source || self.lastType != input.type {
                self.lastType = input.type
                self.lastSource = input.source
                dlog("[pointer] pid=\(input.source.pid) state=\(input.source.state) event=\(input.type)")
            }
            handler(input)
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { event in
            observe(event, .global)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { event in
            observe(event, .local)
            return event
        }
    }

    deinit {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
    }
}
