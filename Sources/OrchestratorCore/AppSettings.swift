import Foundation

public enum MenuBarReadout: String, Codable, CaseIterable {
    case cpuAndRAM, cpu, ram, iconOnly
}

public struct AppSettings: Codable, Equatable {
    public var menuBarReadout: MenuBarReadout
    public var sampleIntervalSeconds: Double
    public var pinOpensPanel: Bool
    public var notifyOnRuleAction: Bool
    public var repairTerminalPaste: Bool

    private enum CodingKeys: String, CodingKey {
        case menuBarReadout, sampleIntervalSeconds, pinOpensPanel, notifyOnRuleAction
        case repairTerminalPaste
    }

    public init(menuBarReadout: MenuBarReadout = .cpuAndRAM,
                sampleIntervalSeconds: Double = 2.0,
                pinOpensPanel: Bool = true,
                notifyOnRuleAction: Bool = true,
                repairTerminalPaste: Bool = true) {
        self.menuBarReadout = menuBarReadout
        self.sampleIntervalSeconds = sampleIntervalSeconds
        self.pinOpensPanel = pinOpensPanel
        self.notifyOnRuleAction = notifyOnRuleAction
        self.repairTerminalPaste = repairTerminalPaste
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        menuBarReadout = try container.decode(MenuBarReadout.self, forKey: .menuBarReadout)
        sampleIntervalSeconds = try container.decode(Double.self, forKey: .sampleIntervalSeconds)
        pinOpensPanel = try container.decode(Bool.self, forKey: .pinOpensPanel)
        notifyOnRuleAction = try container.decode(Bool.self, forKey: .notifyOnRuleAction)
        repairTerminalPaste = try container.decodeIfPresent(Bool.self, forKey: .repairTerminalPaste) ?? true
    }

    public static let defaultDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("ResourceOrchestrator", isDirectory: true)
    }()

    public static var fileURL: URL {
        defaultDirectory.appendingPathComponent("settings.json")
    }

    public static func load() -> AppSettings {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded
    }

    public func save() {
        let directory = Self.defaultDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(self) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
    }
}
