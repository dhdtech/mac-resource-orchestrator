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
                aboutCard
                    .padding(.leading, 20)
                    .padding(.trailing, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("About")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(Theme.ink)
            Text("Resource Orchestrator for macOS.")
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
            Text("Resource Orchestrator")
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
        .accessibilityLabel("Resource Orchestrator, version \(version), build \(build). Native menu bar app.")
    }

    private var mark: some View {
        Text("RO")
            .font(.system(size: 15, weight: .bold, design: .monospaced))
            .foregroundColor(Theme.switchKnob)
            .frame(width: 44, height: 44)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.blue, Theme.blueInk],
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
            )
            .accessibilityHidden(true)
    }
}
