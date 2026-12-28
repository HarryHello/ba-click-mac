import AppKit

/// Quartz exposes the posting process and source state, not a unique cursor ID.
/// Inputs with the same pair intentionally share a trail.
struct PointerSource: Hashable {
    let pid: Int64
    let state: Int64

    static let unknown = PointerSource(pid: -1, state: -1)
}

struct MouseInput {
    let source: PointerSource
    let point: NSPoint
    let type: NSEvent.EventType
    private let isMiddleButton: Bool

    init(_ event: NSEvent) {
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

/// Observe global events while keeping the overlays click-through.
final class MouseMonitor {
    private var monitor: Any?
    private let debugSources = ProcessInfo.processInfo.environment["BA_DEBUG_POINTERS"] == "1"
    private var lastSource: PointerSource?
    private var lastType: NSEvent.EventType?

    func start(handler: @escaping (MouseInput) -> Void) {
        monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [
                .leftMouseDown, .leftMouseDragged,
                .rightMouseDown, .rightMouseDragged,
                .otherMouseDown, .otherMouseDragged,
                .mouseMoved
            ]
        ) { [weak self] event in
            guard let self else { return }
            let input = MouseInput(event)
            if self.debugSources, self.lastSource != input.source || self.lastType != input.type {
                self.lastType = input.type
                self.lastSource = input.source
                dlog("[pointer] pid=\(input.source.pid) state=\(input.source.state) event=\(input.type)")
            }
            handler(input)
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}
