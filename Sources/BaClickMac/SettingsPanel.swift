import AppKit
import SwiftUI

/// Management panel (Apple native controls) opened from the menu bar icon.
struct SettingsPanelView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var updates: UpdateManager
    let showColorWheel: () -> Void
    let showPointers: () -> Void
    let syncPicker: () -> Void
    @State private var confirmReset = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.t("language"))
                Spacer()
                Picker(L10n.t("language"), selection: store.binding(\.language)) {
                    Text("自动 / Auto").tag("auto")
                    Text("中文").tag("zh")
                    Text("English").tag("en")
                    Text("日本語").tag("ja")
                }
                .labelsHidden()
                .frame(width: 120)
            }

            Toggle(L10n.t("enableEffects"), isOn: store.binding(\.enabled))
                .toggleStyle(.switch)
                .controlSize(.small)
            Toggle(L10n.t("powerConnectedOnly"), isOn: store.binding(\.powerConnectedOnly))
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(L10n.t("powerConnectedOnlyHelp"))
            Toggle(L10n.t("forceTopmost"), isOn: store.binding(\.forceTopmost))
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(L10n.t("forceTopmostHelp"))
            Toggle(L10n.t("launchAtLogin"), isOn: $store.launchAtLogin)
                .toggleStyle(.switch)
                .controlSize(.small)
            Toggle(L10n.t("trailAlwaysVisible"), isOn: store.binding(\.trailAlwaysVisible))
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(L10n.t("trailHelp"))
            Toggle(L10n.t("rightClickEffect"), isOn: store.binding(\.rightClickEnabled))
                .toggleStyle(.switch)
                .controlSize(.small)
            Toggle(L10n.t("middleClickEffect"), isOn: store.binding(\.middleClickEnabled))
                .toggleStyle(.switch)
                .controlSize(.small)

            Divider()

            ThemeControls(store: store, showColorWheel: showColorWheel, showPointers: showPointers)

            Divider()

            slider(L10n.t("trailThickness"), value: store.binding(\.trailScale), range: 0.5...5.0)
            slider(L10n.t("trailGlow"), value: store.binding(\.trailBloomStrength), range: 0...8.0)
            slider(L10n.t("clickSize"), value: store.clickScaleBinding(), range: 0.4...1.6)
            slider(L10n.t("clickBrightness"), value: store.binding(\.clickBrightness), range: 0...3.0)
            slider(L10n.t("clickDiskOpacity"), value: store.binding(\.clickDiskOpacity), range: 0...1.0)
            slider(L10n.t("triangleOpacity"), value: store.binding(\.triangleOpacity), range: 0...1.0)

            Divider()

            HStack {
                Text(L10n.t("refreshRate"))
                Spacer()
                Picker(L10n.t("refreshRate"), selection: store.binding(\.refreshRate)) {
                    Text("30").tag(30)
                    Text("60").tag(60)
                    Text("120").tag(120)
                    Text("240").tag(240)
                }
                .labelsHidden()
                .frame(width: 90)
            }

            Divider()

            Toggle(L10n.t("clickCountEnabled"), isOn: store.binding(\.clickCountEnabled))
                .toggleStyle(.switch)
                .controlSize(.small)
            Text(String(format: L10n.t("clickCountLabel"), store.model.clickCount))
                .font(.caption)
                .foregroundColor(.secondary)

            Divider()

            Toggle(L10n.t("autoUpdateCheck"), isOn: store.binding(\.autoUpdateCheck))
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(L10n.t("autoUpdateCheckHelp"))

            // Update check + GitHub repo on one row, each expanding to fill
            // the full width. On macOS the button bezel only stretches when the
            // LABEL (not the button) expands, so maxWidth goes on the Text.
            HStack(spacing: 8) {
                Button(action: { updates.checkForUpdates() }) {
                    Text(L10n.t("checkForUpdates")).frame(maxWidth: .infinity)
                }
                .disabled(updateBusy)
                Button(action: { updates.openRepository() }) {
                    Text(L10n.t("openGitHub")).frame(maxWidth: .infinity)
                }
            }
            HStack {
                statusText
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                if updates.state == .updateAvailable {
                    Button(L10n.t("updateNow")) { updates.installUpdate() }
                        .controlSize(.small)
                }
            }
            .frame(height: 22)

            Divider()

            HStack {
                Button(L10n.t("resetToDefaults")) { confirmReset = true }
                    .controlSize(.small)
                Spacer()
                Button(L10n.t("quit")) { NSApp.terminate(nil) }
            }
            .confirmationDialog(
                L10n.t("resetConfirm"),
                isPresented: $confirmReset,
                titleVisibility: .visible
            ) {
                Button(L10n.t("resetToDefaults"), role: .destructive) {
                    store.resetToDefaults()
                }
                Button(L10n.t("cancel"), role: .cancel) {}
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .padding(.top, 30) // clear the native traffic lights (fullSizeContentView)
        .frame(width: 360)
        .onChange(of: store.model.themeColor) { _, _ in syncPicker() }
        .onChange(of: store.model.pointerRules) { _, _ in syncPicker() }
        .onChange(of: store.model.pointerColors) { _, _ in syncPicker() }
        .onChange(of: store.model.automaticPointerColors) { _, _ in syncPicker() }
        .onChange(of: store.model.language) { _, _ in syncPicker() }
    }

    private var updateBusy: Bool {
        switch updates.state {
        case .checking, .downloading, .installing:
            return true
        default:
            return false
        }
    }

    @ViewBuilder
    private var statusText: some View {
        switch updates.state {
        case .idle:
            // Always show the running version when there's nothing to report.
            Text("v\(AppInfo.version)")
        case .checking:
            Text(L10n.t("checkingUpdates"))
        case .upToDate:
            Text(L10n.upToDateLabel(currentVersion: AppInfo.version))
        case .updateAvailable:
            Text("\(L10n.t("updateAvailable")) v\(updates.latestVersion ?? "")")
        case .downloading:
            Text("\(L10n.t("downloadingUpdate")) \(Int(updates.downloadProgress * 100))%")
        case .installing:
            Text(L10n.t("installingUpdate"))
        case .failed(let message):
            Text(message)
        }
    }

    private func slider(_ title: String, value: Binding<Float>, range: ClosedRange<Float>) -> some View {
        HStack {
            Text(title)
                .frame(width: 150, alignment: .leading)
                .lineLimit(1)
            Slider(value: value, in: range)
                .controlSize(.small)
        }
    }
}

