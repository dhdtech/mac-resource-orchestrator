import SwiftUI
import Foundation
import OrchestratorCore

enum ContainerFormat {
    static func rss(_ bytes: UInt64) -> String {
        if bytes >= 1_073_741_824 {
            return String(format: "%.1f GB", Double(bytes) / 1_073_741_824)
        }
        if bytes >= 1_048_576 {
            return String(format: "%.0f MB", Double(bytes) / 1_048_576)
        }
        return String(format: "%.0f KB", Double(bytes) / 1_024)
    }

    /// Compact elapsed-time label: "up 2h 15m" while running, "exited 5m ago"
    /// once stopped (or "started X ago" when no finish timestamp is known).
    static func uptime(_ container: ContainerSample, now: Date = Date()) -> String? {
        if container.isRunning {
            guard let interval = container.uptime(at: now) else { return nil }
            return "up \(DurationFormat.short(interval))"
        }
        if let stopped = container.stoppedFor(at: now) {
            return "exited \(DurationFormat.short(stopped)) ago"
        }
        guard let interval = container.uptime(at: now) else { return nil }
        return "started \(DurationFormat.short(interval)) ago"
    }
}

struct ContainerTile: View {
    let name: String

    private var initial: String {
        guard let first = name.trimmingCharacters(in: .whitespaces).first else { return "?" }
        return String(first).uppercased()
    }

    private var paletteColors: [Color] {
        let palette: [[Color]] = [
            [Theme.blue, Theme.blueInk],
            [Theme.green, Theme.greenInk],
            [Theme.cpuStat, Theme.red],
            [Theme.red, Theme.redInk],
            [Theme.ink2, Theme.ink],
            [Theme.muted, Theme.ink2]
        ]
        var hash: UInt64 = 5381
        for scalar in name.unicodeScalars {
            hash = ((hash << 5) &+ hash) &+ UInt64(scalar.value)
        }
        return palette[Int(hash % UInt64(palette.count))]
    }

    var body: some View {
        Text(initial)
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(.white)
            .frame(width: 30, height: 30)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: paletteColors,
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
            )
            .accessibilityHidden(true)
    }
}

struct ContainerSectionView: View {
    @ObservedObject var model: AppModel
    @Binding var isOpen: Bool

    private var count: Int { model.containers.count }
    private var runningCount: Int { model.containers.filter(\.isRunning).count }

    var body: some View {
        VStack(spacing: 6) {
            header
            if isOpen {
                RowSortControl(model: model)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                ScrollView(.vertical) {
                    ContainerGroupsListView(model: model, containers: model.containers)
                        .padding(.bottom, 2)
                }
                .frame(maxHeight: 196)
                .clipped()
            }
        }
    }

    private var header: some View {
        Button {
            isOpen.toggle()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundColor(Theme.muted)
                    .rotationEffect(.degrees(isOpen ? 0 : -90))
                    .animation(.easeInOut(duration: 0.14), value: isOpen)
                    .fixedSize()
                Image(systemName: "shippingbox")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.ink2)
                Text("Containers (\(count))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.ink)
                Spacer(minLength: 4)
                Text(runningCount == count
                     ? "Docker · \(runningCount) running"
                     : "Docker · \(runningCount) running · \(count) total")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(Theme.muted)
                    .monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isOpen ? "Hide containers" : "Show containers")
        .accessibilityLabel("Containers, \(runningCount) running, \(count) total")
        .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
    }
}

/// Grouped container list used both in the standalone Containers section and
/// inside the expanded Docker runtime process group.
struct ContainerGroupsListView: View {
    @ObservedObject var model: AppModel
    let containers: [ContainerSample]
    @State private var pendingProjectKill: String?

    private var groups: [ContainerGroup] {
        ContainerGrouping.groups(from: containers,
                                 sortedBy: model.sortKey,
                                 ascending: model.sortAscending)
    }

    var body: some View {
        VStack(spacing: 6) {
            ForEach(groups) { group in
                ContainerProjectCardView(model: model, group: group) { project in
                    pendingProjectKill = project
                }
            }
        }
        .alert("Kill project \(pendingProjectKill ?? "")?",
               isPresented: Binding(
                   get: { pendingProjectKill != nil },
                   set: { if !$0 { pendingProjectKill = nil } }
               )) {
            Button("Cancel", role: .cancel) {
                pendingProjectKill = nil
            }
            Button("Kill Project", role: .destructive) {
                if let project = pendingProjectKill {
                    model.killProject(project)
                }
                pendingProjectKill = nil
            }
        } message: {
            Text("Stops and removes all containers in this project, its networks and named volumes, and images used only by this project. Images shared with other containers are kept.")
        }
    }
}

struct ContainerProjectCardView: View {
    @ObservedObject var model: AppModel
    let group: ContainerGroup
    let onRequestKill: (String) -> Void

    @State private var hoveringHeader = false

    private var isExpanded: Bool {
        model.expandedContainerProjects.contains(group.id)
    }

