import AppKit
import SwiftUI
import Combine
import OrchestratorCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSPopoverDelegate {
    static weak var shared: AppDelegate?

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var panelWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private static let statusFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .medium)

    override init() {
        super.init()
        AppDelegate.shared = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = MenuBarGlyph.image()
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item

        _ = popoverIfNeeded()
        updateStatusTitle()
        observeModel()
        AppModel.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.stop()
    }

    // MARK: - Status item interaction

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if statusItem?.menu != nil { return }
        let eventType = NSApp.currentEvent?.type
        if eventType == .rightMouseUp || eventType == .rightMouseDown {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func showContextMenu() {
        popover?.performClose(nil)

        let menu = NSMenu()
        menu.delegate = self

        let open = NSMenuItem(title: "Open Mac Resource Orchestrator",
                              action: #selector(openFromMenu),
                              keyEquivalent: "")
        open.target = self
        menu.addItem(open)

        let rules = NSMenuItem(title: "Rules…",
                               action: #selector(openRulesFromMenu),
                               keyEquivalent: "")
        rules.target = self
        menu.addItem(rules)

        let general = NSMenuItem(title: "General Settings…",
                                 action: #selector(openGeneralFromMenu),
                                 keyEquivalent: "")
        general.target = self
        menu.addItem(general)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Mac Resource Orchestrator",
                              action: #selector(quitFromMenu),
                              keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem?.menu = nil
    }

    @objc private func openFromMenu() {
        Task { @MainActor [weak self] in
            self?.showPopover()
        }
    }

    @objc private func openRulesFromMenu() {
        showSettings(pane: .rules)
    }

    @objc private func openGeneralFromMenu() {
        showSettings(pane: .general)
    }

    @objc private func quitFromMenu() {
        NSApp.terminate(nil)
    }

    // MARK: - Popover

    private func popoverIfNeeded() -> NSPopover {
        if let popover { return popover }
        let newPopover = NSPopover()
        newPopover.behavior = .transient
        newPopover.animates = true
        newPopover.delegate = self
        let host = NSHostingController(rootView: MainPopoverView(model: AppModel.shared))
        host.preferredContentSize = NSSize(width: 848, height: 620)
        newPopover.contentViewController = host
        newPopover.contentSize = NSSize(width: 848, height: 620)
        popover = newPopover
        return newPopover
    }

    private func togglePopover() {
        let p = popoverIfNeeded()
        if p.isShown {
            p.performClose(nil)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem?.button else { return }
        let p = popoverIfNeeded()
        AppModel.shared.setPopoverVisible(true)
        if !p.isShown {
            p.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        p.contentViewController?.view.window?.makeKey()
        NSApp.activate(ignoringOtherApps: true)
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        Task { @MainActor in AppModel.shared.setPopoverVisible(false) }
    }

    // MARK: - Windows

    func showPanel() {
        if panelWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 848, height: 620),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = "Orchestrator"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: MainPopoverView(model: AppModel.shared))
            window.center()
            panelWindow = window
        }
        panelWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func showSettings(pane: SettingsPane) {
        AppModel.shared.pane = pane
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 720, height: 560),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Settings"
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: SettingsView(model: AppModel.shared))
            window.center()
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Menu bar title

    private func observeModel() {
        let model = AppModel.shared
        model.$snapshot
            .combineLatest(model.$settings)
            .sink { [weak self] _, _ in
                Task { @MainActor in self?.updateStatusTitle() }
            }
            .store(in: &cancellables)
    }

    private func updateStatusTitle() {
        guard let button = statusItem?.button else { return }
        let text = AppModel.shared.menuBarText
        let font = Self.statusFont
        if let text {
            button.attributedTitle = NSAttributedString(string: text, attributes: [
                .font: font,
                .foregroundColor: NSColor.labelColor
            ])
        } else {
            button.attributedTitle = NSAttributedString(string: "", attributes: [.font: font])
        }
        button.setAccessibilityLabel(text.map { "Mac Resource Orchestrator, \($0)" } ?? "Mac Resource Orchestrator")
    }
}
