import Foundation

public struct ReleaseInfo: Equatable, Sendable {
    public let version: Semver
    public let dmgURL: URL
    public let sha256: String
    public let size: Int

    public init(version: Semver, dmgURL: URL, sha256: String, size: Int) {
        self.version = version
        self.dmgURL = dmgURL
        self.sha256 = sha256
        self.size = size
    }
}

public enum UpdateFeedError: Error, Equatable {
    case httpStatus(Int)
}

public struct UpdateFeed: Sendable {
    public let repo: String

    public init(repo: String = "dhdtech/mac-resource-orchestrator") {
        self.repo = repo
    }

    private struct ReleaseResponse: Decodable {
        let tagName: String
        let assets: [Asset]

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case assets
        }
    }

    private struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    private struct LatestJSON: Decodable {
        let version: String
        let url: String
        let sha256: String?
        let size: Int?
    }

    public func fetchLatest() async throws -> ReleaseInfo? {
        let endpoint = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
        var request = URLRequest(url: endpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ResourceOrchestrator", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw UpdateFeedError.httpStatus(http.statusCode)
        }
        let release = try JSONDecoder().decode(ReleaseResponse.self, from: data)

        if let latestAsset = release.assets.first(where: { $0.name == "latest.json" }),
           let metadataURL = URL(string: latestAsset.browserDownloadURL),
           let metadata = try? await fetchLatestJSON(at: metadataURL),
           let version = Semver(metadata.version),
           let dmgURL = URL(string: metadata.url) {
            return ReleaseInfo(version: version,
                               dmgURL: dmgURL,
                               sha256: metadata.sha256 ?? "",
                               size: metadata.size ?? 0)
        }

        guard let version = Semver(release.tagName) else { return nil }
        guard let dmg = release.assets.first(where: { $0.name.hasSuffix(".dmg") }),
              let dmgURL = URL(string: dmg.browserDownloadURL) else { return nil }
        return ReleaseInfo(version: version, dmgURL: dmgURL, sha256: "", size: 0)
    }

    private func fetchLatestJSON(at url: URL) async throws -> LatestJSON {
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ResourceOrchestrator", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw UpdateFeedError.httpStatus(http.statusCode)
        }
        return try JSONDecoder().decode(LatestJSON.self, from: data)
    }
}
