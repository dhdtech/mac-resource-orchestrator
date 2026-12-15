import Foundation
import SwiftUI
import UserNotifications
import OrchestratorCore

@MainActor
final class AppModel: ObservableObject {
    @Published var snapshot = MachineSnapshot(processes: [], cpuPercent: 0, usedMemoryGB: 0,
                                              totalMemoryGB: 0, loadAverage: 0, coreCount: 1)
    @Published var sortKey: SortKey = .cpu
    @Published var expanded: Set<Int32> = []
    @Published var showAllChildren: Set<Int32> = []
    @Published var toast: String?
    @Published var rules: [Rule] = RulesStore.defaults {
        didSet { store.save(rules) }
    }
    @Published var settings = AppSettings.load() {
        didSet {
            settings.save()
            if timer != nil, oldValue.sampleIntervalSeconds != settings.sampleIntervalSeconds {
                scheduleTimer()
            }
        }
    }
    @Published var pane: SettingsPane = .rules

    /// Alias for `pane` to match the selected-tab interface.
    var selectedTab: SettingsPane {
        get { pane }
        set { pane = newValue }
    }

    private let sampler = ProcessSampler()
    private let control = KillEscalation()
    private let engine = RulesEngine()
    private let store = RulesStore()
    private var timer: Timer?
    private var toastTask: Task<Void, Never>?
    private var requestedNotifications = false

    init() {
        rules = store.load()
    }

    var groups: [ProcessGroup] {
        Grouping.sorted(Grouping.groups(from: snapshot.processes), by: sortKey)
    }

    var armedRuleCount: Int {
        rules.filter(\.enabled).count
    }

    var menuBarText: String? {
        switch settings.menuBarReadout {
        case .cpuAndRAM:
            return "\(Int(snapshot.cpuPercent.rounded()))% · \(RowFormat.oneDecimal(snapshot.usedMemoryGB))G"
        case .cpu:
            return "\(Int(snapshot.cpuPercent.rounded()))%"
        case .ram:
            return "\(RowFormat.oneDecimal(snapshot.usedMemoryGB))G"
        case .iconOnly:
            return nil
        }
    }

    func start() {
        if timer == nil {
            refresh()
            requestNotificationsIfNeeded()
            scheduleTimer()
        } else {
            refresh()
        }
    }

    private func scheduleTimer() {
        timer?.invalidate()
        let interval = max(0.5, settings.sampleIntervalSeconds)
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        snapshot = sampler.sample()
        let decisions = engine.evaluate(rules: rules,
                                        groups: Grouping.groups(from: snapshot.processes),
                                        now: Date().timeIntervalSince1970)
        for d in decisions { perform(d) }
    }

    private func perform(_ d: RuleDecision) {
        switch d.action {
        case .notify:
            let title = ruleTitle(d.ruleID)
            let message = "Rule \(title) matched \(d.groupName)"
            show(message)
            if settings.notifyOnRuleAction {
                sendNotification(title: title, body: "\(d.groupName) matched this rule")
            }
        case .freeze:
            control.freeze(d.pids)
            show("SIGSTOP · \(d.groupName) × \(d.pids.count)")
        case .kill:
            control.kill(d.pids)
            show("SIGTERM → \(d.groupName) × \(d.pids.count) · SIGKILL in 2s")
        }
    }

    private func requestNotificationsIfNeeded() {
        guard !requestedNotifications else { return }
        requestedNotifications = true
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func sendNotification(title: String, body: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    func ruleTitle(_ id: UUID) -> String {
        rules.first { $0.id == id }?.title ?? "Rule"
    }

    func killGroup(_ g: ProcessGroup) {
        let pids = ProcessControl.allowed(g.allPIDs, samples: snapshot.processes)
        guard !pids.isEmpty else { return }
        control.kill(pids)
        show("SIGTERM → \(g.name) × \(pids.count) · SIGKILL in 2s")
    }

    func freezeGroup(_ g: ProcessGroup) {
        let pids = ProcessControl.allowed(g.allPIDs, samples: snapshot.processes)
        guard !pids.isEmpty else { return }
        control.freeze(pids)
        show("SIGSTOP · \(g.name) × \(pids.count)")
    }

    func kill(_ s: ProcessSample) {
        let pids = ProcessControl.allowed([s.pid], samples: snapshot.processes)
        guard !pids.isEmpty else { return }
        control.kill(pids)
        show("SIGTERM → \(s.name) pid \(s.pid)")
    }

    func toggleFreeze(_ s: ProcessSample) {
        guard ProcessControl.allowed([s.pid], samples: snapshot.processes).first != nil else { return }
        if s.isFrozen {
            control.resume([s.pid])
            show("SIGCONT · \(s.name) pid \(s.pid)")
        } else {
            control.freeze([s.pid])
            show("SIGSTOP · \(s.name) pid \(s.pid)")
        }
    }

    func toggleGroupFreeze(_ g: ProcessGroup) {
        let pids = ProcessControl.allowed(g.allPIDs, samples: snapshot.processes)
        guard !pids.isEmpty else { return }
        if g.root.isFrozen {
            control.resume(pids)
            show("SIGCONT · \(g.name) × \(pids.count)")
        } else {
            control.freeze(pids)
            show("SIGSTOP · \(g.name) × \(pids.count)")
        }
    }

    func kill(pids: [Int32]) {
        let allowed = ProcessControl.allowed(pids, samples: snapshot.processes)
        guard !allowed.isEmpty else { return }
        control.kill(allowed)
        show("SIGTERM → × \(allowed.count) · SIGKILL in 2s")
    }

    func freeze(pids: [Int32]) {
        let allowed = ProcessControl.allowed(pids, samples: snapshot.processes)
        guard !allowed.isEmpty else { return }
        control.freeze(allowed)
        show("SIGSTOP · × \(allowed.count)")
    }

    func resume(pids: [Int32]) {
        guard !pids.isEmpty else { return }
        control.resume(pids)
        show("SIGCONT · × \(pids.count)")
    }

    func show(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_900_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }
}
