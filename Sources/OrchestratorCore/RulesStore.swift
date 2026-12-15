import Foundation

public final class RulesStore {
    public static let defaultDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("ResourceOrchestrator", isDirectory: true)
    }()

    private let directory: URL

    public init(directory: URL = RulesStore.defaultDirectory) {
        self.directory = directory
    }

    private var fileURL: URL {
        directory.appendingPathComponent("rules.json")
    }

    public var rules: [Rule] { load() }

    public func load() -> [Rule] {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Rule].self, from: data) else {
            return Self.defaults
        }
        return decoded
    }

    public func save(_ rules: [Rule]) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(rules) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    public static let defaults: [Rule] = [
        Rule(title: "Pause runaway Claude agents",
             target: .group("Claude"),
             metric: .cpu,
             threshold: 50,
             durationSeconds: 180,
             action: .freeze,
             enabled: true,
             iconName: "claude"),
        Rule(title: "Kill runaway node servers",
             target: .group("node"),
             metric: .cpu,
             threshold: 70,
             durationSeconds: 300,
             action: .kill,
             enabled: true,
             iconName: "node"),
        Rule(title: "Flag memory hogs",
             target: .any,
             metric: .memoryGB,
             threshold: 4,
             durationSeconds: 120,
             action: .notify,
             enabled: false,
             iconName: "ram"),
        Rule(title: "Kill idle browsers",
             target: .group("Google Chrome"),
             metric: .cpu,
             threshold: 30,
             durationSeconds: 600,
             action: .kill,
             enabled: false,
             iconName: "chrome")
    ]
}
