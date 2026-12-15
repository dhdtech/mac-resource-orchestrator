import SwiftUI
import AppKit
import OrchestratorCore

@MainActor
struct MainPopoverView: View {
    @ObservedObject var model: AppModel
    @State private var containersSectionOpen = true

    private var memoryFraction: Double {
        guard model.snapshot.totalMemoryGB > 0 else { return 0 }
        return model.snapshot.usedMemoryGB / model.snapshot.totalMemoryGB
    }

    private var memoryPercentText: String {
        "\(Int((memoryFraction * 100).rounded()))%"
    }

    private var firstEnabledRule: Rule? {
        model.rules.first { $0.enabled }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                header
                controls
                ruleStrip
                containersSection
                processList
                footer
            }
            if let toast = model.toast {
                toastView(toast)
                    .padding(.bottom, 48)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: 848)
        .frame(minHeight: 620, alignment: .top)
        .background(.ultraThinMaterial)
        .background(Theme.panel)
        .animation(.easeOut(duration: 0.18), value: model.toast)
        .sheet(isPresented: Binding(
            get: { model.detailPid != nil },
            set: { if !$0 { model.closeDetails() } }
        )) {
            if let pid = model.detailPid {
                ProcessDetailView(model: model, pid: pid)
            }
        }
        .onAppear { model.start() }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 12) {
            HStack {
                HStack(spacing: 8) {
                    brandMark
                    HStack(spacing: 3) {
                        Text("Mac Resource")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Theme.ink)
                        Text("Orchestrator")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(Theme.muted)
                    }
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
                pinButton
            }
            HStack(spacing: 10) {
                GaugeView(title: "CPU",
                          value: "\(model.snapshot.coreCount) cores",
                          sub: "load \(RowFormat.oneDecimal(model.snapshot.loadAverage))",
                          fraction: model.snapshot.cpuPercent / 100,
                          percentText: "\(Int(model.snapshot.cpuPercent.rounded()))%",
                          gradientColors: [Theme.cpuStat, Theme.red])
                GaugeView(title: "Memory",
                          value: "\(RowFormat.oneDecimal(model.snapshot.usedMemoryGB)) GB",
                          sub: "of \(RowFormat.zeroDecimal(model.snapshot.totalMemoryGB)) GB",
                          fraction: memoryFraction,
                          percentText: memoryPercentText,
                          gradientColors: [Theme.blue, Theme.blueInk])
            }
        }
        .padding(.top, 16)
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
    }

    private var brandMark: some View {
        AppMarkView(size: 22)
    }

    private var pinButton: some View {
        Button {
            AppDelegate.shared?.showPanel()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "pin")
                    .font(.system(size: 11, weight: .medium))
                Text("Pin")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundColor(Theme.ink2)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.card.opacity(0.72))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Theme.line, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Pin panel")
        .accessibilityLabel("Pin panel")
    }

    // MARK: - Controls

    private var controls: some View {
        HStack {
            sortControl
            Spacer(minLength: 0)
            Text("\(model.snapshot.processes.count) processes · \(model.groupRows.count) groups")
                .font(.system(size: 11))
                .foregroundColor(Theme.muted)
                .monospacedDigit()
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    private var sortControl: some View {
        HStack(spacing: 0) {
            sortButton(title: "CPU ↓", key: .cpu, activeColor: Theme.cpuStat)
            sortButton(title: "Memory", key: .memory, activeColor: Theme.blueInk)
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.tint)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sort by")
    }

    private func sortButton(title: String, key: SortKey, activeColor: Color) -> some View {
        let isOn = model.sortKey == key
        return Button {
            model.sortKey = key
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(isOn ? activeColor : Theme.ink2)
                .padding(.horizontal, 12)
                .frame(minHeight: 24)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isOn ? Theme.card : Color.clear)
                        .shadow(color: isOn ? Color.black.opacity(0.12) : Color.clear,
                                radius: 1.5, x: 0, y: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sort by \(key == .cpu ? "CPU" : "Memory")")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Armed rule strip

    @ViewBuilder
    private var ruleStrip: some View {
        if let rule = firstEnabledRule {
            HStack(spacing: 8) {
                PulseDot()
                ruleSummary(rule)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text("ARMED")
                    .font(.system(size: 10, weight: .semibold))
                    .kerning(0.4)
                    .foregroundColor(Theme.greenInk)
                    .fixedSize()
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.ruleBg, Theme.ruleBg.opacity(0.3)],
                                         startPoint: .leading,
                                         endPoint: .trailing))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Theme.green.opacity(0.22), lineWidth: 1)
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            .accessibilityElement(children: .combine)
        } else {
            HStack(spacing: 8) {
                Image(systemName: "shield")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.muted)
                Text("No rules armed")
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.muted)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.card.opacity(0.5))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Theme.line, lineWidth: 1)
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
    }

    private func ruleSummary(_ rule: Rule) -> Text {
        let target: String
        switch rule.target {
        case .group(let name): target = name
        case .any: target = "Any group"
        }
        let metric: String
        switch rule.metric {
        case .cpu: metric = "\(RowFormat.compact(rule.threshold))% CPU"
        case .memoryGB: metric = "\(RowFormat.compact(rule.threshold)) GB"
        }
        let action: String
        switch rule.action {
        case .notify: action = "Notify"
        case .freeze: action = "Freeze"
        case .kill: action = "Kill"
        }
        return Text(target).fontWeight(.semibold).foregroundColor(Theme.ruleInk)
            + Text(" > \(metric) for \(durationText(rule.durationSeconds)) ")
                .foregroundColor(Theme.ruleInk)
            + Text("→ ")
                .foregroundColor(Theme.ruleInk.opacity(0.6))
            + Text(action)
                .foregroundColor(Theme.ruleInk)
    }

    private func durationText(_ seconds: Int) -> String {
        if seconds >= 60 && seconds % 60 == 0 { return "\(seconds / 60) min" }
        return "\(seconds)s"
    }

    // MARK: - Containers

    private var showsStandaloneContainers: Bool {
        !model.containers.isEmpty && model.runtimeContainerGroup == nil
    }

    @ViewBuilder
    private var containersSection: some View {
        if showsStandaloneContainers {
            ContainerSectionView(model: model, isOpen: $containersSectionOpen)
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
        }
    }

    private var processListHeight: CGFloat {
        guard showsStandaloneContainers else { return 352 }
        return max(120, 352 - (containersSectionOpen ? 186 : 38))
    }

    // MARK: - Process list

    private var processList: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 7) {
                if model.groupRows.isEmpty {
                    Text("Sampling processes…")
                        .font(.system(size: 11.5))
                        .foregroundColor(Theme.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                } else {
                    ForEach(model.groupRows) { row in
                        GroupCardView(model: model,
                                      row: row,
                                      attachedContainers: attachedContainers(for: row.group))
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
        }
        .frame(height: processListHeight)
        .clipped()
    }

    private func attachedContainers(for group: ProcessGroup) -> [ContainerSample] {
        guard let runtime = model.runtimeContainerGroup, runtime.id == group.id else { return [] }
        return model.containers
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 2) {
            FooterRulesButton(armedCount: model.armedRuleCount) {
                openSettings(.rules)
            }
            HStack(spacing: 4) {
                Image(systemName: "info.circle")
                    .font(.system(size: 10.5, weight: .medium))
                Text("Details")
                    .font(.system(size: 10.5))
            }
            .foregroundColor(Theme.muted)
            .padding(.leading, 6)
            .help("Click ⓘ on any process row for executable path, command line and parent chain")
            .accessibilityLabel("Process details: click the info icon on any process row")
            Spacer(minLength: 0)
            FooterStartupButton {
                openSettings(.general)
            }
            FooterIconButton(systemName: "gearshape", label: "Settings") {
                openSettings(.general)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.card.opacity(0.55))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.line)
                .frame(height: 1)
        }
    }

    private func openSettings(_ pane: SettingsPane) {
        model.pane = pane
        AppDelegate.shared?.showSettings(pane: pane)
    }

    // MARK: - Toast

    private func toastView(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundColor(.white)
            .lineLimit(1)
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.black.opacity(0.88))
            )
            .shadow(color: Color.black.opacity(0.35), radius: 10, x: 0, y: 4)
            .padding(.horizontal, 16)
    }
}

