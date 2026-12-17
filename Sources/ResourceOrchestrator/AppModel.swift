import Foundation
import SwiftUI
import AppKit
import UserNotifications
import os
import OrchestratorCore

struct ShareBar: Identifiable, Equatable {
    let id: Int
    let width: CGFloat
    let isHot: Bool
    let isRemainder: Bool
}

struct ChildRowModel: Identifiable {
    let sample: ProcessSample
    let canAct: Bool
    var id: Int32 { sample.pid }
}

struct GroupRowModel: Identifiable {
    let group: ProcessGroup
    let shareBars: [ShareBar]
    let sortedChildren: [ChildRowModel]
    let canAct: Bool
    var id: Int32 { group.id }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var snapshot = MachineSnapshot(processes: [], cpuPercent: 0, usedMemoryGB: 0,
                                              totalMemoryGB: 0, loadAverage: 0, coreCount: 1)
    /// Groups sorted by the current key, recomputed only when the snapshot or
    /// sort key changes. Views read this cache instead of regrouping in body.
    @Published private(set) var sortedGroups: [ProcessGroup] = []
    @Published private(set) var groupRows: [GroupRowModel] = []
    @Published private(set) var runtimeContainerGroup: ProcessGroup?
    @Published var sortKey: SortKey = .cpu {
        didSet {
            if oldValue != sortKey { rebuildGroupsAndRows() }
        }
    }
    @Published var sortAscending: Bool = false {
        didSet {
            if oldValue != sortAscending { rebuildGroupsAndRows() }
        }
    }
    @Published var expanded: Set<Int32> = []
    @Published var showAllChildren: Set<Int32> = []
    @Published var containers: [ContainerSample] = []
    @Published var expandedContainers: Set<String> = []
    @Published var expandedContainerProjects: Set<String> = []
    @Published var pruningProjects: Set<String> = []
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
            if oldValue.repairTerminalPaste != settings.repairTerminalPaste {
                clipboardRepair?.setEnabled(settings.repairTerminalPaste)
            }
        }
    }
    @Published var pane: SettingsPane = .rules
    @Published var detailPid: Int32?
    @Published var detailContext: String?
    @Published var lastUpdateCheck: Date?
    @Published var updateCheckState: UpdateCheckState = .idle

    /// The process currently shown in the details sheet, looked up in the live snapshot.
    var detailSample: ProcessSample? {
        guard let pid = detailPid else { return nil }
        return snapshot.processes.first { $0.pid == pid }
    }

    func showDetails(pid: Int32, context: String? = nil) {
        detailContext = context
        detailPid = pid
    }

    func closeDetails() {
        detailPid = nil
        detailContext = nil
    }

    /// Alias for `pane` to match the selected-tab interface.
    var selectedTab: SettingsPane {
        get { pane }
        set { pane = newValue }
    }

    private let sampler = ProcessSampler()
    private let containerSampler = ContainerSampler()
    private let control = KillEscalation()
    private let engine = RulesEngine()
    private let store = RulesStore()
    private var timer: Timer?
    private var containerTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var requestedNotifications = false
    private var updater: UpdateScheduler?
    private var clipboardRepair: ClipboardRepairService?
    private var autoExpandedRuntimeGroupID: Int32?
    private var isSampling = false
    private var latestSnapshot: MachineSnapshot?
    private var isPopoverVisible = false
    private var rowsStale = false

    static let containerRuntimeKeywords = ["orbstack", "docker", "kiri", "com.docker", "virtualization"]

    private static let lastUpdateCheckKey = "lastUpdateCheckDate"

    init() {
        rules = store.load()
        latestSnapshot = snapshot
        if let stamp = UserDefaults.standard.object(forKey: Self.lastUpdateCheckKey) as? Date {
            lastUpdateCheck = stamp
        }
    }

    var groups: [ProcessGroup] { sortedGroups }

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
        if updater == nil {
            let rawVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
            let appVersion = Semver(rawVersion) ?? Semver("0.1.0")!
            let logger = Logger(subsystem: "io.dhdtech.mac-resource-orchestrator", category: "updater")
            let scheduler = UpdateScheduler(
                appVersion: appVersion,
                onReadyToQuit: { DispatchQueue.main.async { NSApp.terminate(nil) } },
                log: { message in logger.notice("\(message, privacy: .public)") }
            )
            scheduler.onStateChange = { [weak self] state in
                DispatchQueue.main.async { self?.updateCheckState = state }
            }
            scheduler.onCheckFinished = { [weak self] date in
                DispatchQueue.main.async {
                    self?.lastUpdateCheck = date
                    UserDefaults.standard.set(date, forKey: Self.lastUpdateCheckKey)
                }
            }
            scheduler.start()
            updater = scheduler
        }
        if timer == nil {
            refresh()
            requestNotificationsIfNeeded()
            scheduleTimer()
        } else {
            refresh()
        }
        startContainerRefresh()
        if clipboardRepair == nil {
            let service = ClipboardRepairService(enabled: settings.repairTerminalPaste)
            service.start()
            clipboardRepair = service
        }
    }

    func stop() {
        clipboardRepair?.stop()
    }

    func checkForUpdates() {
        guard let updater else { return }
        guard updateCheckState != .checking, updateCheckState != .installing else { return }
        updateCheckState = .checking
        Task { await updater.checkOnce() }
    }

    func setSampleInterval(_ seconds: Double) {
        var updated = settings
        updated.sampleIntervalSeconds = seconds
        settings = updated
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

    /// Kicks off sampling on a background thread; the result is applied on the
    /// main actor. Concurrent ticks are dropped so work never stacks up.
    func refresh() {
        guard !isSampling else { return }
        isSampling = true
        let sampler = self.sampler
        Task.detached(priority: .userInitiated) { [weak self] in
            let newSnapshot = sampler.sample()
            await self?.apply(newSnapshot)
        }
    }

    func setPopoverVisible(_ visible: Bool) {
        isPopoverVisible = visible
        guard visible else { return }
        if rowsStale || latestSnapshot != snapshot {
            if let latest = latestSnapshot, latest != snapshot { snapshot = latest }
            rebuildGroupsAndRows()
            rowsStale = false
        }
        refresh()
    }

    func loadDetails(for pid: Int32) async -> (path: String, commandLine: String)? {
        let sampler = self.sampler
        return await Task.detached(priority: .userInitiated) {
            sampler.details(for: pid)
        }.value
    }

    private func apply(_ newSnapshot: MachineSnapshot) {
        isSampling = false
        latestSnapshot = newSnapshot

        let now = Date()
        let groups = Grouping.groups(from: newSnapshot.processes)
        let sorted = Grouping.sorted(groups, by: sortKey, ascending: sortAscending, now: now)
        let decisions = engine.evaluate(rules: rules, groups: groups,
                                        now: now.timeIntervalSince1970)
        for d in decisions { perform(d) }

        let shouldPublish = isPopoverVisible
            ? snapshot != newSnapshot
            : Self.menuBarChanged(from: snapshot, to: newSnapshot)
        guard shouldPublish else { return }
        snapshot = newSnapshot
        if isPopoverVisible {
            sortedGroups = sorted
            rebuildCachedRows(from: sorted)
            autoExpandRuntimeGroupIfNeeded()
        } else {
            rowsStale = true
        }
    }

    private static func menuBarChanged(from old: MachineSnapshot, to new: MachineSnapshot) -> Bool {
        if old.processes.isEmpty != new.processes.isEmpty { return true }
        if Int(old.cpuPercent.rounded()) != Int(new.cpuPercent.rounded()) { return true }
        if Int((old.usedMemoryGB * 10).rounded()) != Int((new.usedMemoryGB * 10).rounded()) { return true }
        return false
    }

    private func rebuildGroupsAndRows() {
        let sorted = Grouping.sorted(Grouping.groups(from: snapshot.processes),
                                     by: sortKey, ascending: sortAscending)
        sortedGroups = sorted
        rebuildCachedRows(from: sorted)
        autoExpandRuntimeGroupIfNeeded()
    }

    private func rebuildCachedRows(from sorted: [ProcessGroup]) {
        runtimeContainerGroup = sorted.filter { group in
            let name = group.root.name.lowercased()
            return Self.containerRuntimeKeywords.contains { name.contains($0) }
        }
        .max { $0.cpuPercent < $1.cpuPercent }

        groupRows = sorted.map { group in
            let members = [group.root] + group.children
            let canAct = members.contains { !ProcessRules.isProtected($0) }
            let sortedChildren = Grouping.sortedChildren(group.children, by: sortKey,
                                                         ascending: sortAscending)
            let children = sortedChildren.map { ChildRowModel(sample: $0, canAct: !ProcessRules.isProtected($0)) }
            return GroupRowModel(group: group,
                                 shareBars: Self.shareBars(for: group),
                                 sortedChildren: children,
                                 canAct: canAct)
        }
    }

    private static func shareBars(for group: ProcessGroup) -> [ShareBar] {
        let samples = ([group.root] + group.children)
            .filter { $0.cpuPercent > 0 }
            .sorted { $0.cpuPercent > $1.cpuPercent }
        guard !samples.isEmpty else {
            return [ShareBar(id: 0, width: 18, isHot: false, isRemainder: true)]
        }
        let top = Array(samples.prefix(4))
        let maxCPU = top.first?.cpuPercent ?? 1
        let isHot = group.cpuPercent >= 50
        var result: [ShareBar] = top.enumerated().map { index, sample in
            let ratio = maxCPU > 0 ? sample.cpuPercent / maxCPU : 0
            let width = max(4, min(14, CGFloat(ratio) * 14))
            return ShareBar(id: index, width: width, isHot: isHot && index == 0, isRemainder: false)
        }
        if samples.count > top.count {
            result.append(ShareBar(id: 5, width: 22, isHot: false, isRemainder: true))
        }
        return result
    }

    private func autoExpandRuntimeGroupIfNeeded() {
        guard !containers.isEmpty, let target = runtimeContainerGroup else { return }
        guard autoExpandedRuntimeGroupID != target.id else { return }
        autoExpandedRuntimeGroupID = target.id
        expanded.insert(target.id)
    }

    // MARK: - Containers

    private func startContainerRefresh() {
        guard containerTask == nil else { return }
        containerTask = Task.detached(priority: .utility) { [weak self] in
            let sampler = ContainerSampler()
            while !Task.isCancelled {
                let result = await sampler.sampleResult()
                if let result {
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        self.containers = result
                        self.autoExpandRuntimeGroupIfNeeded()
                    }
                }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    func refreshContainers() async {
        let result = await containerSampler.sampleResult()
        if let result {
            containers = result
            autoExpandRuntimeGroupIfNeeded()
        }
    }

    func toggleContainerPause(_ container: ContainerSample) {
        let pausing = !container.isPaused
        show(pausing ? "docker pause → \(container.name)" : "docker unpause → \(container.name)")
        Task { [weak self] in
            if pausing {
                await ContainerActions.pause(container.id)
            } else {
                await ContainerActions.unpause(container.id)
            }
            await self?.refreshContainers()
        }
    }

    func stopContainer(_ container: ContainerSample) {
        show("docker kill → \(container.name)")
        Task { [weak self] in
            await ContainerActions.kill(container.id)
            await self?.refreshContainers()
        }
    }

    func toggleContainerProject(_ group: ContainerGroup) {
        if expandedContainerProjects.contains(group.id) {
            expandedContainerProjects.remove(group.id)
        } else {
            expandedContainerProjects.insert(group.id)
        }
    }

    /// Stops and removes every container of a compose project, plus its networks,
    /// volumes and exclusive images. Runs entirely off the main thread.
    func killProject(_ project: String) {
        let name = project.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !pruningProjects.contains(name) else { return }
        pruningProjects.insert(name)
        show("Pruning project \(name)…")
        Task { [weak self] in
            let result = await ContainerProjectActions.killProject(name)
            guard let self else { return }
            self.pruningProjects.remove(name)
            if let error = result.error {
                self.show("Prune failed: \(error)")
            } else {
                self.show("Pruned \(name) · \(result.removedContainers) containers · \(result.removedImageIDs.count) images")
            }
            await self.refreshContainers()
        }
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

    // MARK: - Rule mutations (every change persists via `rules.didSet`)

    func addRule(_ rule: Rule) {
        var updated = rules
        updated.append(rule)
        rules = updated
    }

    func removeRule(_ id: UUID) {
        var updated = rules
        updated.removeAll { $0.id == id }
        rules = updated
    }

    func moveRule(_ id: UUID, by offset: Int) {
        guard let from = rules.firstIndex(where: { $0.id == id }) else { return }
        let to = from + offset
        guard to >= 0, to < rules.count else { return }
        var updated = rules
        updated.swapAt(from, to)
        rules = updated
    }

    func moveRule(_ draggedID: UUID, relativeTo targetID: UUID, after: Bool) {
        guard draggedID != targetID,
              let from = rules.firstIndex(where: { $0.id == draggedID }) else { return }
        var updated = rules
        let item = updated.remove(at: from)
        guard let targetIdx = updated.firstIndex(where: { $0.id == targetID }) else {
            updated.insert(item, at: min(from, updated.count))
            rules = updated
            return
        }
        let insertIdx = max(0, min(after ? targetIdx + 1 : targetIdx, updated.count))
        updated.insert(item, at: insertIdx)
        rules = updated
    }

    func ruleProgress(for ruleID: UUID, groupID: Int32) -> (elapsed: TimeInterval, over: Bool) {
        engine.progress(ruleID: ruleID, groupID: groupID, now: Date().timeIntervalSince1970)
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

    func copyToClipboard(_ text: String, toast message: String = "Copied command") {
        guard !text.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        show(message)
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
