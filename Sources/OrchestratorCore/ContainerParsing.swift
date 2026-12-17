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
    public let startedAt: Date?
    public let state: String

    public init(id: String, name: String, image: String, command: String,
                isPaused: Bool = false, startedAt: Date? = nil,
                state: String = "") {
        self.id = id
        self.name = name
        self.image = image
        self.command = command
        self.isPaused = isPaused
        self.startedAt = startedAt
        self.state = state
    }
}

/// Metadata resolved by one batched `docker inspect` call across all containers.
public struct ContainerInspectInfo: Equatable, Sendable {
    public let id: String
    public let imageID: String
    public let state: String
    public let startedAt: Date?
    public let finishedAt: Date?
    public let project: String?

    public init(id: String, imageID: String, state: String,
                startedAt: Date? = nil, finishedAt: Date? = nil,
                project: String? = nil) {
        self.id = id
        self.imageID = imageID
        self.state = state
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.project = project
    }
}

public enum ContainerParsing {
    /// Single-line fields read by `docker inspect` for every container in one call.
    public static let inspectFormat =
        "{{.Id}}|{{.Image}}|{{.State.Status}}|{{.State.StartedAt}}|{{.State.FinishedAt}}|{{index .Config.Labels \"com.docker.compose.project\"}}"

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

    /// Parses `docker ps` `CreatedAt`: absolute ("2026-12-13 18:22:41 +0000 UTC")
    /// or relative ("4 days ago"). Returns nil when unrecognized.
    public static func parseCreatedAt(_ text: String, now: Date = Date()) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        if let range = trimmed.range(of: #"[+-]\d{4}"#, options: .regularExpression) {
            let candidate = String(trimmed[..<range.upperBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let date = formatter.date(from: candidate) { return date }
        }
        if let date = formatter.date(from: trimmed) { return date }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: trimmed) { return date }

        let lowered = trimmed.lowercased()
        if lowered == "now" || lowered == "just now" || lowered.hasPrefix("less than a second") {
            return now
        }
        var words = lowered.split(whereSeparator: \.isWhitespace).map(String.init)
        if let first = words.first, ["about", "almost", "~"].contains(first) {
            words.removeFirst()
        }
        guard words.count == 3, words[2] == "ago", let value = Int(words[0]), value >= 0 else {
            return nil
        }
        let unit = words[1]
        let seconds: Double
        switch unit {
        case "second", "seconds", "sec", "secs": seconds = 1
        case "minute", "minutes", "min", "mins": seconds = 60
        case "hour", "hours", "hr", "hrs": seconds = 3_600
        case "day", "days": seconds = 86_400
        case "week", "weeks": seconds = 604_800
        case "month", "months": seconds = 2_592_000
        case "year", "years": seconds = 31_536_000
        default: return nil
        }
        return now.addingTimeInterval(-Double(value) * seconds)
    }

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
            let startedAt = parseCreatedAt(string(obj["CreatedAt"]))
            result.append(ContainerInfo(id: id, name: name, image: image,
                                        command: command, isPaused: state == "paused",
                                        startedAt: startedAt, state: state))
        }
        return result
    }

    // MARK: - docker inspect

    /// Parses Docker RFC3339 timestamps such as `2026-12-17T13:20:59.079112443Z`.
    /// The zero timestamp (`0001-01-01T00:00:00Z`) and invalid input return nil.
    public static func parseDockerTime(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("0001-01-01") else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: trimmed) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: trimmed) { return date }
        return nil
    }

    /// Parses the output of `docker inspect --format <inspectFormat> <ids...>`.
    public static func parseInspect(_ output: String) -> [ContainerInspectInfo] {
        var result: [ContainerInspectInfo] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let parts = line.split(separator: "|", maxSplits: 5, omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard parts.count >= 6 else { continue }
            let id = parts[0]
            guard !id.isEmpty else { continue }
            let projectRaw = parts[5]
            let project = (projectRaw.isEmpty || projectRaw == "<no value>") ? nil : projectRaw
            result.append(ContainerInspectInfo(id: id,
                                               imageID: parts[1],
                                               state: parts[2].lowercased(),
                                               startedAt: parseDockerTime(parts[3]),
                                               finishedAt: parseDockerTime(parts[4]),
                                               project: project))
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

    public static func join(stats: [ContainerStat], infos: [ContainerInfo],
                            inspects: [String: ContainerInspectInfo] = [:]) -> [ContainerSample] {
        var byID: [String: ContainerInfo] = [:]
        var byName: [String: ContainerInfo] = [:]
        for info in infos {
            if !info.id.isEmpty { byID[info.id] = info }
            if !info.name.isEmpty { byName[info.name] = info }
        }
        var statByID: [String: ContainerStat] = [:]
        var statByName: [String: ContainerStat] = [:]
        for stat in stats {
            if !stat.id.isEmpty { statByID[stat.id] = stat }
            if !stat.name.isEmpty { statByName[stat.name] = stat }
        }
        var usedInfoIDs = Set<String>()

        func makeSample(id: String, name: String, info: ContainerInfo?,
                        stat: ContainerStat?) -> ContainerSample {
            let infoID = info?.id ?? ""
            let inspect = inspects[id] ?? (infoID.isEmpty ? nil : inspects[infoID])
            let rawState = (inspect?.state ?? info?.state ?? "").lowercased()
            let isPaused = rawState == "paused" || (rawState.isEmpty && (info?.isPaused ?? false))
            let startedAt = inspect?.startedAt ?? info?.startedAt
            return ContainerSample(id: id,
                                   name: name,
                                   image: info?.image ?? "",
                                   command: info?.command ?? "",
                                   cpuPercent: stat?.cpuPercent ?? 0,
                                   memBytes: stat?.memBytes ?? 0,
                                   memLimitBytes: stat?.memLimitBytes ?? 0,
                                   processes: [],
                                   isPaused: isPaused,
                                   startedAt: startedAt,
                                   finishedAt: inspect?.finishedAt,
                                   state: rawState,
                                   imageID: inspect?.imageID ?? "",
                                   project: inspect?.project)
        }

        var merged: [ContainerSample] = []
        merged.reserveCapacity(max(stats.count, infos.count))
        // Containers with live stats (running/paused).
        for stat in stats {
            let info = (!stat.id.isEmpty ? byID[stat.id] : nil) ?? byName[stat.name]
            let id = stat.id.isEmpty ? (info?.id ?? stat.name) : stat.id
            let name = stat.name.isEmpty ? (info?.name ?? stat.id) : stat.name
            if let infoID = info?.id, !infoID.isEmpty { usedInfoIDs.insert(infoID) }
            merged.append(makeSample(id: id, name: name, info: info, stat: stat))
        }
        // Containers without stats (typically stopped), still listed via `docker ps -a`.
        for info in infos where !usedInfoIDs.contains(info.id) {
            if !info.id.isEmpty && statByID[info.id] != nil { continue }
            if !info.name.isEmpty && statByName[info.name] != nil { continue }
            let id = info.id.isEmpty ? info.name : info.id
            let name = info.name.isEmpty ? info.id : info.name
            merged.append(makeSample(id: id, name: name, info: info, stat: nil))
        }
        return merged.sorted {
            if $0.cpuPercent != $1.cpuPercent { return $0.cpuPercent > $1.cpuPercent }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}
