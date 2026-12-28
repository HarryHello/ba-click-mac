import AppKit
import SwiftUI

extension ThemeColor {
    var color: Color {
        Color(.sRGB, red: Double(rgb.x) / 255, green: Double(rgb.y) / 255, blue: Double(rgb.z) / 255)
    }

    init?(_ color: Color) {
        self.init(nsColor: NSColor(color))
    }

    init?(nsColor: NSColor) {
        guard let c = nsColor.usingColorSpace(.sRGB) else { return nil }
        self.init(rgb: SIMD3(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent)) * 255)
    }
}

struct ThemeControls: View {
    @ObservedObject var store: SettingsStore
    let showColorWheel: () -> Void
    let showPointers: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(L10n.t("themeColor"))
            Spacer()
            ForEach(ThemeColor.presets, id: \.hex) { preset in
                Button {
                    store.binding(\.themeColor).wrappedValue = preset
                } label: {
                    Circle()
                        .fill(preset.color)
                        .frame(width: 16, height: 16)
                        .overlay {
                            if preset == store.model.themeColor {
                                Circle().strokeBorder(.white, lineWidth: 1.5).padding(-3)
                            }
                        }
                        .padding(3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(preset == .classic ? L10n.t("classicBlue") : preset.hex)
                .help(preset == .classic ? L10n.t("classicBlue") : preset.hex)
            }
            Button(action: showColorWheel) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(store.model.themeColor.color)
                        .overlay(Circle().strokeBorder(.white.opacity(0.45)))
                        .frame(width: 13, height: 13)
                    Text(L10n.t("colorWheel"))
                }
            }
            .controlSize(.small)
            .help(store.model.themeColor.hex)
            .accessibilityIdentifier("themeColorWheel")
        }
        HStack {
            Toggle(L10n.t("automaticPointerColors"), isOn: store.binding(\.automaticPointerColors))
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(L10n.t("automaticPointerColorsHelp"))
            Spacer()
            if store.model.automaticPointerColors {
                HStack(spacing: 4) {
                    ForEach(1...4, id: \.self) { slot in
                        Circle().fill(store.model.pointerColor(.alternate(slot)).color)
                            .frame(width: 10, height: 10)
                    }
                }
                .accessibilityHidden(true)
                .help(L10n.t("automaticPointerColorsHelp"))
            }
        }
        HStack {
            Toggle(L10n.t("tintedRings"), isOn: store.binding(\.tintedRings))
                .toggleStyle(.switch)
                .controlSize(.small)
            Spacer()
            Button(L10n.t("pointerSettings") + "…", action: showPointers)
                .controlSize(.small)
                .accessibilityIdentifier("pointerSettings")
        }
    }
}
