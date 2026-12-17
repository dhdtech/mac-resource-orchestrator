import SwiftUI
import Foundation
import OrchestratorCore

enum RowFormat {
    private static func fixed(_ value: Double, decimals: Int) -> String {
        guard value.isFinite else { return "0" }
        let scale = pow(10.0, Double(decimals))
        let scaled = (value * scale).rounded()
        guard scaled.magnitude < 1e15 else { return String(format: "%.\(decimals)f", value) }
        let n = Int64(scaled)
        let sign = n < 0 ? "-" : ""
        let a = UInt64(n.magnitude)
        if decimals == 0 { return "\(sign)\(a)" }
        let unit = UInt64(scale)
        let whole = a / unit
        let frac = a % unit
        var fracText = "\(frac)"
        if fracText.count < decimals {
            fracText = String(repeating: "0", count: decimals - fracText.count) + fracText
        }
        return "\(sign)\(whole).\(fracText)"
    }

    static func oneDecimal(_ value: Double) -> String {
        fixed(value, decimals: 1)
    }

    static func zeroDecimal(_ value: Double) -> String {
        fixed(value, decimals: 0)
    }

    static func compact(_ value: Double) -> String {
        if value == value.rounded() { return fixed(value, decimals: 0) }
        return fixed(value, decimals: 1)
    }

    static func gb(_ value: Double) -> String {
        if value > 0 && value < 1 { return fixed(value, decimals: 2) }
        return fixed(value, decimals: 1)
    }
}

enum RowMetrics {
    static let cpuWidth: CGFloat = 46
    static let ramWidth: CGFloat = 56
    static let timeWidth: CGFloat = 56
    static let actionsWidth: CGFloat = 86
    static let gap: CGFloat = 8
    static let childIndent: CGFloat = 50
}

enum UptimeStyle {
    static let longRunningThreshold: TimeInterval = 24 * 3600
    static let veryLongRunningThreshold: TimeInterval = 7 * 24 * 3600

    static func isLongRunning(_ interval: TimeInterval?) -> Bool {
        guard let interval else { return false }
        return interval >= longRunningThreshold
    }

    static func color(_ interval: TimeInterval) -> Color {
        if interval >= veryLongRunningThreshold { return Theme.cpuHot }
        if interval >= longRunningThreshold { return Theme.cpuStat }
        return Theme.ink2
    }
}

func processSubtitleText(_ sample: ProcessSample, now: Date = Date()) -> String {
    var parts = ["pid \(sample.pid)"]
    if let uptime = sample.uptime(at: now) {
        parts.append(DurationFormat.short(uptime))
    }
    if !sample.commandLine.isEmpty {
        parts.append(sample.commandLine)
    }
    return parts.joined(separator: " · ")
}

struct UptimeBadge: View {
    let interval: TimeInterval

    var body: some View {
        let text = DurationFormat.short(interval)
        let tint = UptimeStyle.color(interval)
        Text(text)
            .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
            .kerning(0.3)
            .foregroundColor(tint)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(tint.opacity(0.14))
            )
            .fixedSize()
            .help("Running for \(text)")
            .accessibilityLabel("Running for \(text)")
    }
}

@ViewBuilder
func uptimeBadge(for sample: ProcessSample, now: Date = Date()) -> some View {
    if let interval = sample.uptime(at: now) {
        UptimeBadge(interval: interval)
    }
}

func cpuStatColor(_ value: Double) -> Color {
    if value >= 50 { return Theme.cpuHot }
    if value >= 20 { return Theme.cpuStat }
    return Theme.ink
}

struct ProcessTile: View {
    let name: String

    private var initial: String {
        guard let first = name.trimmingCharacters(in: .whitespaces).first else { return "?" }
        return String(first).uppercased()
    }

    private var gradientColors: [Color] {
        let key = name.lowercased()
        if key.contains("claude") { return [Theme.cpuStat, Theme.red] }
        if key.contains("chrome") { return [Theme.blue, Theme.blueInk] }
        if key.contains("docker") { return [Theme.blue, Theme.blueInk] }
        if key.contains("cursor") { return [Theme.ink2, Theme.ink] }
        if key.contains("node") { return [Theme.green, Theme.greenInk] }
        return [Theme.muted, Theme.ink2]
    }

    var body: some View {
        Text(initial)
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(.white)
            .frame(width: 30, height: 30)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: gradientColors,
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
            )
            .accessibilityHidden(true)
    }
}

