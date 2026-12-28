import AppKit

/// Re-check screen geometry after AppKit has finished a Space or display change.
final class DisplayObserver {
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    init(displays: OverlayManager, recover: @escaping () -> Void) {
        let workspace = NSWorkspace.shared.notificationCenter
        func observe(_ center: NotificationCenter, _ name: Notification.Name) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak displays] note in
                if name == NSWindow.didChangeScreenNotification {
                    guard let window = note.object as? NSWindow,
                          displays?.overlays.contains(where: { $0.window === window }) == true else { return }
                }
                DispatchQueue.main.async { recover() }
            }
            tokens.append((center, token))
        }
        observe(workspace, NSWorkspace.activeSpaceDidChangeNotification)
        observe(workspace, NSWorkspace.didActivateApplicationNotification)
        observe(.default, NSApplication.didChangeScreenParametersNotification)
        observe(.default, NSWindow.didChangeScreenNotification)
    }

    deinit {
        for (center, token) in tokens { center.removeObserver(token) }
    }
}
