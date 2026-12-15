import Foundation

public struct ContainerStat: Equatable {
    public let id: String
    public let name: String
    public let cpuPercent: Double
    public let memBytes: UInt64
    public let memLimitBytes: UInt64

    public init(id: String, name: String, cpuPercent: Double,
                memBytes: UInt64, memLimitBytes: UInt64) {
        self.id = id
        self.name = name
        self.cpuPercent = cpuPercent
        self.memBytes = memBytes
        self.memLimitBytes = memLimitBytes
    }
}

public struct ContainerInfo: Equatable {
    public let id: String
    public let name: String
    public let image: String
    public let command: String
    public let isPaused: Bool

    public init(id: String, name: String, image: String, command: String, isPaused: Bool = false) {
        self.id = id
        self.name = name
        self.image = image
        self.command = command
        self.isPaused = isPaused
    }
}

public enum ContainerParsing {
    // MARK: - JSON line helpers

    private static func jsonObject(_ line: String) -> [String: Any]? {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let dict = obj as? [String: Any] else { return nil }
        return dict
    }

    private static func string(_ value: Any?) -> String {
        if let s = value as? String { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return ""
    }

    // MARK: - Numbers and sizes

    public static func parsePercent(_ text: String) -> Double {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix("%") { s.removeLast() }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(s), value.isFinite, value >= 0 else { return 0 }
        return value
    }

    public static func parseBytes(_ text: String) -> UInt64 {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }
        var number = ""
        var idx = trimmed.startIndex
        while idx < trimmed.endIndex {
            let ch = trimmed[idx]
            if ch.isNumber || ch == "." {
                number.append(ch)
                idx = trimmed.index(after: idx)
            } else {
                break
            }
        }
        guard !number.isEmpty, let value = Double(number), value.isFinite, value >= 0 else { return 0 }
        let suffix = String(trimmed[idx...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let multiplier = sizeMultiplier(suffix) else { return 0 }
        let bytes = value * multiplier
        guard bytes.isFinite, bytes >= 0 else { return 0 }
        return UInt64(bytes.rounded())
    }

    private static func sizeMultiplier(_ suffix: String) -> Double? {
        switch suffix {
        case "B", "b": return 1
        // Bare numbers come from ps RSS (docker top), which reports KiB.
        case "": return 1_024
        case "kB", "KB": return 1_000
        case "MB": return 1_000_000
        case "GB": return 1_000_000_000
        case "TB": return 1_000_000_000_000
        case "KiB", "Kib", "kib": return 1_024
        case "MiB", "Mib", "mib": return 1_048_576
        case "GiB", "Gib", "gib": return 1_073_741_824
        case "TiB", "Tib", "tib": return 1_099_511_627_776
        case "k", "K": return 1_024
        case "m", "M": return 1_048_576
        case "g", "G": return 1_073_741_824
        case "t", "T": return 1_099_511_627_776
        default: return nil
        }
    }

    public static func parseMemoryUsage(_ text: String) -> (used: UInt64, limit: UInt64) {
        let parts = text.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        let used = parts.first.map { parseBytes(String($0)) } ?? 0
        let limit = parts.count > 1 ? parseBytes(String(parts[1])) : 0
        return (used, limit)
    }

    // MARK: - docker stats

    public static func parseStats(_ output: String) -> [ContainerStat] {
        var result: [ContainerStat] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, let obj = jsonObject(line) else { continue }
            let id = string(obj["ID"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let name = string(obj["Name"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty || !name.isEmpty else { continue }
            let cpu = parsePercent(string(obj["CPUPerc"]))
            let mem = parseMemoryUsage(string(obj["MemUsage"]))
            result.append(ContainerStat(id: id, name: name, cpuPercent: cpu,
                                        memBytes: mem.used, memLimitBytes: mem.limit))
        }
        return result
    }

    // MARK: - docker ps

    public static func parsePS(_ output: String) -> [ContainerInfo] {
        var result: [ContainerInfo] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, let obj = jsonObject(line) else { continue }
            let id = string(obj["ID"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawNames = string(obj["Names"])
            let first = rawNames.split(separator: ",").first.map(String.init)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = first.hasPrefix("/") ? String(first.dropFirst()) : first
            guard !id.isEmpty || !name.isEmpty else { continue }
            let image = string(obj["Image"]).trimmingCharacters(in: .whitespacesAndNewlines)
            var command = string(obj["Command"]).trimmingCharacters(in: .whitespacesAndNewlines)
            if command.count >= 2, command.hasPrefix("\""), command.hasSuffix("\"") {
                command = String(command.dropFirst().dropLast())
            }
            let state = string(obj["State"]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            result.append(ContainerInfo(id: id, name: name, image: image,
                                        command: command, isPaused: state == "paused"))
        }
        return result
    }

    // MARK: - docker top

    /// Splits the line into the first `count` whitespace-delimited tokens and the
    /// remainder of the line (trimmed), preserving spaces inside the args column.
    private static func splitTokens(_ line: String, count: Int) -> (tokens: [String], rest: String) {
        var tokens: [String] = []
        var idx = line.startIndex
        while tokens.count < count {
            while idx < line.endIndex, line[idx].isWhitespace {
                idx = line.index(after: idx)
            }
            guard idx < line.endIndex else { break }
            let start = idx
            while idx < line.endIndex, !line[idx].isWhitespace {
                idx = line.index(after: idx)
            }
            tokens.append(String(line[start..<idx]))
        }
        let rest = String(line[idx...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (tokens, rest)
    }

    public static func parseTop(_ output: String) -> [ContainerProcess] {
        var result: [ContainerProcess] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let (tokens, rest) = splitTokens(line, count: 3)
            guard tokens.count >= 3, let pid = Int32(tokens[0]), pid > 0 else { continue }
            let rss = parseBytes(tokens[1])
            let comm = tokens[2]
            let command = rest.isEmpty ? comm : rest
            result.append(ContainerProcess(pid: pid, rssBytes: rss, command: command))
        }
        return result
    }

    // MARK: - Join

    public static func join(stats: [ContainerStat], infos: [ContainerInfo]) -> [ContainerSample] {
        var byID: [String: ContainerInfo] = [:]
        var byName: [String: ContainerInfo] = [:]
        for info in infos {
            if !info.id.isEmpty { byID[info.id] = info }
            if !info.name.isEmpty { byName[info.name] = info }
        }
        let merged: [ContainerSample] = stats.map { stat in
            let info = (!stat.id.isEmpty ? byID[stat.id] : nil) ?? byName[stat.name]
            let id = stat.id.isEmpty ? (info?.id ?? stat.name) : stat.id
            let name = stat.name.isEmpty ? (info?.name ?? stat.id) : stat.name
            return ContainerSample(id: id,
                                   name: name,
                                   image: info?.image ?? "",
                                   command: info?.command ?? "",
                                   cpuPercent: stat.cpuPercent,
                                   memBytes: stat.memBytes,
                                   memLimitBytes: stat.memLimitBytes,
                                   processes: [],
                                   isPaused: info?.isPaused ?? false)
        }
        return merged.sorted { $0.cpuPercent > $1.cpuPercent }
    }
}