/// Hosts the SwiftUI panel in a titled NSPanel with a frosted-glass body.
/// `titlebarAppearsTransparent` + `fullSizeContentView` keep the native
/// traffic lights (red/yellow/green) and title-bar dragging while the window
/// itself stays transparent so the glass blur shows through. The settings
/// panel is nonactivating, but the system color picker can activate the app.
final class SettingsPanelController: NSObject, NSWindowDelegate {
    /// Panel window level: below the effect overlay (`NSWindow.Level.floating`)
    /// so effects render on top, but above normal app windows (level 0).
    /// normal = 0, floating = 3.
    private static let panelWindowLevel = NSWindow.Level(rawValue: 2)
    private static let minPanelWidth: CGFloat = 360

    private let store: SettingsStore
    private let updates: UpdateManager
    private var panel: NSPanel?
    private var preferredHeight: CGFloat = 0
    private var pointers: NSPanel?
    private var editing: PointerSlot?
    var previewSlot: PointerSlot? {
        guard NSColorPanel.sharedColorPanelExists, NSColorPanel.shared.isVisible else { return nil }
        return editing
    }
    private let cornerRadius: CGFloat = 14

    init(store: SettingsStore, updateManager: UpdateManager) {
        self.store = store
        self.updates = updateManager
        super.init()

        let content = SettingsPanelView(
            store: store, updates: updateManager,
            showColorWheel: { [weak self] in self?.showColorWheel(.primary) },
            showPointers: { [weak self] in self?.showPointers() },
            syncPicker: { [weak self] in self?.syncPicker() }
        )
        let fullPanel = NSHostingView(rootView: content)
        let contentFitting = fullPanel.fittingSize
        preferredHeight = contentFitting.height + 10
        let maxHeight = (NSScreen.main?.visibleFrame.height ?? 900) - 12
        let size = NSSize(
            width: max(Self.minPanelWidth, contentFitting.width),
            height: min(contentFitting.height + 10, maxHeight)
        )
        // Keep scrolling available if a smaller display becomes primary later.
        let hosting = NSHostingView(rootView: ScrollView { content }.frame(width: size.width))
        hosting.sizingOptions = []
        let contentRect = NSRect(x: 0, y: 0, width: size.width, height: size.height)

        let panel = NSPanel(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = L10n.t("panelTitle")
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.acceptsMouseMovedEvents = true
        panel.hidesOnDeactivate = false
        panel.level = Self.panelWindowLevel
        panel.collectionBehavior = [.moveToActiveSpace]
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)

        // Native Liquid Glass body (NSGlassEffectView, macOS 26+), falling back
        // to classic vibrancy on older systems.
        hosting.frame = contentRect
        hosting.autoresizingMask = [.width, .height]

        let root: NSView
        if let glass = Self.makeGlassEffectView(frame: contentRect, cornerRadius: cornerRadius, content: hosting) {
            root = glass
        } else {
            // Fallback: rounded NSVisualEffectView (.menu material) + content.
            let container = NSView(frame: contentRect)
            container.wantsLayer = true
            container.layer?.cornerRadius = cornerRadius
            container.layer?.masksToBounds = true
            let visual = NSVisualEffectView(frame: container.bounds)
            visual.material = .menu
            visual.blendingMode = .behindWindow
            visual.state = .active
            visual.isEmphasized = true
            visual.autoresizingMask = [.width, .height]
            container.addSubview(visual)
            hosting.frame = container.bounds
            container.addSubview(hosting)
            root = container
        }

        panel.delegate = self
        panel.contentView = root
        self.panel = panel
    }

