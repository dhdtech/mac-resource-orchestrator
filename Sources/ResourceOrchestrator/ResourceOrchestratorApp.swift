import SwiftUI
import AppKit
import OrchestratorCore

@main
struct ResourceOrchestratorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
