import SwiftUI
import OrchestratorCore

@MainActor
struct GeneralSettingsView: View {
    @ObservedObject var model: AppModel
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    private let sampleIntervals: [Double] = [1.0, 2.0, 5.0]

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView(.vertical) {
                VStack(spacing: 8) {
                    launchAtLoginRow
                    menuBarReadoutRow
                    sampleIntervalRow
                    pinOpensPanelRow
                    notifyRow
                    repairTerminalPasteRow
                }
                .padding(.leading, 20)
                .padding(.trailing, 16)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { launchAtLogin = LaunchAtLogin.isEnabled }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("General")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(Theme.ink)
            Text("Startup, menu bar readout and sampling.")
                .font(.system(size: 11.5))
                .foregroundColor(Theme.muted)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 20)
        .padding(.trailing, 20)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    // MARK: - Rows

    private var launchAtLoginRow: some View {
        SettingsRow(title: "Launch at login",
                    description: "Start watching as soon as you log in to this Mac.") {
            Toggle("", isOn: Binding(
                get: { launchAtLogin },
                set: { newValue in setLaunchAtLogin(newValue) }
            ))
            .toggleStyle(LensSwitchToggleStyle())
            .labelsHidden()
            .accessibilityLabel("Launch at login")
        }
    }

    private var menuBarReadoutRow: some View {
        SettingsRow(title: "Menu bar shows",
                    description: "What the icon label displays next to the dot.") {
            SettingsSelectMenu(label: readoutTitle(model.settings.menuBarReadout),
                               accessibilityLabel: "Menu bar readout") {
                ForEach(MenuBarReadout.allCases, id: \.self) { readout in
                    menuChoice(readoutTitle(readout),
                               selected: model.settings.menuBarReadout == readout) {
                        updateSettings { $0.menuBarReadout = readout }
                    }
                }
            }
        }
    }

    private var sampleIntervalRow: some View {
        SettingsRow(title: "Sample interval",
                    description: "How often process CPU and memory are read. 2s keeps the app under 1% CPU.") {
            SettingsSelectMenu(label: intervalTitle(model.settings.sampleIntervalSeconds),
                               accessibilityLabel: "Sample interval") {
                ForEach(sampleIntervals, id: \.self) { seconds in
                    menuChoice(intervalTitle(seconds),
                               selected: model.settings.sampleIntervalSeconds == seconds) {
                        model.setSampleInterval(seconds)
                    }
                }
            }
        }
    }

    private var pinOpensPanelRow: some View {
        SettingsRow(title: "Pin opens a floating panel",
                    description: "Clicking Pin detaches the list into a movable window that stays open.") {
            Toggle("", isOn: settingBinding(\.pinOpensPanel))
                .toggleStyle(LensSwitchToggleStyle())
                .labelsHidden()
                .accessibilityLabel("Pin opens a floating panel")
        }
    }

    private var notifyRow: some View {
        SettingsRow(title: "Notify when a rule acts",
                    description: "Send a macOS notification each time a preset freezes or kills something.") {
            Toggle("", isOn: settingBinding(\.notifyOnRuleAction))
                .toggleStyle(LensSwitchToggleStyle())
                .labelsHidden()
                .accessibilityLabel("Notify when a rule acts")
        }
    }

    private var repairTerminalPasteRow: some View {
        SettingsRow(title: "Repair wrapped terminal paste",
                    description: "Rejoin lines hard-wrapped by terminal apps when copying.") {
            Toggle("", isOn: settingBinding(\.repairTerminalPaste))
                .toggleStyle(LensSwitchToggleStyle())
                .labelsHidden()
                .accessibilityLabel("Repair wrapped terminal paste")
        }
    }

    // MARK: - Actions & bindings

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.set(enabled)
            launchAtLogin = LaunchAtLogin.isEnabled
            model.show(enabled ? "Launch at login enabled" : "Launch at login disabled")
        } catch {
            launchAtLogin = LaunchAtLogin.isEnabled
            model.show("Launch at login failed: \(error.localizedDescription)")
        }
    }

    private func updateSettings(_ mutate: (inout AppSettings) -> Void) {
        var updated = model.settings
        mutate(&updated)
        model.settings = updated
    }

    private func settingBinding<T>(_ keyPath: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { newValue in updateSettings { $0[keyPath: keyPath] = newValue } }
        )
    }

    private func readoutTitle(_ readout: MenuBarReadout) -> String {
        switch readout {
        case .cpuAndRAM: return "CPU + RAM"
        case .cpu: return "CPU"
        case .ram: return "RAM"
        case .iconOnly: return "Icon only"
        }
    }

    private func intervalTitle(_ seconds: Double) -> String {
        "Every \(RowFormat.compact(seconds))s"
    }

    @ViewBuilder
    private func menuChoice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        if selected {
            Button(action: action) {
                Label(title, systemImage: "checkmark")
            }
        } else {
            Button(title, action: action)
        }
    }
}

// MARK: - Row container

private struct SettingsRow<Control: View>: View {
    let title: String
    let description: String
    let control: () -> Control

    init(title: String, description: String, @ViewBuilder control: @escaping () -> Control) {
        self.title = title
        self.description = description
        self.control = control
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(Theme.ink)
                Text(description)
                    .font(.system(size: 11))
                    .foregroundColor(Theme.muted)
                    .lineSpacing(1.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            control()
                .fixedSize()
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Theme.cardOutline, lineWidth: 0.5)
        )
        .shadow(color: Theme.cardShadow, radius: 1.5, x: 0, y: 1)
    }
}

// MARK: - Select pill menu

private struct SettingsSelectMenu<Content: View>: View {
    let label: String
    let accessibilityLabel: String
    let content: () -> Content

    @State private var hovering = false

    init(label: String, accessibilityLabel: String, @ViewBuilder content: @escaping () -> Content) {
        self.label = label
        self.accessibilityLabel = accessibilityLabel
        self.content = content
    }

    var body: some View {
        Menu {
            content()
        } label: {
            HStack(spacing: 5) {
                Text(label)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(Theme.ink)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(Theme.muted)
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hovering ? Theme.cardHover : Theme.segOn)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(hovering ? Theme.lineStrong : Theme.line, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("\(accessibilityLabel): \(label)")
    }
}
