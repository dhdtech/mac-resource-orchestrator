import SwiftUI
import AppKit
import UniformTypeIdentifiers
import OrchestratorCore

@MainActor
struct RuleCardView: View {
    @ObservedObject var model: AppModel
    @Binding var rule: Rule
    let index: Int
    let count: Int
    @Binding var draggingID: UUID?
    @Binding var dropTargetID: UUID?
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onRemove: () -> Void
    let onMove: (UUID, UUID, Bool) -> Void

    @State private var targetHover = false
    @State private var metricHover = false
    @State private var editingCustomTarget = false
    @State private var customTargetText = ""
    @FocusState private var customTargetFocused: Bool

    private var isDropTarget: Bool { dropTargetID == rule.id && draggingID != rule.id }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            topRow
            builder
        }
        .padding(.leading, 16)
        .padding(.trailing, 13)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(alignment: .leading) {
            armRail
        }
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(isDropTarget ? Theme.blue : Theme.cardOutline,
                        lineWidth: isDropTarget ? 2 : 0.5)
        )
        .shadow(color: Theme.cardShadow, radius: 1.5, x: 0, y: 1)
        .onDrop(of: [UTType.text], delegate: RuleDropDelegate(
            targetID: rule.id,
            draggingID: $draggingID,
            dropTargetID: $dropTargetID,
            onMove: onMove
        ))
    }

    // MARK: - Arming rail

    private var armRail: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                Rectangle()
                    .fill(Theme.tint)
                Rectangle()
                    .fill(Theme.green)
                    .frame(height: geo.size.height * CGFloat(railFraction))
            }
        }
        .frame(width: 3)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var railFraction: Double {
        guard rule.enabled, let group = matchingGroup else { return 0 }
        let progress = model.ruleProgress(for: rule.id, groupID: group.id)
        let over = progress.over || metricValue(for: group) > rule.threshold
        guard over else { return 0 }
        let duration = max(1, Double(rule.durationSeconds))
        return max(0, min(1, progress.elapsed / duration))
    }

    // MARK: - Top row

    private var topRow: some View {
        HStack(spacing: 8) {
            orderHandle
            iconTile
            headline
            HStack(spacing: 1) {
                CardToolButton(systemName: "chevron.up",
                               label: "Move \(rule.title) up",
                               disabled: index == 0,
                               action: onMoveUp)
                CardToolButton(systemName: "chevron.down",
                               label: "Move \(rule.title) down",
                               disabled: index == count - 1,
                               action: onMoveDown)
            }
            CardToolButton(systemName: "xmark",
                           label: "Remove \(rule.title)",
                           disabled: false,
                           hoverColor: Theme.red,
                           hoverBackground: Theme.red.opacity(0.1),
                           action: onRemove)
            Toggle("", isOn: $rule.enabled)
                .toggleStyle(LensSwitchToggleStyle())
                .labelsHidden()
                .accessibilityLabel("Enable \(rule.title)")
        }
    }

    private var orderHandle: some View {
        HStack(spacing: 4) {
            GripDots()
            Text("\(index + 1)")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundColor(Theme.ink2)
                .monospacedDigit()
        }
        .padding(.leading, 3)
        .padding(.trailing, 5)
        .frame(height: 24)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Theme.tint)
        )
        .contentShape(Rectangle())
        .help("Drag to reorder — \(index + 1) runs \(index == 0 ? "first" : "at position \(index + 1)")")
        .accessibilityLabel("Reorder \(rule.title), position \(index + 1) of \(count)")
        .onDrag {
            draggingID = rule.id
            return NSItemProvider(object: rule.id.uuidString as NSString)
        }
    }

    private var iconTile: some View {
        Image(systemName: iconSymbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(Theme.switchKnob)
            .frame(width: 28, height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(LinearGradient(colors: iconGradientColors,
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
            )
            .accessibilityHidden(true)
    }

    private var iconSymbol: String {
        switch rule.iconName.lowercased() {
        case "claude": return "asterisk"
        case "node": return "terminal"
        case "ram": return "memorychip"
        case "chrome": return "globe"
        default: return "cube"
        }
    }

    private var iconGradientColors: [Color] {
        switch rule.iconName.lowercased() {
        case "claude": return [hexColor(0xF97316), hexColor(0xEA580C)]
        case "node": return [hexColor(0x22C55E), hexColor(0x16A34A)]
        case "ram": return [hexColor(0x0A84FF), hexColor(0x7C5CFC)]
        case "chrome": return [hexColor(0x3B82F6), hexColor(0x2563EB)]
        default: return [hexColor(0x64748B), hexColor(0x475569)]
        }
    }

    private func hexColor(_ value: UInt32) -> Color {
        Color(nsColor: NSColor(hex: value))
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(rule.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(rule.enabled ? Theme.ink : Theme.muted)
                .lineLimit(1)
                .truncationMode(.tail)
            statusLine
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusLine: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(rule.enabled ? Theme.green : Theme.muted)
                .frame(width: 6, height: 6)
            Text(statusMainText)
                .lineLimit(1)
                .truncationMode(.tail)
            if let countdown = statusCountdownText {
                Text(countdown)
                    .foregroundColor(Theme.ink2)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .font(.system(size: 10.5))
        .monospacedDigit()
        .foregroundColor(rule.enabled ? Theme.greenInk : Theme.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(statusAccessibilityText)
    }

    // MARK: - Live status

    private var matchingGroup: ProcessGroup? {
        switch rule.target {
        case .any:
            return model.groups.max { metricValue(for: $0) < metricValue(for: $1) }
        case .group(let name):
            return model.groups.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        }
    }

    private func metricValue(for group: ProcessGroup) -> Double {
        switch rule.metric {
        case .cpu: return group.cpuPercent
        case .memoryGB: return group.rssGB
        }
    }

    private var statusMainText: String {
        guard rule.enabled else { return "Off — no automatic action" }
        guard let group = matchingGroup else {
            return "\(targetBaseName) is not running — below threshold"
        }
        let value = metricValue(for: group)
        let progress = model.ruleProgress(for: rule.id, groupID: group.id)
        let over = progress.over || value > rule.threshold
        if over {
            return "\(targetBaseName) is \(formatValue(value)) —"
        }
        return "\(targetBaseName) is \(formatValue(value)) — below threshold"
    }

    private var statusCountdownText: String? {
        guard rule.enabled, let group = matchingGroup else { return nil }
        let value = metricValue(for: group)
        let progress = model.ruleProgress(for: rule.id, groupID: group.id)
        guard progress.over || value > rule.threshold else { return nil }
        return "\(formatElapsed(progress.elapsed)) of \(formatDuration(rule.durationSeconds)) over threshold"
    }

    private var statusAccessibilityText: String {
        if let countdown = statusCountdownText {
            return "\(statusMainText) \(countdown)"
        }
        return statusMainText
    }

    private var targetBaseName: String {
        switch rule.target {
        case .group(let name): return name
        case .any:
            return matchingGroup?.name ?? "Any process"
        }
    }

    private func formatValue(_ value: Double) -> String {
        switch rule.metric {
        case .cpu: return "\(RowFormat.oneDecimal(value))%"
        case .memoryGB: return "\(RowFormat.oneDecimal(value)) GB"
        }
    }

    private func formatElapsed(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        if total >= 60 { return "\(total / 60)m \(total % 60)s" }
        return "\(total)s"
    }

    private func formatDuration(_ seconds: Int) -> String {
        if seconds >= 60 && seconds % 60 == 0 { return "\(seconds / 60)m" }
        if seconds >= 60 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds)s"
    }

    // MARK: - Sentence builder

    private var builder: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                leadLabel("When")
                targetControl
                Text("exceeds")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.muted)
                    .fixedSize()
                thresholdField
                metricControl
                Text("for")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.muted)
                    .fixedSize()
                durationField
                Text("min")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.ink2)
                    .fixedSize()
            }
            HStack(spacing: 5) {
                leadLabel("Then")
                actionSegment
            }
        }
        .padding(.leading, 37)
    }

    private func leadLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .medium, design: .monospaced))
            .kerning(0.8)
            .foregroundColor(Theme.muted)
            .frame(width: 34, alignment: .leading)
            .fixedSize()
    }

    // MARK: Target menu

    private var targetDisplayName: String {
        let raw: String
        switch rule.target {
        case .any: raw = "Any process"
        case .group(let name): raw = "\(name) group"
        }
        if raw.count > 22 {
            return String(raw.prefix(21)) + "…"
        }
        return raw
    }

    private var knownTargetNames: [String] {
        var names: [String] = []
        func appendIfNew(_ name: String) {
            guard !names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return }
            names.append(name)
        }
        for group in model.groups { appendIfNew(group.name) }
        for preset in ["Claude", "node", "Google Chrome"] { appendIfNew(preset) }
        if case .group(let current) = rule.target { appendIfNew(current) }
        return names
    }

    @ViewBuilder
    private var targetControl: some View {
        if editingCustomTarget {
            customTargetField
        } else {
            Menu {
                menuChoice("Any process", selected: isTarget(.any)) { rule.target = .any }
                Divider()
                ForEach(knownTargetNames, id: \.self) { name in
                    menuChoice("\(name) group", selected: isTargetGroup(name)) {
                        rule.target = .group(name)
                    }
                }
                Divider()
                Button("Custom…") {
                    if case .group(let current) = rule.target {
                        customTargetText = current
                    } else {
                        customTargetText = ""
                    }
                    editingCustomTarget = true
                }
            } label: {
                HStack(spacing: 3) {
                    Text(targetDisplayName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Theme.ink)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(Theme.muted)
                }
                .padding(.horizontal, 7)
                .frame(height: 25)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(targetHover ? Theme.cardHover : Theme.tint)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(targetHover ? Theme.lineStrong : Color.clear, lineWidth: 1)
                )
                .contentShape(Rectangle())
                .onHover { targetHover = $0 }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Target for \(rule.title): \(targetDisplayName)")
        }
    }

    private func isTarget(_ target: RuleTarget) -> Bool {
        rule.target == target
    }

    private func isTargetGroup(_ name: String) -> Bool {
        if case .group(let current) = rule.target {
            return current.caseInsensitiveCompare(name) == .orderedSame
        }
        return false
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

    private var customTargetField: some View {
        HStack(spacing: 3) {
            TextField("Group name", text: $customTargetText)
                .textFieldStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.ink)
                .frame(width: 96)
                .focused($customTargetFocused)
                .onSubmit(commitCustomTarget)
                .onExitCommand { editingCustomTarget = false }
                .accessibilityLabel("Custom group name")
            Button(action: commitCustomTarget) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(Theme.blueInk)
                    .frame(width: 22, height: 25)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Set custom target")
            Button {
                editingCustomTarget = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(Theme.muted)
                    .frame(width: 18, height: 25)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel custom target")
        }
        .padding(.horizontal, 7)
        .frame(height: 25)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Theme.tint)
        )
        .onAppear { customTargetFocused = true }
    }

    private func commitCustomTarget() {
        let trimmed = customTargetText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            rule.target = .group(trimmed)
        }
        editingCustomTarget = false
    }

    // MARK: Threshold / metric / duration

    private var thresholdBinding: Binding<Double> {
        Binding(
            get: { rule.threshold },
            set: { newValue in
                guard newValue.isFinite else { return }
                let upper = rule.metric == .cpu ? 100.0 : 1024.0
                rule.threshold = min(max(newValue, 0.1), upper)
            }
        )
    }

    private var thresholdField: some View {
        TextField("", value: thresholdBinding, format: .number.precision(.fractionLength(0...1)))
            .textFieldStyle(.plain)
            .multilineTextAlignment(.center)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundColor(Theme.ink)
            .frame(width: 40, height: 25)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Theme.tint)
            )
            .accessibilityLabel(rule.metric == .cpu ? "CPU threshold percent" : "Memory threshold gigabytes")
    }

    private var metricControl: some View {
        Menu {
            menuChoice("% CPU", selected: rule.metric == .cpu) {
                rule.metric = .cpu
                rule.threshold = min(rule.threshold, 100)
            }
            menuChoice("GB RAM", selected: rule.metric == .memoryGB) {
                rule.metric = .memoryGB
            }
        } label: {
            HStack(spacing: 2) {
                Text(rule.metric == .cpu ? "% CPU" : "GB RAM")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.ink2)
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundColor(Theme.muted)
            }
            .padding(.horizontal, 2)
            .frame(height: 25)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(metricHover ? Theme.tint : Color.clear)
            )
            .contentShape(Rectangle())
            .onHover { metricHover = $0 }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Metric: \(rule.metric == .cpu ? "percent CPU" : "gigabytes RAM")")
    }

    private var durationMinutesBinding: Binding<Int> {
        Binding(
            get: { max(1, Int((Double(rule.durationSeconds) / 60).rounded())) },
            set: { minutes in
                let clamped = min(max(minutes, 1), 24 * 60)
                rule.durationSeconds = clamped * 60
            }
        )
    }

    private var durationField: some View {
        TextField("", value: durationMinutesBinding, format: .number)
            .textFieldStyle(.plain)
            .multilineTextAlignment(.center)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundColor(Theme.ink)
            .frame(width: 36, height: 25)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Theme.tint)
            )
            .accessibilityLabel("Duration minutes")
    }

    // MARK: Action segmented control

    private var actionSegment: some View {
        HStack(spacing: 0) {
            actionButton(.notify, title: "Notify")
            actionButton(.freeze, title: "Freeze")
            actionButton(.kill, title: "Kill")
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.tint)
        )
        .frame(height: 26)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Action for \(rule.title)")
    }

    private func actionButton(_ action: RuleAction, title: String) -> some View {
        let isOn = rule.action == action
        let tint: Color
        if isOn {
            tint = action == .kill ? Theme.redInk : Theme.blueInk
        } else {
            tint = Theme.ink2
        }
        return Button {
            rule.action = action
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(tint)
                .padding(.horizontal, 9)
                .frame(minHeight: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isOn ? Theme.segOn : Color.clear)
                        .shadow(color: isOn ? Theme.segOnShadow : Color.clear,
                                radius: 1.5, x: 0, y: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) action")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Helper views

private struct GripDots: View {
    var body: some View {
        VStack(spacing: 2.5) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 2.5) {
                    Circle().fill(Theme.muted).frame(width: 3, height: 3)
                    Circle().fill(Theme.muted).frame(width: 3, height: 3)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct CardToolButton: View {
    let systemName: String
    let label: String
    let disabled: Bool
    var hoverColor: Color = Theme.ink
    var hoverBackground: Color = Theme.tint
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundColor(hovering && !disabled ? hoverColor : Theme.muted)
                .frame(width: 22, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hovering && !disabled ? hoverBackground : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.3 : 1)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct LensSwitchToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.wrappedValue = !configuration.isOn.wrappedValue
        } label: {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(configuration.isOn ? Theme.green : Theme.switchOff)
                    .frame(width: 36, height: 22)
                Circle()
                    .fill(Theme.switchKnob)
                    .frame(width: 18, height: 18)
                    .shadow(color: Theme.segOnShadow, radius: 1, x: 0, y: 1)
                    .padding(2)
            }
            .animation(.easeOut(duration: 0.16), value: configuration.isOn.wrappedValue)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct RuleDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var draggingID: UUID?
    @Binding var dropTargetID: UUID?
    let onMove: (UUID, UUID, Bool) -> Void

    func dropEntered(info: DropInfo) {
        guard let dragging = draggingID, dragging != targetID else { return }
        dropTargetID = targetID
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard let dragging = draggingID, dragging != targetID else {
            return DropProposal(operation: .forbidden)
        }
        dropTargetID = targetID
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if dropTargetID == targetID { dropTargetID = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        let after = info.location.y > 46
        if let dragging = draggingID, dragging != targetID {
            onMove(dragging, targetID, after)
            draggingID = nil
            dropTargetID = nil
            return true
        }
        guard let provider = info.itemProviders(for: [UTType.text]).first else {
            dropTargetID = nil
            return false
        }
        let targetID = self.targetID
        let move = self.onMove
        let draggingBinding = $draggingID
        let dropBinding = $dropTargetID
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let raw = object as? NSString,
                  let uuid = UUID(uuidString: raw as String) else { return }
            DispatchQueue.main.async {
                move(uuid, targetID, after)
                draggingBinding.wrappedValue = nil
                dropBinding.wrappedValue = nil
            }
        }
        return true
    }
}