    private var isPruning: Bool {
        guard let project = group.project else { return false }
        return model.pruningProjects.contains(project)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if isExpanded {
                ForEach(group.containers) { container in
                    ContainerRowView(model: model, container: container, embedded: true)
                }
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

    private var header: some View {
        HStack(spacing: RowMetrics.gap) {
            Button {
                model.toggleContainerProject(group)
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundColor(Theme.muted)
                        .rotationEffect(.degrees(isExpanded ? 0 : -90))
                        .animation(.easeInOut(duration: 0.14), value: isExpanded)
                        .fixedSize()
                    Image(systemName: group.isUngrouped ? "shippingbox" : "folder.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(group.isUngrouped ? Theme.muted : Theme.blueInk)
                        .frame(width: 16, height: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(group.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(group.isUngrouped ? Theme.muted : Theme.ink)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Text("\(group.containers.count)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundColor(Theme.ink2)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Theme.tint)
                                )
                                .fixedSize()
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(isExpanded ? "Collapse \(group.title)" : "Expand \(group.title)")
            .accessibilityLabel("\(group.title), \(group.containers.count) containers, \(RowFormat.oneDecimal(group.cpuPercent))% CPU, \(RowFormat.gb(group.memGB)) GB RAM, \(group.elapsed().map { DurationFormat.short($0) } ?? "unknown") oldest")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")

            StatCell(label: "CPU",
                     value: RowFormat.oneDecimal(group.cpuPercent),
                     unit: "%",
                     valueColor: cpuStatColor(group.cpuPercent),
                     weight: .semibold,
                     width: RowMetrics.cpuWidth,
                     fontSize: 12)
            StatCell(label: "RAM",
                     value: RowFormat.gb(group.memGB),
                     unit: "GB",
                     valueColor: Theme.ramStat,
                     weight: .medium,
                     width: RowMetrics.ramWidth,
                     fontSize: 12)
            StatCell(label: "TIME",
                     value: group.elapsed().map { DurationFormat.short($0) } ?? "—",
                     unit: "",
                     valueColor: Theme.ink2,
                     weight: .medium,
                     width: RowMetrics.timeWidth,
                     fontSize: 11.5)

            HStack(spacing: 4) {
                if let project = group.project {
                    if isPruning {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 26, height: 26)
                            .help("Pruning project \(project)…")
                            .accessibilityLabel("Pruning project \(project)")
                    } else {
                        RowIconButton(systemName: "trash",
                                      baseColor: Theme.red,
                                      hoverColor: Theme.redInk,
                                      hoverBackground: Theme.red.opacity(0.12),
                                      accessibilityLabel: "Kill project \(project)",
                                      action: { onRequestKill(project) },
                                      tooltip: "Kill project (containers, networks, volumes, exclusive images)")
                    }
                }
            }
            .frame(width: RowMetrics.actionsWidth, alignment: .trailing)
        }
        .padding(.vertical, 8)
        .padding(.leading, 11)
        .padding(.trailing, 10)
        .background(hoveringHeader ? Theme.tint : Color.clear)
        .onHover { hoveringHeader = $0 }
    }
}

struct ContainerRowView: View {
    @ObservedObject var model: AppModel
    let container: ContainerSample
    var embedded: Bool = false

    @State private var hovering = false

    private var isExpandable: Bool { !container.processes.isEmpty }
    private var isExpanded: Bool { isExpandable && model.expandedContainers.contains(container.id) }
    private var subtitle: String {
        var parts: [String] = []
        if let uptime = ContainerFormat.uptime(container) { parts.append(uptime) }
        let base = container.command.isEmpty ? container.image : container.command
        if !base.isEmpty { parts.append(base) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    var body: some View {
        if embedded {
            content
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Theme.line)
                        .frame(height: 1)
                }
        } else {
            content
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
    }

    private var content: some View {
        VStack(spacing: 0) {
            row
            if isExpanded {
                ForEach(container.processes) { process in
                    ContainerProcessRow(process: process) { text, message in
                        model.copyToClipboard(text, toast: message)
                    }
                }
            }
        }
    }

    private var row: some View {
        HStack(spacing: RowMetrics.gap) {
            HStack(spacing: 9) {
                ContainerTile(name: container.name)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(container.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Theme.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if container.isRunning, let interval = container.uptime(at: Date()) {
                            UptimeBadge(interval: interval)
                        }
                        if container.isPaused {
                            Text("PAUSED")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .kerning(0.4)
                                .foregroundColor(Theme.blueInk)
                                .fixedSize()
                        } else if !container.isRunning {
                            Text("STOPPED")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .kerning(0.4)
                                .foregroundColor(Theme.muted)
                                .fixedSize()
                        }
                        if isExpandable {
                            Text("\(container.processes.count)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundColor(Theme.ink2)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Theme.tint)
                                )
                                .fixedSize()
                        }
                    }
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10, weight: .regular, design: .monospaced))
                            .foregroundColor(Theme.muted)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(subtitle)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(container.name), \(RowFormat.oneDecimal(container.cpuPercent))% CPU, \(RowFormat.gb(container.memGB)) GB RAM\(container.isPaused ? ", paused" : (!container.isRunning ? ", stopped" : ""))")
                if isExpandable {
                    Button {
                        toggleExpanded()
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(Theme.muted)
                            .frame(width: 22, height: 22)
                            .rotationEffect(.degrees(isExpanded ? 0 : -90))
                            .animation(.easeInOut(duration: 0.14), value: isExpanded)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(isExpanded ? "Hide processes in \(container.name)" : "Show processes in \(container.name)")
                    .accessibilityLabel(isExpanded ? "Hide processes in \(container.name)" : "Show processes in \(container.name)")
                    .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            StatCell(label: "CPU",
                     value: RowFormat.oneDecimal(container.cpuPercent),
                     unit: "%",
                     valueColor: cpuStatColor(container.cpuPercent),
                     weight: .semibold,
                     width: RowMetrics.cpuWidth,
                     fontSize: 12)
            StatCell(label: "RAM",
                     value: RowFormat.gb(container.memGB),
                     unit: "GB",
                     valueColor: Theme.ramStat,
                     weight: .medium,
                     width: RowMetrics.ramWidth,
                     fontSize: 12)
            StatCell(label: "TIME",
                     value: container.elapsed().map { DurationFormat.short($0) } ?? "—",
                     unit: "",
                     valueColor: Theme.ink2,
                     weight: .medium,
                     width: RowMetrics.timeWidth,
                     fontSize: 11.5)

            HStack(spacing: 4) {
                RowIconButton(systemName: "doc.on.doc",
                              baseColor: Theme.muted,
                              hoverColor: Theme.blue,
                              hoverBackground: Theme.blue.opacity(0.1),
                              accessibilityLabel: "Copy container \(container.name) command",
                              action: {
                                  model.copyToClipboard(container.command, toast: "Copied command")
                              })
                RowIconButton(systemName: container.isPaused ? "play.fill" : "pause.fill",
                              baseColor: Theme.cpuStat,
                              hoverColor: Theme.cpuStat,
                              hoverBackground: Theme.cpuStat.opacity(0.12),
                              accessibilityLabel: container.isPaused
                                ? "Resume container \(container.name)"
                                : "Pause container \(container.name)",
                              action: { model.toggleContainerPause(container) })
                RowIconButton(systemName: "xmark",
                              baseColor: Theme.red,
                              hoverColor: Theme.redInk,
                              hoverBackground: Theme.red.opacity(0.12),
                              accessibilityLabel: "Stop container \(container.name)",
                              action: { model.stopContainer(container) },
                              tooltip: "Stop container (docker kill)")
            }
            .frame(width: RowMetrics.actionsWidth, alignment: .trailing)
        }
        .padding(.vertical, 9)
        .padding(.leading, embedded ? RowMetrics.childIndent : 11)
        .padding(.trailing, 10)
        .background(hovering ? Theme.tint : Color.clear)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Copy Command") {
                model.copyToClipboard(container.command, toast: "Copied command")
            }
            .disabled(container.command.isEmpty)
            Button("Copy Container ID") {
                model.copyToClipboard(container.id, toast: "Copied container ID")
            }
            .disabled(container.id.isEmpty)
        }
    }

    private func toggleExpanded() {
        if model.expandedContainers.contains(container.id) {
            model.expandedContainers.remove(container.id)
        } else {
            model.expandedContainers.insert(container.id)
        }
    }
}

struct ContainerProcessRow: View {
    let process: ContainerProcess
    let onCopy: (String, String) -> Void

    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text("pid \(process.pid)")
                .font(.system(size: 10, weight: .regular, design: .monospaced))
                .foregroundColor(Theme.muted)
                .frame(width: 86, alignment: .leading)
                .lineLimit(1)
                .fixedSize(horizontal: false, vertical: true)
            Text(ContainerFormat.rss(process.rssBytes))
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(Theme.ramStat)
                .frame(width: 64, alignment: .trailing)
                .lineLimit(1)
                .fixedSize(horizontal: false, vertical: true)
            Text(process.command.isEmpty ? "—" : process.command)
                .font(.system(size: 11, weight: .regular, design: .monospaced))
                .foregroundColor(Theme.ink)
                .lineLimit(2)
                .truncationMode(.tail)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .help(process.command)
                .frame(maxWidth: .infinity, alignment: .leading)
            RowIconButton(systemName: "doc.on.doc",
                          baseColor: Theme.muted,
                          hoverColor: Theme.blue,
                          hoverBackground: Theme.blue.opacity(0.1),
                          accessibilityLabel: "Copy command for pid \(process.pid)",
                          action: { onCopy(process.command, "Copied command") })
                .disabled(process.command.isEmpty)
        }
        .padding(.vertical, 6)
        .padding(.leading, RowMetrics.childIndent)
        .padding(.trailing, 10)
        .background(hovering ? Theme.tint : Color.clear)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.line)
                .frame(height: 1)
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("pid \(process.pid), \(ContainerFormat.rss(process.rssBytes)), \(process.command)")
        .contextMenu {
            Button("Copy Command") {
                onCopy(process.command, "Copied command")
            }
            .disabled(process.command.isEmpty)
            Button("Copy PID") {
                onCopy(String(process.pid), "Copied PID")
            }
        }
    }
}
