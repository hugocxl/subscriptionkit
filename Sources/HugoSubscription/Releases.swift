import Foundation

/// The newest release of an app, for update checks and in-app downloads.
public struct AppRelease: Codable, Equatable, Sendable {
    public let app: String
    public let version: String
    public let publishedAt: Date
    public let notes: String
    public let fileName: String
    public let size: Int
    public let sha256: String?
    public let minimumSystemVersion: String?
    public let downloadURL: URL

    enum CodingKeys: String, CodingKey {
        case app, version, notes, size, sha256
        case publishedAt = "published_at"
        case fileName = "file_name"
        case minimumSystemVersion = "minimum_system_version"
        case downloadURL = "download_url"
    }

    /// Whether this release is newer than `version` (dotted numbers, e.g. "0.94.1").
    public func isNewer(than version: String) -> Bool {
        let lhs = self.version.split(separator: ".").map { Int($0) ?? 0 }
        let rhs = version.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(lhs.count, rhs.count) {
            let a = index < lhs.count ? lhs[index] : 0
            let b = index < rhs.count ? rhs[index] : 0
            if a != b { return a > b }
        }
        return false
    }
}

extension HugoSubscription {
    /// Public facts about the newest release of `app` (its id on hugocxl.com, e.g. "filmatte").
    public func latestRelease(app: String) async throws -> AppRelease {
        try await send("GET", "v1/apps/\(app)/latest", body: nil as [String: String]?, authorized: false)
    }

    /// Downloads the newest installer to a temporary file. Needs an active subscription.
    public func downloadLatest(app: String) async throws -> URL {
        guard let token = await keychain.load() else { throw SubscriptionError.signedOut }
        var request = URLRequest(url: configuration.apiBase.appending(path: "v1/downloads/\(app)"))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "authorization")
        let (file, response) = try await URLSession.shared.download(for: request, delegate: DropAuthorizationOnRedirect())
        guard let http = response as? HTTPURLResponse else { throw SubscriptionError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 { throw SubscriptionError.signedOut }
            let data = (try? Data(contentsOf: file)) ?? Data()
            let error = try? JSONDecoder().decode(ErrorResponse.self, from: data)
            throw SubscriptionError.server(code: error?.error ?? "http_\(http.statusCode)", message: error?.message)
        }
        return file
    }
}

/// The installer lives behind a signed URL on another host; the account token must not follow it there.
private final class DropAuthorizationOnRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        var request = request
        request.setValue(nil, forHTTPHeaderField: "authorization")
        return request
    }
}