    /// Creates the native `NSGlassEffectView` via runtime lookup so this builds
    /// against SDKs that don't declare it (e.g. CommandLineTools) yet. Returns
    /// nil on macOS < 26 or if the class is missing — callers fall back.
    private static func makeGlassEffectView(
        frame: NSRect,
        cornerRadius: CGFloat,
        content: NSView
    ) -> NSView? {
        guard #available(macOS 26.0, *),
              let cls = NSClassFromString("NSGlassEffectView") as? NSView.Type else {
            return nil
        }
        let glass = cls.init(frame: frame)
        glass.autoresizingMask = [.width, .height]
        if glass.responds(to: Selector(("setCornerRadius:"))) {
            glass.setValue(NSNumber(value: Double(cornerRadius)), forKey: "cornerRadius")
        }
        if glass.responds(to: Selector(("setContentView:"))) {
            glass.setValue(content, forKey: "contentView")
        }
        // NOTE: do NOT enable effectIsInteractive (interactive glass) here — it
        // re-renders continuously based on interaction/content changes, and
        // with the fullscreen effect overlay animating above the panel it
        // caused visible stutter. Static glass is smooth.
        return glass
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func windowDidChangeScreen(_ notification: Notification) {
        if notification.object as? NSPanel === panel { fitToScreen() }
    }

    func fitToScreen() {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        var frame = panel.frame
        let height = min(preferredHeight, screen.visibleFrame.height - 12)
        guard abs(frame.height - height) > 0.5 else { return }
        frame.origin.y = max(screen.visibleFrame.minY, min(frame.maxY, screen.visibleFrame.maxY) - height)
        frame.size.height = height
        panel.setFrame(frame, display: panel.isVisible)
    }

    func show() {
        guard let panel else { return }
        fitToScreen()
        // Place just below the menu bar, near the top-right (where the status
        // item lives), on the current screen.
        let screen = panel.screen ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            let size = panel.frame.size
            panel.setFrameTopLeftPoint(NSPoint(
                x: frame.maxX - size.width - 8,
                y: frame.maxY + 4
            ))
        }
        panel.makeKeyAndOrderFront(nil)
        // Auto update check on open (throttled + silent inside UpdateManager).
        if store.model.autoUpdateCheck {
            updates.autoCheckIfDue()
        }
    }

