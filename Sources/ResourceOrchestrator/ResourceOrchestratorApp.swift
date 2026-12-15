import SwiftUI

@main
struct ResourceOrchestratorApp: App {
    var body: some Scene {
        MenuBarExtra {
            Text("Resource Orchestrator")
                .font(.system(size: 13))
                .padding(20)
        } label: {
            Image(nsImage: MenuBarGlyph.image())
        }
        .menuBarExtraStyle(.window)
    }
}
