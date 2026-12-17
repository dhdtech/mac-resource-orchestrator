import AppKit
import Foundation
import OrchestratorCore

/// Watches the pasteboard off-main and repairs hard-wrapped pastes copied from
/// terminal apps. Silent on every failure.
final class ClipboardRepairService {
    /// Terminal bundle identifiers whose copies are eligible for repair.
    static let terminalBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty",
        "org.alacritty",
        "org.wezterm",
        "dev.warp.Warp-Stable",
        "co.zeit.hyper",
        "com.github.wez.wezterm",
        "io.alacritty",
        "org.tabby",
        "com.raphaelamorim.rio"
    ]

    private let queue = DispatchQueue(
        label: "io.resource-orchestrator.clipboard-repair",
        qos: .utility
    )
    private var timer: DispatchSourceTimer?
    private var lastChangeCount: Int
    private var isEnabled: Bool
    private var isSuspended = false

    init(enabled: Bool) {
        self.isEnabled = enabled
        self.lastChangeCount = NSPasteboard.general.changeCount
    }

    deinit {
        if let timer {
            if isSuspended { timer.resume() }
            timer.cancel()
        }
    }

    func start() {
        queue.async { [weak self] in
            guard let self, self.timer == nil else { return }
            let source = DispatchSource.makeTimerSource(queue: self.queue)
            source.schedule(deadline: .now() + 0.3,
                            repeating: 0.05,
                            leeway: .milliseconds(10))
            source.setEventHandler { [weak self] in self?.tick() }
            self.timer = source
            self.lastChangeCount = NSPasteboard.general.changeCount
            if self.isEnabled {
                source.resume()
                self.isSuspended = false
            } else {
                source.suspend()
                self.isSuspended = true
            }
        }
    }

    func stop() {
        queue.sync {
            guard let source = timer else { return }
            if isSuspended {
                source.resume()
                isSuspended = false
            }
            source.cancel()
            timer = nil
        }
    }

    func setEnabled(_ enabled: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            self.isEnabled = enabled
            guard let source = self.timer else { return }
            if enabled {
                if self.isSuspended {
                    source.resume()
                    self.isSuspended = false
                }
                self.lastChangeCount = NSPasteboard.general.changeCount
            } else if !self.isSuspended {
                source.suspend()
                self.isSuspended = true
            }
        }
    }

    private func tick() {
        guard isEnabled else { return }
        let pasteboard = NSPasteboard.general
        let count = pasteboard.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count

        guard let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              Self.terminalBundleIDs.contains(bundleID) else { return }
        guard let string = pasteboard.string(forType: .string),
              let repaired = TerminalCopyRepair.repair(string) else { return }

        pasteboard.clearContents()
        pasteboard.setString(repaired, forType: .string)
        lastChangeCount = pasteboard.changeCount
    }
}
