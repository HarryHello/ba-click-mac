import AppKit

enum FullscreenDetector {
    /// Best-effort detection of whether the frontmost app has a fullscreen
    /// window covering any attached display (layer 0, on-screen, screen-sized
    /// bounds). Bounds/layer need no screen-recording permission (only names
    /// do).
    static func isFullscreenAppActive() -> Bool {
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
        return isFullscreen(frontPID: frontPID, windows: list, screenFrames: screenFrames)
    }

    static func isFullscreen(frontPID: Int, windows: [[String: Any]], screenFrames: [CGRect]) -> Bool {
        for info in windows {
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
}
