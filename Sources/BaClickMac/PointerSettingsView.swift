import SwiftUI

struct PointerSettingsView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var apps: PointerApplications
    let edit: (PointerSlot) -> Void
    let dismissWheel: () -> Void
    @State private var showApps = false

    private var appIDs: [String] {
        Set(apps.names.keys).union(store.model.pointerRules.keys).sorted {
            (apps.names[$0] ?? $0).localizedStandardCompare(apps.names[$1] ?? $1) == .orderedAscending
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("", selection: $showApps) {
                Text(L10n.t("pointerColors")).tag(false)
                Text(L10n.t("pointerRules")).tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: .infinity)
            .onChange(of: showApps) { _, _ in dismissWheel() }

            if showApps {
                Text(L10n.t("pointerRuleHelp")).font(.callout).foregroundStyle(.secondary)
                if appIDs.isEmpty {
                    Spacer()
                    VStack(spacing: 10) {
                        Image(systemName: "cursorarrow.motionlines").font(.largeTitle)
                        Text(L10n.t("noPointerApps")).multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(appIDs, id: \.self) { id in
                                appRow(id)
                                Divider()
                            }
                        }
                    }
                }
            } else {
                Toggle(L10n.t("automaticPointerColors"), isOn: store.binding(\.automaticPointerColors))
                    .toggleStyle(.switch).controlSize(.small)
                Text(L10n.t("pointerColorHelp")).font(.callout).foregroundStyle(.secondary)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(1...rowCount, id: \.self) { index in
                            colorRow(index)
                            Divider()
                        }
                        if rowCount < FXSettings.customColorRange.upperBound {
                            Button {
                                edit(.alternate(rowCount + 1))
                            } label: {
                                Label(L10n.t("addPointerColor"), systemImage: "plus")
                            }
                            .buttonStyle(.link)
                            .padding(.vertical, 12)
                        }
                    }
                }
                .disabled(!store.model.automaticPointerColors)
            }
        }
        .padding(18)
        .frame(width: 428, height: 410, alignment: .topLeading)
    }

    private var rowCount: Int {
        max(4, store.model.pointerColors.keys.max() ?? 0)
    }

    private func colorRow(_ index: Int) -> some View {
        let slot = PointerSlot.alternate(index)
        let custom = store.model.pointerColors[index] != nil
        return HStack(spacing: 12) {
            Text(String(format: L10n.t("pointerNumber"), index)).fontWeight(.medium)
            Spacer()
            Text(L10n.t(custom ? "customColor" : "followTheme"))
                .font(.caption).foregroundStyle(.secondary)
            swatch(slot)
            resetButton(disabled: !custom) { store.setColor(nil, for: slot) }
        }
        .padding(.vertical, 9)
    }

    private func appRow(_ id: String) -> some View {
        let rule = store.model.rule(for: id)
        let selection = Binding<PointerRule>(
            get: { store.model.rule(for: id) },
            set: { value in
                dismissWheel()
                store.setRule(value, for: id)
                if case .fixed = value { edit(.application(id)) }
            }
        )
        let fixed: PointerRule
        if case .fixed = rule { fixed = rule }
        else { fixed = .fixed(store.model.pointerColor(.alternate(1))) }

        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(apps.names[id] ?? id).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(L10n.t(apps.names[id] == nil ? "savedRule" : "seenThisRun"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Picker("", selection: selection) {
                    Text(L10n.t("ruleAuto")).tag(PointerRule.automatic)
                    Text(L10n.t("rulePrimary")).tag(PointerRule.primary)
                    Text(L10n.t("ruleFixed")).tag(fixed)
                }
                .labelsHidden().pickerStyle(.segmented)
                Spacer()
                if case .fixed = rule { swatch(.application(id)) }
                resetButton(disabled: store.model.pointerRules[id] == nil) {
                    store.setRule(.defaultRule(for: id), for: id)
                }
            }
        }
        .padding(.vertical, 10)
        .help(id)
    }

    private func swatch(_ slot: PointerSlot) -> some View {
        let color = store.model.pointerColor(slot)
        return Button { edit(slot) } label: {
            HStack(spacing: 6) {
                Circle().fill(color.color).frame(width: 15, height: 15)
                    .overlay(Circle().strokeBorder(.white.opacity(0.35)))
                Text(color.hex).font(.system(.caption, design: .monospaced))
            }
        }
        .help(L10n.t("colorWheel"))
    }

    private func resetButton(disabled: Bool, perform: @escaping () -> Void) -> some View {
        Button {
            dismissWheel()
            perform()
        } label: {
            Image(systemName: "arrow.counterclockwise")
        }
        .buttonStyle(.borderless).disabled(disabled)
        .help(L10n.t("resetToDefaults"))
        .accessibilityLabel(L10n.t("resetToDefaults"))
    }
}