struct ShareStrip: View {
    let bars: [ShareBar]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(bars) { bar in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(barColor(bar))
                    .frame(width: bar.width, height: 6)
            }
        }
        .frame(height: 6)
        .frame(maxWidth: 90, alignment: .leading)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("CPU share by process")
    }

    private func barColor(_ bar: ShareBar) -> Color {
        if bar.isRemainder { return Theme.muted.opacity(0.35) }
        if bar.isHot { return Theme.cpuHot }
        return Theme.cpuStat
    }
}

struct StatCell: View {
    let label: String?
    let value: String
    let unit: String
    let valueColor: Color
    let weight: Font.Weight
    let width: CGFloat
    let fontSize: CGFloat

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            if let label = label {
                Text(label)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .kerning(0.7)
                    .foregroundColor(Theme.muted)
                    .lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value)
                    .font(.system(size: fontSize, weight: weight, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(unit)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundColor(Theme.muted)
                    .lineLimit(1)
            }
        }
        .frame(width: width, alignment: .trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label ?? "") \(value)\(unit)")
    }
}

struct RowSortControl: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            sortButton(.cpu, title: "CPU", label: "CPU", activeColor: Theme.cpuStat)
            sortButton(.memory, title: "MEM", label: "Memory", activeColor: Theme.blueInk)
            sortButton(.time, title: "TIME", label: "Time", activeColor: Theme.greenInk)
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.tint)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sort by")
    }

    private func sortButton(_ key: SortKey, title: String, label: String,
                            activeColor: Color) -> some View {
        let isOn = model.sortKey == key
        let arrow = isOn ? (model.sortAscending ? " ↑" : " ↓") : ""
        return Button {
            if model.sortKey == key {
                model.sortAscending.toggle()
            } else {
                model.sortKey = key
                model.sortAscending = false
            }
        } label: {
            Text(title + arrow)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(isOn ? activeColor : Theme.ink2)
                .padding(.horizontal, 10)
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
        .help("Sort by \(label)")
        .accessibilityLabel("Sort by \(label)")
        .accessibilityValue(isOn ? (model.sortAscending ? "Ascending" : "Descending") : "Not selected")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct RowIconButton: View {
    let systemName: String
    let baseColor: Color
    let hoverColor: Color
    let hoverBackground: Color
    let accessibilityLabel: String
    let action: () -> Void
    var tooltip: String? = nil

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(hovering ? hoverColor : baseColor)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(hovering ? hoverBackground : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(tooltip ?? accessibilityLabel)
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct ProtectedLock: View {
    var body: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(Theme.muted)
            .frame(width: 26, height: 26)
            .help("Protected process — actions disabled")
            .accessibilityLabel("Protected process, actions disabled")
    }
}

struct GroupRowView: View {
    let group: ProcessGroup
    let shareBars: [ShareBar]
    let isExpanded: Bool
    let canAct: Bool
    let onToggleExpand: () -> Void
    let onToggleFreeze: () -> Void
    let onKillAll: () -> Void
    let onShowDetails: () -> Void
    let onCopy: (String, String) -> Void

    @State private var hovering = false

    private var count: Int { group.children.count + 1 }
    private var isFrozen: Bool { group.root.isFrozen }

    var body: some View {
        HStack(spacing: RowMetrics.gap) {
            Button(action: onToggleExpand) {
                HStack(spacing: 9) {
                    ProcessTile(name: group.name)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Text(group.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(Theme.ink)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            uptimeBadge(for: group.root)
                            Text("\(count)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundColor(Theme.ink2)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Theme.tint)
                                )
                                .fixedSize()
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundColor(Theme.muted)
                                .rotationEffect(.degrees(isExpanded ? 0 : -90))
                                .animation(.easeInOut(duration: 0.14), value: isExpanded)
                                .fixedSize()
                        }
                        ShareStrip(bars: shareBars)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(isExpanded ? "Collapse \(group.name)" : "Expand \(group.name)")
            .accessibilityLabel("\(group.name), \(count) processes, \(RowFormat.oneDecimal(group.cpuPercent))% CPU, \(RowFormat.gb(group.rssGB)) GB RAM, \(DurationFormat.short(group.oldestElapsed())) oldest")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")

            StatCell(label: "CPU",
                     value: RowFormat.oneDecimal(group.cpuPercent),
                     unit: "%",
                     valueColor: cpuStatColor(group.cpuPercent),
                     weight: .semibold,
                     width: RowMetrics.cpuWidth,
                     fontSize: 12)
            StatCell(label: "RAM",
                     value: RowFormat.gb(group.rssGB),
                     unit: "GB",
                     valueColor: Theme.ramStat,
                     weight: .medium,
                     width: RowMetrics.ramWidth,
                     fontSize: 12)
            StatCell(label: "TIME",
                     value: DurationFormat.short(group.oldestElapsed()),
                     unit: "",
                     valueColor: Theme.ink2,
                     weight: .medium,
                     width: RowMetrics.timeWidth,
                     fontSize: 11.5)

            HStack(spacing: 4) {
                RowIconButton(systemName: "info.circle",
                              baseColor: Theme.muted,
                              hoverColor: Theme.blue,
                              hoverBackground: Theme.blue.opacity(0.1),
                              accessibilityLabel: "Process details",
                              action: onShowDetails)
                if canAct {
                    RowIconButton(systemName: isFrozen ? "play.fill" : "pause.fill",
                                  baseColor: Theme.cpuStat,
                                  hoverColor: Theme.cpuStat,
                                  hoverBackground: Theme.cpuStat.opacity(0.12),
                                  accessibilityLabel: isFrozen ? "Resume all \(group.name) processes" : "Freeze all \(group.name) processes",
                                  action: onToggleFreeze)
                    RowIconButton(systemName: "xmark",
                                  baseColor: Theme.red,
                                  hoverColor: Theme.redInk,
                                  hoverBackground: Theme.red.opacity(0.12),
                                  accessibilityLabel: "Kill all \(group.name) processes",
                                  action: onKillAll,
                                  tooltip: "Kill all (SIGTERM → SIGKILL)")
                } else {
                    Spacer(minLength: 0)
                    ProtectedLock()
                }
            }
            .frame(width: RowMetrics.actionsWidth, alignment: .trailing)
        }
        .padding(.vertical, 9)
        .padding(.leading, 11)
        .padding(.trailing, 10)
        .background(hovering ? Theme.tint : Color.clear)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Copy Command") {
                onCopy(group.root.commandLine, "Copied command")
            }
            .disabled(group.root.commandLine.isEmpty)
            Button("Copy PID") {
                onCopy(String(group.root.pid), "Copied PID")
            }
        }
    }
}

struct ChildRowView: View {
    let sample: ProcessSample
    let canAct: Bool
    let onToggleFreeze: () -> Void
    let onKill: () -> Void
    let onShowDetails: () -> Void
    let onCopy: (String, String) -> Void

    @State private var hovering = false

    private var subtitleText: String {
        processSubtitleText(sample)
    }

    var body: some View {
        HStack(spacing: RowMetrics.gap) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(sample.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    uptimeBadge(for: sample)
                    if sample.isFrozen {
                        Text("FROZEN")
                            .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                            .kerning(0.4)
                            .foregroundColor(Theme.blueInk)
                            .fixedSize()
                    }
                    Spacer(minLength: 0)
                }
                Text(subtitleText)
                    .font(.system(size: 10, weight: .regular, design: .monospaced))
                    .foregroundColor(Theme.muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(subtitleText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            StatCell(label: nil,
                     value: RowFormat.oneDecimal(sample.cpuPercent),
                     unit: "%",
                     valueColor: cpuStatColor(sample.cpuPercent),
                     weight: .medium,
                     width: RowMetrics.cpuWidth,
                     fontSize: 11.5)
            StatCell(label: nil,
                     value: RowFormat.gb(sample.rssGB),
                     unit: "GB",
                     valueColor: Theme.ramStat,
                     weight: .medium,
                     width: RowMetrics.ramWidth,
                     fontSize: 11.5)
            StatCell(label: nil,
                     value: sample.uptime().map { DurationFormat.short($0) } ?? "—",
                     unit: "",
                     valueColor: Theme.ink2,
                     weight: .medium,
                     width: RowMetrics.timeWidth,
                     fontSize: 11)

            HStack(spacing: 4) {
                RowIconButton(systemName: "info.circle",
                              baseColor: Theme.muted,
                              hoverColor: Theme.blue,
                              hoverBackground: Theme.blue.opacity(0.1),
                              accessibilityLabel: "Process details",
                              action: onShowDetails)
                if canAct {
                    RowIconButton(systemName: sample.isFrozen ? "play.fill" : "pause.fill",
                                  baseColor: Theme.cpuStat,
                                  hoverColor: Theme.cpuStat,
                                  hoverBackground: Theme.cpuStat.opacity(0.12),
                                  accessibilityLabel: sample.isFrozen
                                    ? "Resume \(sample.name) pid \(sample.pid)"
                                    : "Freeze \(sample.name) pid \(sample.pid)",
                                  action: onToggleFreeze)
                    RowIconButton(systemName: "xmark",
                                  baseColor: Theme.red,
                                  hoverColor: Theme.redInk,
                                  hoverBackground: Theme.red.opacity(0.12),
                                  accessibilityLabel: "Kill \(sample.name) pid \(sample.pid)",
                                  action: onKill)
                } else {
                    Spacer(minLength: 0)
                    ProtectedLock()
                }
            }
            .frame(width: RowMetrics.actionsWidth, alignment: .trailing)
        }
        .padding(.vertical, 7)
        .padding(.leading, RowMetrics.childIndent)
        .padding(.trailing, 10)
        .background(hovering ? Theme.tint : Color.clear)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.line)
                .frame(height: 1)
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Theme.line)
                .frame(width: 16, height: 1)
                .offset(x: 20)
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Copy Command") {
                onCopy(sample.commandLine, "Copied command")
            }
            .disabled(sample.commandLine.isEmpty)
            Button("Copy PID") {
                onCopy(String(sample.pid), "Copied PID")
            }
        }
    }
}

