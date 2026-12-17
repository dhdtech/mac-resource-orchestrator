import SwiftUI

@MainActor
struct AboutView: View {
    @ObservedObject var model: AppModel

    private static let checkDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private var version: String {
        if let value = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
           !value.isEmpty {
            return value
        }
        return "0.1.0"
    }

    private var build: String {
        if let value = Bundle.main.infoDictionary?["CFBundleVersion"] as? String,
           !value.isEmpty {
            return value
        }
        return "1"
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView(.vertical) {
                VStack(spacing: 12) {
                    aboutCard
                    creditsCard
                }
                .padding(.leading, 20)
                .padding(.trailing, 16)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("About")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(Theme.ink)
            Text("Mac Resource Orchestrator for macOS.")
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

    private var aboutCard: some View {
        VStack(spacing: 0) {
            mark
                .padding(.bottom, 8)
            Text("Mac Resource Orchestrator")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Theme.ink)
            Text("Fast, reliable and intelligent resource manager.")
                .font(.system(size: 11.5))
                .foregroundColor(Theme.muted)
                .multilineTextAlignment(.center)
                .padding(.top, 3)
            Text(versionAndCheckLine)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(Theme.muted)
                .accessibilityLabel("Version \(version), build \(build). \(lastCheckText)")
                .padding(.top, 8)
            updateSection
                .padding(.top, 10)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Theme.cardOutline, lineWidth: 0.5)
        )
        .shadow(color: Theme.cardShadow, radius: 1.5, x: 0, y: 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mac Resource Orchestrator, version \(version), build \(build). Fast, reliable and intelligent resource manager.")
    }

    private var updateSection: some View {
        VStack(spacing: 8) {
            Button {
                model.checkForUpdates()
            } label: {
                HStack(spacing: 6) {
                    if isChecking {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.7)
                    }
                    Text(buttonTitle)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(Theme.ink)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.tint)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Theme.line, lineWidth: 0.5)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isChecking)
            .opacity(isChecking ? 0.7 : 1)
            .accessibilityLabel(buttonTitle)
            .accessibilityHint(isChecking ? "Update check in progress" : "Checks for a newer version and installs it")
            if let statusText {
                Text(statusText)
                    .font(.system(size: 11, weight: isFailed ? .semibold : .regular))
                    .foregroundColor(isFailed ? Theme.redInk : Theme.muted)
                    .accessibilityLabel(statusText)
            }
        }
    }

    private var lastCheckText: String {
        if let date = model.lastUpdateCheck {
            return "Last checked \(Self.checkDateFormatter.string(from: date))"
        }
        return "Last checked never"
    }

    private var versionAndCheckLine: String {
        "v\(version) · \(lastCheckText)"
    }

    private var isFailed: Bool {
        model.updateCheckState == .failed
    }

    private var isChecking: Bool {
        model.updateCheckState == .checking || model.updateCheckState == .installing
    }

    private var buttonTitle: String {
        switch model.updateCheckState {
        case .checking: return "Checking…"
        case .installing: return "Installing…"
        default: return "Check for Updates"
        }
    }

    private var statusText: String? {
        switch model.updateCheckState {
        case .upToDate: return "Up to date"
        case .failed: return "Update check failed"
        default: return nil
        }
    }

    private var creditsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            creditRow("Developer") {
                Link("DHDTech.io LLC", destination: URL(string: "https://dhdtech.io")!)
                    .accessibilityLabel("Developer: DHDTech.io LLC")
            }
            creditRow("Contact") {
                Link("support@dhdtech.io", destination: URL(string: "mailto:support@dhdtech.io")!)
                    .accessibilityLabel("Contact: support@dhdtech.io")
            }
            creditRow("License") {
                Link("MIT License", destination: URL(string: "https://github.com/dhdtech/mac-resource-orchestrator/blob/main/LICENSE")!)
                    .accessibilityLabel("License: MIT License")
            }
            creditRow("Credits") {
                Link("Wrapped-paste repair logic ported from Despacer by Matt Senter (MIT License)",
                     destination: URL(string: "https://github.com/MattSenter/despacer")!)
                    .accessibilityLabel("Credits: wrapped-paste repair logic ported from Despacer by Matt Senter, MIT License")
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Theme.cardOutline, lineWidth: 0.5)
        )
        .shadow(color: Theme.cardShadow, radius: 1.5, x: 0, y: 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Credits")
    }

    private func creditRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(Theme.muted)
                .frame(width: 72, alignment: .leading)
            content()
                .font(.system(size: 11.5))
                .foregroundColor(Theme.blueInk)
                .multilineTextAlignment(.leading)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private var mark: some View {
        AppMarkView(size: 44)
    }
}