    private func showPointers() {
        guard let panel else { return }
        hideColorWheel()
        if pointers == nil {
            let view = PointerSettingsView(
                store: store, apps: store.pointerApps,
                edit: { [weak self] slot in self?.showColorWheel(slot) },
                dismissWheel: { [weak self] in self?.hideColorWheel() }
            )
            let hosting = NSHostingView(rootView: view)
            let child = NSPanel(contentRect: NSRect(origin: .zero, size: hosting.fittingSize),
                                styleMask: [.titled, .closable, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            child.level = Self.panelWindowLevel
            child.hidesOnDeactivate = false
            child.acceptsMouseMovedEvents = true
            child.becomesKeyOnlyIfNeeded = true
            child.collectionBehavior = [.moveToActiveSpace]
            child.isReleasedWhenClosed = false
            child.appearance = panel.appearance
            child.contentView = hosting
            child.delegate = self
            pointers = child
        }
        guard let pointers else { return }
        pointers.title = L10n.t("pointerSettings")
        position(pointers, beside: panel)
        pointers.makeKeyAndOrderFront(nil)
    }

    private func position(_ child: NSPanel, beside anchor: NSPanel) {
        guard let bounds = anchor.screen?.visibleFrame else { return }
        let size = child.frame.size
        let left = anchor.frame.minX - size.width - 8
        let x = left >= bounds.minX ? left : anchor.frame.maxX + 8
        let y = anchor.frame.midY + size.height / 2
        child.setFrameTopLeftPoint(NSPoint(
            x: max(bounds.minX, min(x, bounds.maxX - size.width)),
            y: max(bounds.minY + size.height, min(bounds.maxY, y))
        ))
    }

    private func showColorWheel(_ slot: PointerSlot) {
        guard let panel else { return }
        let picker = NSColorPanel.shared
        editing = nil
        picker.hidesOnDeactivate = false
        picker.acceptsMouseMovedEvents = true
        picker.level = Self.panelWindowLevel
        picker.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        picker.showsAlpha = false
        picker.isContinuous = true
        picker.mode = .wheel
        picker.color = NSColor(store.model.pointerColor(slot).color)
        editing = slot
        picker.setTarget(self)
        picker.setAction(#selector(colorChanged(_:)))
        if let pointers, pointers.isVisible {
            position(picker, beside: pointers)
        } else {
            position(picker, beside: panel)
        }
        picker.orderFrontRegardless()
    }

    private func syncPicker() {
        panel?.title = L10n.t("panelTitle")
        pointers?.title = L10n.t("pointerSettings")
        guard let slot = previewSlot else { return }
        switch slot {
        case .application(let id):
            guard case .fixed = store.model.rule(for: id) else { return hideColorWheel() }
        case .alternate:
            guard store.model.automaticPointerColors else { return hideColorWheel() }
        case .primary: break
        }
        let color = store.model.pointerColor(slot)
        let picker = NSColorPanel.shared
        if ThemeColor(nsColor: picker.color) != color {
            editing = nil
            picker.color = NSColor(color.color)
            editing = slot
        }
    }

    @objc private func colorChanged(_ picker: NSColorPanel) {
        guard let slot = editing, let color = ThemeColor(nsColor: picker.color),
              color != store.model.pointerColor(slot) else { return }
        store.setColor(color, for: slot)
    }

    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSPanel === panel {
            close()
        } else {
            hideColorWheel()
        }
    }

    private func hideColorWheel() {
        editing = nil
        guard NSColorPanel.sharedColorPanelExists else { return }
        NSColorPanel.shared.orderOut(nil)
    }

    func close() {
        hideColorWheel()
        pointers?.orderOut(nil)
        panel?.orderOut(nil)
    }
}
