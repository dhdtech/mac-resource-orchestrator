import SwiftUI
import OrchestratorCore

@MainActor
struct RulesSettingsView: View {
    @ObservedObject var model: AppModel
    @State private var showLibrary = false
    @State private var draggingID: UUID?
    @State private var dropTargetID: UUID?

    private struct PresetTemplate: Identifiable {
        let summary: String
        let makeRule: (MachineSnapshot) -> Rule
        var id: String { summary }
    }

    private static let templates: [PresetTemplate] = [
        PresetTemplate(summary: "Kill apps not frontmost over 20% CPU for 10 min") { _ in
            Rule(title: "Kill background apps",
                 target: .any,
                 metric: .cpu,
                 threshold: 20,
                 durationSeconds: 600,
                 action: .kill,
                 enabled: false,
                 iconName: "any")
        },
        PresetTemplate(summary: "Freeze any process over 90% CPU for 1 min") { _ in
            Rule(title: "Freeze any process over 90% CPU",
                 target: .any,
                 metric: .cpu,
                 threshold: 90,
                 durationSeconds: 60,
                 action: .freeze,
                 enabled: true,
                 iconName: "any")
        },
        PresetTemplate(summary: "Notify when total RAM passes 90% for 5 min") { snapshot in
            let threshold: Double
            if snapshot.totalMemoryGB > 0 {
                threshold = max(1, ((snapshot.totalMemoryGB * 0.9) * 10).rounded() / 10)
            } else {
                threshold = 8
            }
            return Rule(title: "Notify when RAM passes 90%",
                        target: .any,
                        metric: .memoryGB,
                        threshold: threshold,
                        durationSeconds: 300,
                        action: .notify,
                        enabled: true,
                        iconName: "ram")
        }
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView(.vertical) {
                VStack(spacing: 9) {
                    if showLibrary {
                        library
                    }
                    if model.rules.isEmpty && !showLibrary {
                        emptyState
                    }
                    ForEach(model.rules) { rule in
                        RuleCardView(
                            model: model,
                            rule: binding(for: rule),
                            index: model.rules.firstIndex(where: { $0.id == rule.id }) ?? 0,
                            count: model.rules.count,
                            draggingID: $draggingID,
                            dropTargetID: $dropTargetID,
                            onMoveUp: { model.moveRule(rule.id, by: -1) },
                            onMoveDown: { model.moveRule(rule.id, by: 1) },
                            onRemove: { model.removeRule(rule.id) },
                            onMove: { dragged, target, after in
                                model.moveRule(dragged, relativeTo: target, after: after)
                            }
                        )
                    }
                }
                .padding(.leading, 20)
                .padding(.trailing, 16)
                .padding(.bottom, 12)
            }
            safetyFooter
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Rules")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(Theme.ink)
                Text("Presets act automatically when a condition holds. They run top to bottom — first match wins.")
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.muted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            AddPresetButton(isOpen: showLibrary) {
                showLibrary.toggle()
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 20)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    // MARK: - Preset library

    private var library: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Preset library")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.blueInk)
                .padding(.bottom, 6)
            ForEach(Self.templates.indices, id: \.self) { index in
                let template = Self.templates[index]
                if index > 0 {
                    Rectangle()
                        .fill(Theme.line)
                        .frame(height: 1)
                }
                HStack(spacing: 10) {
                    Text(template.summary)
                        .font(.system(size: 11.5))
                        .foregroundColor(Theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    LibraryAddButton(summary: template.summary) {
                        model.addRule(template.makeRule(model.snapshot))
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.blue.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.blue.opacity(0.3),
                              style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Preset library")
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "shield")
                .font(.system(size: 20, weight: .medium))
                .foregroundColor(Theme.muted)
            Text("No rules yet")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(Theme.ink)
            Text("Add a preset from the library to start automating.")
                .font(.system(size: 11.5))
                .foregroundColor(Theme.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }

    // MARK: - Safety footer

    private var safetyFooter: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "checkmark.shield")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Theme.muted)
            Text("Kill sends SIGTERM then SIGKILL after 2s. System processes, PID 1 and apps you mark protected are never targeted.")
                .font(.system(size: 10.5))
                .foregroundColor(Theme.muted)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.line)
                .frame(height: 1)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Binding

    private func binding(for rule: Rule) -> Binding<Rule> {
        Binding(
            get: { model.rules.first(where: { $0.id == rule.id }) ?? rule },
            set: { updated in
                if let idx = model.rules.firstIndex(where: { $0.id == rule.id }) {
                    model.rules[idx] = updated
                }
            }
        )
    }
}

// MARK: - Header button

private struct AddPresetButton: View {
    let isOpen: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                Text("Add preset")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundColor(Theme.blueInk)
            .padding(.horizontal, 10)
            .frame(minHeight: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.blue.opacity(hovering || isOpen ? 0.16 : 0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Theme.blue.opacity(0.22), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(isOpen ? "Hide preset library" : "Add preset")
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

// MARK: - Library row button

private struct LibraryAddButton: View {
    let summary: String
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text("Add")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(Theme.blueInk)
                .padding(.horizontal, 8)
                .frame(minHeight: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Theme.segOn)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(hovering ? Theme.blue : Theme.line, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Add \(summary)")
        .accessibilityLabel("Add preset \(summary)")
    }
}
