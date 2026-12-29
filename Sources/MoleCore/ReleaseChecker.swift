import Foundation

/// Looks up the newest stable Mole release. Installing it is always left to `mo update`.
public enum ReleaseChecker {
    /// The macOS CLI owns "latest" in that repository; Windows and Linux builds are published
    /// with `make_latest: false` (AGENTS.md in tw93/mole).
    static let latestRelease = URL(string: "https://api.github.com/repos/tw93/mole/releases/latest")!

    private struct Release: Decodable { let tagName: String }

    public static func latestVersion(session: URLSession = .shared) async throws -> SemanticVersion {
        var request = URLRequest(url: latestRelease, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let version = version(from: data) else {
            throw URLError(.badServerResponse)
        }
        return version
    }

    static func version(from data: Data) -> SemanticVersion? {
        (try? MoleJSON.decoder.decode(Release.self, from: data)).flatMap { SemanticVersion($0.tagName) }
    }
}
