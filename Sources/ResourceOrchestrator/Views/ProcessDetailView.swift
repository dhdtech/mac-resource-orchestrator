import SwiftUI
import OrchestratorCore

@MainActor
struct ProcessDetailView: View {
    @ObservedObject var model: AppModel
    let pid: Int32

    @State private var fetchedPath: String?
    @State private var fetchedCommandLine: String?
    @State private var localToast: String?
    @State private var localToastTask: Task<Void, Never>?

    private var sample: ProcessSample? { model.detailSample }
    private var displayPath: String { fetchedPath ?? sample?.path ?? "" }
    private var displayCommandLine: String { fetchedCommandLine ?? sample?.commandLine ?? "" }

    private var runningForText: String? {
        guard let sample, let startedAt = sample.startedAt else { return nil }
        let interval = max(0, Date().timeIntervalSince(startedAt))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return "Running for: \(DurationFormat.short(interval)) (started \(formatter.string(from: startedAt)))"
    }

    private var runningForColor: Color {
        guard let sample, let interval = sample.uptime(at: Date()),
              UptimeStyle.isLongRunning(interval) else { return Theme.ink2 }
        return UptimeStyle.color(interval)
    }

    private var chainText: String {
        let chain = ProcessChain.chain(for: pid, in: model.snapshot.processes)
        guard !chain.isEmpty else { return "Parent chain unavailable" }
        return chain.map { "\($0.name)[\($0.pid)]" }.joined(separator: " ← ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle()
                .fill(Theme.line)
                .frame(height: 1)
            if let sample {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 14) {
                        statsRow(sample)
                        if let runningForText {
                            Text(runningForText)
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .monospacedDigit()
                                .foregroundColor(runningForColor)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        copyActions
                        detailSection("EXECUTABLE PATH") {
                            let path = displayPath
                            Text(path.isEmpty ? "Path unavailable" : path)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundColor(path.isEmpty ? Theme.muted : Theme.ink)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        detailSection("COMMAND LINE") {
                            commandLineBox(displayCommandLine)
                        }
                        detailSection("PARENT CHAIN") {
                            Text(chainText)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundColor(Theme.ink)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(16)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Process exited")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.ink)
                    Text("Process \(pid) is no longer running.")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.muted)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
        }
        .frame(width: 560, height: 470)
        .background(Theme.panel)
        .overlay(alignment: .bottom) {
            if let localToast {
                Text(localToast)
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
                    .padding(.bottom, 16)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.18), value: localToast)
        .task(id: pid) {
            if displayPath.isEmpty || displayCommandLine.isEmpty {
                if let details = await model.loadDetails(for: pid) {
                    fetchedPath = details.path
                    fetchedCommandLine = details.commandLine
                }
            }
        }
    }

    private var copyActions: some View {
        HStack(spacing: 8) {
            detailCopyButton(title: "Copy command",
                             systemName: "doc.on.doc",
                             accessibilityLabel: "Copy command",
                             help: "Copy the full command line to the clipboard",
                             primary: true,
                             action: copyCommand)
            detailCopyButton(title: "Copy path",
                             systemName: "doc.on.doc",
                             accessibilityLabel: "Copy executable path",
                             help: "Copy the executable path to the clipboard",
                             primary: false,
                             action: copyPath)
            Spacer(minLength: 0)
        }
    }

    private func detailCopyButton(title: String, systemName: String,
                                  accessibilityLabel: String, help: String,
                                  primary: Bool,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemName)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundColor(primary ? Theme.blueInk : Theme.ink2)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(primary ? Theme.blue.opacity(0.12) : Theme.tint)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(primary ? Theme.blue.opacity(0.3) : Theme.line, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(accessibilityLabel)
    }

    private func copyCommand() {
        Task {
            var command = displayCommandLine
            if command.isEmpty, let details = await model.loadDetails(for: pid) {
                fetchedPath = details.path
                fetchedCommandLine = details.commandLine
                command = details.commandLine
            }
            guard !command.isEmpty else { return }
            model.copyToClipboard(command, toast: "Copied command")
            showLocalToast("Copied command")
        }
    }

    private func copyPath() {
        Task {
            var path = displayPath
            if path.isEmpty, let details = await model.loadDetails(for: pid) {
                fetchedPath = details.path
                fetchedCommandLine = details.commandLine
                path = details.path
            }
            guard !path.isEmpty else { return }
            model.copyToClipboard(path, toast: "Copied executable path")
            showLocalToast("Copied executable path")
        }
    }

    private func showLocalToast(_ message: String) {
        localToast = message
        localToastTask?.cancel()
        localToastTask = Task {
            try? await Task.sleep(nanoseconds: 1_900_000_000)
            if !Task.isCancelled { localToast = nil }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            ProcessTile(name: sample?.name ?? "?")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if let sample {
                        Text(sample.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(Theme.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text("pid \(sample.pid)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundColor(Theme.ink2)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Theme.tint)
                            )
                            .fixedSize()
                    } else {
                        Text("pid \(pid)")
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .foregroundColor(Theme.ink)
                    }
                }
                if let context = model.detailContext {
                    Text(context)
                        .font(.system(size: 11))
                        .foregroundColor(Theme.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: 0)
            RowIconButton(systemName: "xmark",
                          baseColor: Theme.muted,
                          hoverColor: Theme.ink,
                          hoverBackground: Theme.tint,
                          accessibilityLabel: "Close process details",
                          action: { model.closeDetails() })
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func statsRow(_ s: ProcessSample) -> some View {
        HStack(spacing: 10) {
            statCard("CPU", "\(RowFormat.oneDecimal(s.cpuPercent))%", cpuStatColor(s.cpuPercent))
            statCard("RAM", "\(RowFormat.gb(s.rssGB)) GB", Theme.ramStat)
            statCard("STATE", s.isFrozen ? "Frozen" : "Running",
                     s.isFrozen ? Theme.blueInk : Theme.greenInk)
        }
    }

    private func statCard(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .kerning(0.7)
                .foregroundColor(Theme.muted)
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(color)
                .lineLimit(1)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Theme.line, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    private func detailSection<Content: View>(_ title: String,
                                              @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .kerning(0.7)
                .foregroundColor(Theme.muted)
            content()
        }
    }

    private func commandLineBox(_ commandLine: String) -> some View {
        ScrollView(.vertical) {
            Text(commandLine.isEmpty ? "Command line unavailable" : commandLine)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundColor(commandLine.isEmpty ? Theme.muted : Theme.ink)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
        .frame(minHeight: 44, maxHeight: 140)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.tint)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Theme.line, lineWidth: 1)
        )
    }
}
