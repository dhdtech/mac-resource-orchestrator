import SwiftUI
import OrchestratorCore

enum SettingsPane: String, CaseIterable, Identifiable {
    case rules, general, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rules: return "Rules"
        case .general: return "General"
        case .about: return "About"
        }
    }

    var icon: String {
        switch self {
        case .rules: return "shield"
        case .general: return "gearshape"
        case .about: return "info.circle"
        }
    }
}

@MainActor
struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle()
                .fill(Theme.line)
                .frame(width: 1)
            content
        }
        .frame(minWidth: 720, minHeight: 520)
        .background(Theme.panel)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            groupLabel("Automation")
                .padding(.top, 14)
            sidebarButton(.rules)
            groupLabel("App")
                .padding(.top, 10)
            sidebarButton(.general)
            sidebarButton(.about)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 10)
        .frame(width: 160, alignment: .topLeading)
        .background(Theme.sidebarBg)
    }

    private func groupLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 9, weight: .medium, design: .monospaced))
            .kerning(1.0)
            .foregroundColor(Theme.muted)
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
    }

    private func sidebarButton(_ pane: SettingsPane) -> some View {
        let isSelected = model.pane == pane
        return Button {
            model.pane = pane
        } label: {
            HStack(spacing: 8) {
                Image(systemName: pane.icon)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 16)
                Text(pane.title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                Spacer(minLength: 0)
                if pane == .rules, model.armedRuleCount > 0 {
                    Text("\(model.armedRuleCount)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundColor(Theme.greenInk)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Theme.ruleBg)
                        )
                        .accessibilityHidden(true)
                }
            }
            .foregroundColor(isSelected ? Theme.ink : Theme.ink2)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Theme.segOn : Color.clear)
                    .shadow(color: isSelected ? Theme.segOnShadow : Color.clear,
                            radius: 1, x: 0, y: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pane == .rules ? "\(pane.title), \(model.armedRuleCount) armed" : pane.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var content: some View {
        switch model.pane {
        case .rules:
            RulesSettingsView(model: model)
        case .general:
            placeholder(title: "General",
                        subtitle: "Menu bar readout, sampling interval and launch at login live here.",
                        icon: "gearshape")
        case .about:
            placeholder(title: "About",
                        subtitle: "Resource Orchestrator — menu bar process control.",
                        icon: "info.circle")
        }
    }

    private func placeholder(title: String, subtitle: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.blueInk)
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(Theme.ink)
            }
            Text(subtitle)
                .font(.system(size: 12.5))
                .foregroundColor(Theme.muted)
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
