import Foundation

public enum RuleTarget: Codable, Equatable {
    case group(String)
    case any

    private enum CodingKeys: String, CodingKey {
        case group, any
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.group) {
            self = .group(try container.decode(String.self, forKey: .group))
        } else if container.contains(.any) {
            self = .any
        } else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: decoder.codingPath,
                                      debugDescription: "Unknown RuleTarget key")
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .group(let name):
            try container.encode(name, forKey: .group)
        case .any:
            try container.encode([String: String](), forKey: .any)
        }
    }
}

public enum RuleMetric: String, Codable { case cpu, memoryGB }

public enum RuleAction: String, Codable { case notify, freeze, kill }

public struct Rule: Codable, Identifiable, Equatable {
    public var id: UUID
    public var title: String
    public var target: RuleTarget
    public var metric: RuleMetric
    public var threshold: Double
    public var durationSeconds: Int
    public var action: RuleAction
    public var enabled: Bool
    public var iconName: String

    public init(id: UUID = UUID(), title: String, target: RuleTarget, metric: RuleMetric,
                threshold: Double, durationSeconds: Int, action: RuleAction,
                enabled: Bool, iconName: String) {
        self.id = id; self.title = title; self.target = target; self.metric = metric
        self.threshold = threshold; self.durationSeconds = durationSeconds
        self.action = action; self.enabled = enabled; self.iconName = iconName
    }
}

public struct RuleDecision: Equatable {
    public let ruleID: UUID
    public let pids: [Int32]
    public let action: RuleAction
    public let groupName: String

    public init(ruleID: UUID, pids: [Int32], action: RuleAction, groupName: String) {
        self.ruleID = ruleID
        self.pids = pids
        self.action = action
        self.groupName = groupName
    }
}

public final class RulesEngine {
    private var overSince: [UUID: [Int32: TimeInterval]] = [:]

    public init() {}

    public func evaluate(rules: [Rule], groups: [ProcessGroup], now: TimeInterval) -> [RuleDecision] {
        var decisions: [RuleDecision] = []
        var claimed = Set<Int32>()
        for rule in rules where rule.enabled {
            for group in groups {
                guard matches(rule.target, group),
                      !group.allPIDs.contains(where: claimed.contains) else { continue }
                let value = metricValue(rule.metric, group)
                if value > rule.threshold {
                    let start = overSince[rule.id]?[group.id] ?? now
                    overSince[rule.id, default: [:]][group.id] = start
                    if now - start >= Double(rule.durationSeconds) {
                        claimed.formUnion(group.allPIDs)
                        decisions.append(RuleDecision(ruleID: rule.id, pids: group.allPIDs,
                                                      action: rule.action, groupName: group.name))
                        overSince[rule.id]?.removeValue(forKey: group.id)
                    }
                } else {
                    overSince[rule.id]?.removeValue(forKey: group.id)
                }
            }
        }
        return decisions
    }

    public func progress(ruleID: UUID, groupID: Int32, now: TimeInterval) -> (elapsed: TimeInterval, over: Bool) {
        guard let start = overSince[ruleID]?[groupID] else { return (0, false) }
        return (max(0, now - start), true)
    }

    private func matches(_ target: RuleTarget, _ group: ProcessGroup) -> Bool {
        switch target {
        case .any: return true
        case .group(let name): return group.name.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    private func metricValue(_ metric: RuleMetric, _ group: ProcessGroup) -> Double {
        switch metric {
        case .cpu: return group.cpuPercent
        case .memoryGB: return group.rssGB
        }
    }
}