struct ProcessRowView: View {
    let sample: ProcessSample
    let canAct: Bool
    let onToggleFreeze: () -> Void
    let onKill: () -> Void
    let onShowDetails: () -> Void
    let onCopy: (String, String) -> Void

    @State private var hovering = false

    private var subtitleText: String {
        processSubtitleText(sample)
    }

    var body: some View {
        HStack(spacing: RowMetrics.gap) {
            HStack(spacing: 9) {
                ProcessTile(name: sample.name)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text(sample.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Theme.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        uptimeBadge(for: sample)
                    }
                    HStack(spacing: 6) {
                        Text(subtitleText)
                            .font(.system(size: 10, weight: .regular, design: .monospaced))
                            .foregroundColor(Theme.muted)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(subtitleText)
                        if sample.isFrozen {
                            Text("FROZEN")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .kerning(0.4)
                                .foregroundColor(Theme.blueInk)
                                .fixedSize()
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            StatCell(label: "CPU",
                     value: RowFormat.oneDecimal(sample.cpuPercent),
                     unit: "%",
                     valueColor: cpuStatColor(sample.cpuPercent),
                     weight: .semibold,
                     width: RowMetrics.cpuWidth,
                     fontSize: 12)
            StatCell(label: "RAM",
                     value: RowFormat.gb(sample.rssGB),
                     unit: "GB",
                     valueColor: Theme.ramStat,
                     weight: .medium,
                     width: RowMetrics.ramWidth,
                     fontSize: 12)
            StatCell(label: "TIME",
                     value: sample.uptime().map { DurationFormat.short($0) } ?? "—",
                     unit: "",
                     valueColor: Theme.ink2,
                     weight: .medium,
                     width: RowMetrics.timeWidth,
                     fontSize: 11.5)

            HStack(spacing: 4) {
                RowIconButton(systemName: "info.circle",
                              baseColor: Theme.muted,
                              hoverColor: Theme.blue,
                              hoverBackground: Theme.blue.opacity(0.1),
                              accessibilityLabel: "Process details",
                              action: onShowDetails)
                if canAct {
                    RowIconButton(systemName: sample.isFrozen ? "play.fill" : "pause.fill",
                                  baseColor: Theme.cpuStat,
                                  hoverColor: Theme.cpuStat,
                                  hoverBackground: Theme.cpuStat.opacity(0.12),
                                  accessibilityLabel: sample.isFrozen
                                    ? "Resume \(sample.name) pid \(sample.pid)"
                                    : "Freeze \(sample.name) pid \(sample.pid)",
                                  action: onToggleFreeze)
                    RowIconButton(systemName: "xmark",
                                  baseColor: Theme.red,
                                  hoverColor: Theme.redInk,
                                  hoverBackground: Theme.red.opacity(0.12),
                                  accessibilityLabel: "Kill \(sample.name) pid \(sample.pid)",
                                  action: onKill)
                } else {
                    Spacer(minLength: 0)
                    ProtectedLock()
                }
            }
            .frame(width: RowMetrics.actionsWidth, alignment: .trailing)
        }
        .padding(.vertical, 9)
        .padding(.leading, 11)
        .padding(.trailing, 10)
        .background(hovering ? Theme.tint : Color.clear)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Copy Command") {
                onCopy(sample.commandLine, "Copied command")
            }
            .disabled(sample.commandLine.isEmpty)
            Button("Copy PID") {
                onCopy(String(sample.pid), "Copied PID")
            }
        }
    }
}

struct ShowMoreButton: View {
    let title: String
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(Theme.blueInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
                .padding(.leading, RowMetrics.childIndent)
                .padding(.trailing, 10)
                .background(hovering ? Theme.tint : Color.clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.line)
                .frame(height: 1)
        }
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}
