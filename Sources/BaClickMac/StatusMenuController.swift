import AppKit

final class StatusMenuController: NSObject, NSMenuDelegate {
    private let store: SettingsStore
    private let settingsPanel: SettingsPanelController
    /// Menu bar (status) item so the overlay can be quit without the Dock.
    private var statusItem: NSStatusItem?
    /// Quick enable/disable item in the status menu; its label flips with
    /// the master switch.
    private var effectsMenuItem: NSMenuItem?
    private var openMenuItem: NSMenuItem?
    private var quitMenuItem: NSMenuItem?

    init(store: SettingsStore, settingsPanel: SettingsPanelController) {
        self.store = store
        self.settingsPanel = settingsPanel
        super.init()
        setupStatusItem()
    }

    /// Menu bar (status) icon using the Blue Archive bar icon.
    /// Rendered at 22pt (chosen for clarity). The bar icon artwork was shrunk
    /// inside the SVG canvas so the glyph reads well at this size;
    /// 22px = 1x, 44px = 2x at 22pt.
    /// Clicking the icon shows a menu: open/close the management panel, quit.
    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let image = NSImage(size: NSSize(width: 22, height: 22))
            if let rep = loadIcon(name: "bar_icon_22")?.representations.first {
                rep.size = NSSize(width: 22, height: 22)
                image.addRepresentation(rep)
            }
            if let rep = loadIcon(name: "bar_icon_44")?.representations.first {
                rep.size = NSSize(width: 22, height: 22)
                image.addRepresentation(rep)
            }
            image.isTemplate = true
            button.image = image
        }
        let menu = NSMenu()
        // Quick toggle: flip the master switch without opening the panel.
        let effectsItem = NSMenuItem(
            title: store.model.enabled ? L10n.t("disableEffects") : L10n.t("enableEffects"),
            action: #selector(toggleEffectsEnabled(_:)),
            keyEquivalent: ""
        )
        effectsItem.target = self
        menu.addItem(effectsItem)
        effectsMenuItem = effectsItem
        menu.addItem(.separator())
        // Static "open" item: the panel is closed via its own traffic-light
        // button, so the menu item never toggles its label.
        let openItem = NSMenuItem(
            title: L10n.t("openPanel"),
            action: #selector(openPanel(_:)),
            keyEquivalent: "o"
        )
        openMenuItem = openItem
        openItem.target = self
        menu.addItem(openItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: L10n.t("quit"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitMenuItem = quitItem
        quitItem.target = NSApp
        menu.addItem(quitItem)
        // Refresh the toggle label every time the menu opens.
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    @objc private func toggleEffectsEnabled(_ sender: Any?) {
        store.binding(\.enabled).wrappedValue.toggle()
    }

    /// Keep the quick-toggle label in sync with the current state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        openMenuItem?.title = L10n.t("openPanel")
        quitMenuItem?.title = L10n.t("quit")
        effectsMenuItem?.title = store.model.enabled
            ? L10n.t("disableEffects")
            : L10n.t("enableEffects")
    }

    @objc private func openPanel(_ sender: Any?) {
        // Idempotent: opens the panel, or brings it forward if already open.
        settingsPanel.show()
    }

    private func loadIcon(name: String) -> NSImage? {
        guard let url = findResourceURL(name: name, ext: "png") else { return nil }
        return NSImage(contentsOf: url)
    }
}
