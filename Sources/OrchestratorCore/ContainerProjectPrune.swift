import Foundation

/// Pure, testable plan for pruning one Docker Compose project.
public struct ContainerPrunePlan: Equatable, Sendable {
    /// Containers carrying `com.docker.compose.project=<project>`.
    public let containerIDs: [String]
    /// Image IDs referenced only by this project's containers.
    public let exclusiveImageIDs: [String]
    /// Image IDs kept because a container outside the project references them.
    public let sharedImageIDs: [String]

    public init(containerIDs: [String], exclusiveImageIDs: [String], sharedImageIDs: [String]) {
        self.containerIDs = containerIDs
        self.exclusiveImageIDs = exclusiveImageIDs
        self.sharedImageIDs = sharedImageIDs
    }
}

public enum ContainerPrunePlanner {
    /// Splits a project's images into removable (unreferenced by any other
    /// container) and shared (still referenced elsewhere; never removed).
    public static func exclusiveImages(projectImageIDs: Set<String>,
                                       otherContainerImageIDs: Set<String>)
        -> (exclusive: [String], shared: [String]) {
        let project = Set(projectImageIDs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty })
        let others = Set(otherContainerImageIDs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty })
        let shared = project.intersection(others)
        let exclusive = project.subtracting(others)
        return (exclusive.sorted(), shared.sorted())
    }

    /// Builds the plan from inspect records covering *all* containers in the
    /// daemon (running and stopped). Containers from other projects or with no
    /// project label count as outside the project when checking image sharing.
    public static func plan(inspects: [ContainerInspectInfo], project: String) -> ContainerPrunePlan {
        let target = project.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            return ContainerPrunePlan(containerIDs: [], exclusiveImageIDs: [], sharedImageIDs: [])
        }
        let inProject = inspects.filter { $0.project == target }
        let outside = inspects.filter { $0.project != target }
        let containerIDs = inProject.map(\.id).filter { !$0.isEmpty }.sorted()
        let split = exclusiveImages(projectImageIDs: Set(inProject.map(\.imageID)),
                                    otherContainerImageIDs: Set(outside.map(\.imageID)))
        return ContainerPrunePlan(containerIDs: containerIDs,
                                  exclusiveImageIDs: split.exclusive,
                                  sharedImageIDs: split.shared)
    }
}

public struct ProjectKillResult: Equatable, Sendable {
    public let project: String
    public let removedContainers: Int
    public let removedNetworks: Int
    public let removedVolumes: Int
    public let removedImageIDs: [String]
    public let keptSharedImageIDs: [String]
    /// Build cache is not reliably attributable to a compose project, so no
    /// builder prune is ever run (a global prune would hit other projects).
    public let buildCacheSkipped: Bool
    public let error: String?
    public let warnings: [String]

    public var succeeded: Bool { error == nil }
}

/// Project-scoped Docker teardown. Every docker operation is scoped to the
/// project's labels or container/image IDs; no global prune is ever issued.
public enum ContainerProjectActions {
    public static func killProject(_ project: String) async -> ProjectKillResult {
        let target = project.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            return failed(target, "Missing project name")
        }
        return await Task.detached(priority: .utility) {
            runKillProject(target)
        }.value
    }

    private static func failed(_ project: String, _ message: String) -> ProjectKillResult {
        ProjectKillResult(project: project, removedContainers: 0, removedNetworks: 0,
                          removedVolumes: 0, removedImageIDs: [], keptSharedImageIDs: [],
                          buildCacheSkipped: true, error: message, warnings: [])
    }

    private static func lines(_ output: String) -> [String] {
        output.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func runKillProject(_ project: String) -> ProjectKillResult {
        var warnings: [String] = []

        // 1. Inspect every container (running and stopped) in one batched call.
        guard let idsRun = DockerProcess.run(["ps", "-aq"], timeout: 5) else {
            return failed(project, "Docker unavailable")
        }
        guard idsRun.status == 0 else {
            return failed(project, idsRun.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "docker ps failed" : idsRun.output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let allIDs = lines(idsRun.output)
        var inspects: [ContainerInspectInfo] = []
        if !allIDs.isEmpty {
            guard let inspectRun = DockerProcess.run(
                ["inspect", "--format", ContainerParsing.inspectFormat] + allIDs, timeout: 10),
                inspectRun.status == 0 else {
                // Cannot verify which images are shared — abort before deleting anything.
                return failed(project, "docker inspect failed")
            }
            inspects = ContainerParsing.parseInspect(inspectRun.output)
        }
        let plan = ContainerPrunePlanner.plan(inspects: inspects, project: project)

        // 2. Stop and remove only this project's containers.
        var removedContainers = 0
        if !plan.containerIDs.isEmpty {
            let rm = DockerProcess.run(["rm", "-f"] + plan.containerIDs, timeout: 30)
            if let rm, rm.status == 0 {
                removedContainers = plan.containerIDs.count
            } else {
                warnings.append("container removal failed: \(rm?.output.trimmingCharacters(in: .whitespacesAndNewlines) ?? "timeout")")
            }
        }

        // 3. Remove this project's networks (scoped by compose project label).
        var removedNetworks = 0
        let projectLabel = "label=com.docker.compose.project=\(project)"
        if let netList = DockerProcess.run(
            ["network", "ls", "-q", "--filter", projectLabel], timeout: 5),
            netList.status == 0 {
            let networkIDs = lines(netList.output)
            if !networkIDs.isEmpty {
                let rm = DockerProcess.run(["network", "rm"] + networkIDs, timeout: 15)
                if let rm, rm.status == 0 {
                    removedNetworks = networkIDs.count
                } else {
                    warnings.append("network removal failed: \(rm?.output.trimmingCharacters(in: .whitespacesAndNewlines) ?? "timeout")")
                }
            }
        } else {
            warnings.append("could not list project networks")
        }

        // 4. Remove this project's named volumes (scoped by compose project label).
        var removedVolumes = 0
        if let volList = DockerProcess.run(
            ["volume", "ls", "-q", "--filter", projectLabel], timeout: 5),
            volList.status == 0 {
            let volumeNames = lines(volList.output)
            if !volumeNames.isEmpty {
                let rm = DockerProcess.run(["volume", "rm"] + volumeNames, timeout: 20)
                if let rm, rm.status == 0 {
                    removedVolumes = volumeNames.count
                } else {
                    warnings.append("volume removal failed: \(rm?.output.trimmingCharacters(in: .whitespacesAndNewlines) ?? "timeout")")
                }
            }
        } else {
            warnings.append("could not list project volumes")
        }

        // 5. Remove only images exclusive to this project (never shared ones).
        var removedImages: [String] = []
        if !plan.exclusiveImageIDs.isEmpty {
            let rm = DockerProcess.run(["image", "rm"] + plan.exclusiveImageIDs, timeout: 30)
            if let rm, rm.status == 0 {
                removedImages = plan.exclusiveImageIDs
            } else {
                warnings.append("image removal incomplete: \(rm?.output.trimmingCharacters(in: .whitespacesAndNewlines) ?? "timeout")")
            }
        }

        return ProjectKillResult(project: project,
                                 removedContainers: removedContainers,
                                 removedNetworks: removedNetworks,
                                 removedVolumes: removedVolumes,
                                 removedImageIDs: removedImages,
                                 keptSharedImageIDs: plan.sharedImageIDs,
                                 buildCacheSkipped: true,
                                 error: nil,
                                 warnings: warnings)
    }
}
