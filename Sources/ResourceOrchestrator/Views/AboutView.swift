import SwiftUI

@MainActor
struct AboutView: View {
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
                .padding(.bottom, 10)
            Text("Mac Resource Orchestrator")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Theme.ink)
            Text("Version \(version) (\(build))")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(Theme.muted)
                .padding(.top, 3)
            Text("Native menu bar app. Watches CPU and memory, groups processes by parent-child tree, and acts on rules you arm.")
                .font(.system(size: 11.5))
                .foregroundColor(Theme.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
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
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Mac Resource Orchestrator, version \(version), build \(build). Native menu bar app.")
    }

    private var creditsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            creditRow("Developer") {
                Link("dhdtech", destination: URL(string: "https://github.com/dhdtech/mac-resource-orchestrator")!)
                    .accessibilityLabel("Developer: dhdtech on GitHub")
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