@MainActor
struct GroupCardView: View {
    @ObservedObject var model: AppModel
    let row: GroupRowModel
    var attachedContainers: [ContainerSample] = []

    private var group: ProcessGroup { row.group }
    private var isExpandable: Bool { !row.sortedChildren.isEmpty || !attachedContainers.isEmpty }
    private var isExpanded: Bool { isExpandable && model.expanded.contains(group.id) }
    private var showAll: Bool { model.showAllChildren.contains(group.id) }
    private var visibleChildren: [ChildRowModel] {
        showAll ? row.sortedChildren : Array(row.sortedChildren.prefix(8))
    }
    private var hiddenCount: Int {
        max(0, row.sortedChildren.count - visibleChildren.count)
    }

    var body: some View {
        VStack(spacing: 0) {
            if isExpandable {
                GroupRowView(group: group,
                             shareBars: row.shareBars,
                             isExpanded: isExpanded,
                             canAct: row.canAct,
                             onToggleExpand: toggleExpanded,
                             onToggleFreeze: { model.toggleGroupFreeze(group) },
                             onKillAll: { model.killGroup(group) },
                             onShowDetails: {
                                 model.showDetails(pid: group.root.pid,
                                                   context: "Root process of group \(group.name)")
                             },
                             onCopy: { text, message in
                                 model.copyToClipboard(text, toast: message)
                             })
                if isExpanded {
                    LazyVStack(spacing: 0) {
                        ForEach(visibleChildren) { child in
                            ChildRowView(sample: child.sample,
                                         canAct: child.canAct,
                                         onToggleFreeze: { model.toggleFreeze(child.sample) },
                                         onKill: { model.kill(child.sample) },
                                         onShowDetails: {
                                             model.showDetails(pid: child.sample.pid,
                                                               context: "Member of group \(group.name)")
                                         },
                                         onCopy: { text, message in
                                             model.copyToClipboard(text, toast: message)
                                         })
                        }
                    }
                    if hiddenCount > 0 {
                        ShowMoreButton(title: "Show \(hiddenCount) more") {
                            model.showAllChildren.insert(group.id)
                        }
                    }
                    ForEach(attachedContainers) { container in
                        ContainerRowView(model: model, container: container, embedded: true)
                    }
                }
            } else {
                ProcessRowView(sample: group.root,
                               canAct: row.canAct,
                               onToggleFreeze: { model.toggleFreeze(group.root) },
                               onKill: { model.kill(group.root) },
                               onShowDetails: {
                                   model.showDetails(pid: group.root.pid,
                                                     context: "Process · group \(group.name)")
                               },
                               onCopy: { text, message in
                                   model.copyToClipboard(text, toast: message)
                               })
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Theme.line.opacity(0.5), lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .shadow(color: Color.black.opacity(0.07), radius: 1.5, x: 0, y: 1)
    }

    private func toggleExpanded() {
        if model.expanded.contains(group.id) {
            model.expanded.remove(group.id)
        } else {
            model.expanded.insert(group.id)
        }
    }
}

private struct PulseDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animate = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Theme.green.opacity(0.22))
                .frame(width: 13, height: 13)
                .scaleEffect(animate ? 1.25 : 0.85)
                .opacity(animate ? 0.35 : 0.85)
            Circle()
                .fill(Theme.greenInk)
                .frame(width: 7, height: 7)
        }
        .frame(width: 13, height: 13)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                animate = true
            }
        }
        .accessibilityHidden(true)
    }
}

private struct FooterRulesButton: View {
    let armedCount: Int
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "shield")
                    .font(.system(size: 12, weight: .medium))
                Text("Rules")
                    .font(.system(size: 11.5, weight: .medium))
                if armedCount > 0 {
                    Text("\(armedCount) armed")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(Theme.greenInk)
                }
            }
            .foregroundColor(hovering ? Theme.ink : Theme.ink2)
            .padding(.horizontal, 8)
            .frame(minHeight: 24)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hovering ? Theme.tint : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Open Rules settings")
        .accessibilityLabel("Rules, \(armedCount) armed")
    }
}

private struct FooterStartupButton: View {
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Theme.greenInk)
                    .frame(width: 6, height: 6)
                Text("Startup on")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundColor(hovering ? Theme.ink : Theme.ink2)
            .padding(.horizontal, 8)
            .frame(minHeight: 24)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hovering ? Theme.tint : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Open General settings")
        .accessibilityLabel("Startup on, opens General settings")
    }
}

private struct FooterIconButton: View {
    let systemName: String
    let label: String
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(hovering ? Theme.ink : Theme.ink2)
                .frame(width: 26, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(hovering ? Theme.tint : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}
