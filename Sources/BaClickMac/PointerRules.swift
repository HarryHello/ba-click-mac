import AppKit
import Combine

/// Particles keep a palette reference so active effects follow live color edits.
enum PointerSlot: Hashable {
    case primary
    case alternate(Int)
    case application(String)
}

enum PointerRule: Hashable, Codable {
    case automatic
    case primary
    case fixed(ThemeColor)

    static func defaultRule(for id: String) -> Self {
        // BetterAndBetter forwards physical mouse buttons under its own PID.
        id == "cn.better365.BetterAndBetter" ? .primary : .automatic
    }

    init(from decoder: Decoder) throws {
        switch try decoder.singleValueContainer().decode(String.self) {
        case "automatic": self = .automatic
        case "primary": self = .primary
        default: self = .fixed(try ThemeColor(from: decoder))
        }
    }

    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .automatic: try value.encode("automatic")
        case .primary: try value.encode("primary")
        case .fixed(let color): try value.encode(color)
        }
    }
}

extension FXSettings {
    func rule(for id: String) -> PointerRule {
        pointerRules[id] ?? .defaultRule(for: id)
    }

    func pointerColor(_ slot: PointerSlot) -> ThemeColor {
        switch slot {
        case .primary: return themeColor
        case .alternate(let index): return pointerColors[index] ?? themeColor.alternate(index)
        case .application(let id):
            if case .fixed(let color) = rule(for: id) { return color }
            return themeColor
        }
    }
}

/// Only event senders enter the session list. Never enumerate open windows
/// or installed apps. Only explicit user rules are written to settings.
final class PointerApplications: ObservableObject {
    @Published private(set) var names: [String: String] = [:]
    private var identifiers: [pid_t: String] = [:]
    private var retryAfter: [pid_t: TimeInterval] = [:]
    var onTermination: ((pid_t) -> Void)?
    private var termination: NSObjectProtocol?

    init() {
        let center = NSWorkspace.shared.notificationCenter
        termination = center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                          object: nil, queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                self?.identifiers.removeValue(forKey: app.processIdentifier)
                self?.retryAfter.removeValue(forKey: app.processIdentifier)
                self?.onTermination?(app.processIdentifier)
            }
        }
    }

    deinit {
        if let termination { NSWorkspace.shared.notificationCenter.removeObserver(termination) }
    }

    func identify(_ source: PointerSource) -> String? {
        guard source.pid > 0, let pid = pid_t(exactly: source.pid), pid != getpid() else { return nil }
        if let cached = identifiers[pid] { return cached }
        // A sender can post events before Launch Services knows its bundle.
        if let retry = retryAfter[pid], ProcessInfo.processInfo.systemUptime < retry { return nil }
        guard let app = NSRunningApplication(processIdentifier: pid),
              let id = app.bundleIdentifier, !id.isEmpty else {
            if retryAfter.count >= 128 { retryAfter.removeAll(keepingCapacity: true) }
            retryAfter[pid] = ProcessInfo.processInfo.systemUptime + 5
            return nil
        }
        retryAfter[pid] = nil
        identifiers[pid] = id
        if names[id] == nil { names[id] = app.localizedName ?? id }
        return id
    }
}
