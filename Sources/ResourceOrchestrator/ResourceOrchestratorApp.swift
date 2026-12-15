import SwiftUI
import AppKit
import OrchestratorCore

@main
struct ResourceOrchestratorApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MainPopoverView(model: model)
        } label: {
            MenuBarLabelView(model: model)
        }
        .menuBarExtraStyle(.window)

        Window("Orchestrator", id: "panel") {
            MainPopoverView(model: model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 848, height: 620)

        Window("Settings", id: "settings") {
            SettingsView(model: model)
        }
        .defaultSize(width: 720, height: 560)
    }
}

@MainActor
struct MenuBarLabelView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 4) {
            Image(nsImage: MenuBarGlyph.image())
            if let text = model.menuBarText {
                Text(text)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .accessibilityLabel(Text(model.menuBarText.map { "Resource Orchestrator, \($0)" } ?? "Resource Orchestrator"))
        .onAppear { model.start() }
    }
}
