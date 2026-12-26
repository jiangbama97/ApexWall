import CryptoKit
import Foundation

/// Cache strategy for `APIClient` requests.
public enum APICachePolicy: Sendable {
    /// Serve disk cache if its age is within `ttl`; otherwise fetch live and fall back to stale cache if offline.
    case cacheFirst(ttl: TimeInterval)
    /// Attempt live fetch first; fall back to any cached payload on network error.
    case networkFirst
    /// Bypass cache reads and always fetch live (still writes successful responses to cache).
    case ignoreCache
}

/// Errors surfaced by `APIClient`.
public enum APIError: LocalizedError, Sendable {
    case invalidURL(String)
    case httpStatus(Int, url: String)
    case decodingFailed(String)
    case transportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            return "Invalid URL: \(url)"
        case .httpStatus(let code, _):
            return "Server returned HTTP \(code)"
        case .decodingFailed(let detail):
            return "Data decoding failed: \(detail)"
        case .transportFailed(let detail):
            return "Network error: \(detail)"
        }
    }
}

/// Snapshot of disk cache usage for diagnostics.
public struct APICacheStats: Sendable, Equatable {
    public let fileCount: Int
    public let totalBytes: Int64

    public init(fileCount: Int, totalBytes: Int64) {
        self.fileCount = fileCount
        self.totalBytes = totalBytes
    }

    public var formattedSize: String {
        if totalBytes >= 1_048_576 {
            return String(format: "%.2f MB", Double(totalBytes) / 1_048_576.0)
        } else if totalBytes >= 1_024 {
            return String(format: "%.1f KB", Double(totalBytes) / 1_024.0)
        } else {
            return "\(totalBytes) B"
        }
    }
}

private struct CachedHTTPPayload: Codable {
    let storedAt: Date
    let statusCode: Int
    let body: Data
}

/// Shared networking actor featuring per-host rate limiting, JSON disk cache in `cachesDirectory`,
/// automatic retry on transient 429/5xx responses, and full `NetworkLogger` instrumentation.
public actor APIClient {
    public static let shared = APIClient()

    private let session: URLSession
    private let cacheDirectory: URL
    private var lastRequestDateByHost: [String: Date] = [:]

    /// Minimum spacing between live requests per host to stay well within free-tier rate limits.
    private let minIntervalByHost: [String: TimeInterval] = [
        "api.openf1.org": 0.38,   // Strictly under OpenF1 3 req/sec limit
        "api.jolpi.ca": 0.25      // Polite spacing for Jolpica-F1
    ]

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 18
            config.timeoutIntervalForResource = 40
            config.waitsForConnectivity = false
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: config)
        }

        let baseCaches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheDirectory = baseCaches.appendingPathComponent("ApexWallJSONCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.cacheDirectory, withIntermediateDirectories: true)
    }

    /// Fetches and decodes JSON from `urlString` using the requested cache policy.
    public func fetch<T: Decodable & Sendable>(
        _ type: T.Type,
        from urlString: String,
        cachePolicy: APICachePolicy = .cacheFirst(ttl: 900)
    ) async throws -> T {
        let decoder = JSONDecoder()
        guard let url = URL(string: urlString) else {
            await log(NetworkLogEntry(url: urlString, latencyMs: 0, networkError: "Invalid URL"))
            throw APIError.invalidURL(urlString)
        }

        let startedAt = Date()
        let cached = readCache(for: urlString)

        // 1. Serve fresh disk cache immediately when eligible
        if case .cacheFirst(let ttl) = cachePolicy,
           let cached,
           Date().timeIntervalSince(cached.storedAt) <= ttl {
            do {
                let decoded = try decoder.decode(T.self, from: cached.body)
                let latency = elapsedMs(since: startedAt)
                await log(NetworkLogEntry(
                    url: urlString,
                    statusCode: cached.statusCode,
                    latencyMs: latency,
                    payloadBytes: cached.body.count,
                    cacheHit: true
                ))
                return decoded
            } catch {
                // Corrupt or schema-drifted cache entry; fall through to live network fetch
                removeCacheEntry(for: urlString)
            }
        }

        // 2. Live network fetch with host throttling & transient retry
        do {
            let (data, statusCode) = try await performLiveRequest(url: url)
            do {
                let decoded = try decoder.decode(T.self, from: data)
                writeCache(CachedHTTPPayload(storedAt: Date(), statusCode: statusCode, body: data), for: urlString)
                let latency = elapsedMs(since: startedAt)
                await log(NetworkLogEntry(
                    url: urlString,
                    statusCode: statusCode,
                    latencyMs: latency,
                    payloadBytes: data.count,
                    cacheHit: false
                ))
                return decoded
            } catch {
                let decodeDetail = describeDecodingError(error)
                let latency = elapsedMs(since: startedAt)
                await log(NetworkLogEntry(
                    url: urlString,
                    statusCode: statusCode,
                    latencyMs: latency,
                    payloadBytes: data.count,
                    cacheHit: false,
                    decodeError: decodeDetail
                ))
                throw APIError.decodingFailed(decodeDetail)
            }
        } catch let apiError as APIError {
            // Fall back to stale disk cache if available and allowed
            if shouldFallbackToStaleCache(policy: cachePolicy), let cached {
                if let decoded = try? decoder.decode(T.self, from: cached.body) {
                    let latency = elapsedMs(since: startedAt)
                    await log(NetworkLogEntry(
                        url: urlString,
                        statusCode: cached.statusCode,
                        latencyMs: latency,
                        payloadBytes: cached.body.count,
                        cacheHit: true,
                        networkError: "Served stale cache (\(apiError.localizedDescription))"
                    ))
                    return decoded
                }
            }
            throw apiError
        } catch {
            let latency = elapsedMs(since: startedAt)
            await log(NetworkLogEntry(
                url: urlString,
                latencyMs: latency,
                networkError: error.localizedDescription
            ))
            if shouldFallbackToStaleCache(policy: cachePolicy), let cached,
               let decoded = try? decoder.decode(T.self, from: cached.body) {
                return decoded
            }
            throw APIError.transportFailed(error.localizedDescription)
        }
    }

    // MARK: - Cache Management

    public func cacheStats() -> APICacheStats {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return APICacheStats(fileCount: 0, totalBytes: 0)
        }

        var totalBytes: Int64 = 0
        for fileURL in urls {
            if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                totalBytes += Int64(size)
            }
        }
        return APICacheStats(fileCount: urls.count, totalBytes: totalBytes)
    }

    public func clearCache() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: cacheDirectory.path) {
            let contents = try fm.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil)
            for item in contents {
                try fm.removeItem(at: item)
            }
        }
    }

    // MARK: - Private Networking Helpers

    private func performLiveRequest(url: URL, maxAttempts: Int = 3) async throws -> (Data, Int) {
        var attempt = 0
        var lastError: Error = APIError.transportFailed("Unknown failure")

        while attempt < maxAttempts {
            attempt += 1
            await throttleIfNeeded(for: url)

            let attemptStart = Date()
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("ApexWall-iOS/0.1.0", forHTTPHeaderField: "User-Agent")

            do {
                let (data, response) = try await session.data(for: request)
                guard let httpResponse = response as? HTTPURLResponse else {
                    throw APIError.transportFailed("Non-HTTP response")
                }

                let code = httpResponse.statusCode
                if (200..<300).contains(code) {
                    return (data, code)
                }

                // Retry transient rate limit or server error
                if (code == 429 || (500..<600).contains(code)) && attempt < maxAttempts {
                    let retryHeader = httpResponse.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
                    let backoffSeconds = retryHeader ?? (0.6 * Double(attempt))
                    try? await Task.sleep(nanoseconds: UInt64(backoffSeconds * 1_000_000_000))
                    continue
                }

                let latency = elapsedMs(since: attemptStart)
                await log(NetworkLogEntry(
                    url: url.absoluteString,
                    statusCode: code,
                    latencyMs: latency,
                    payloadBytes: data.count,
                    cacheHit: false,
                    networkError: "HTTP \(code)"
                ))
                throw APIError.httpStatus(code, url: url.absoluteString)
            } catch let apiError as APIError {
                throw apiError
            } catch {
                lastError = error
                if attempt < maxAttempts {
                    try? await Task.sleep(nanoseconds: UInt64(0.45 * Double(attempt) * 1_000_000_000))
                    continue
                }
                let latency = elapsedMs(since: attemptStart)
                await log(NetworkLogEntry(
                    url: url.absoluteString,
                    latencyMs: latency,
                    networkError: error.localizedDescription
                ))
                throw APIError.transportFailed(error.localizedDescription)
            }
        }

        throw lastError
    }

    private func throttleIfNeeded(for url: URL) async {
        let host = (url.host ?? "default").lowercased()
        let minInterval = minIntervalByHost[host] ?? 0.15

        if let last = lastRequestDateByHost[host] {
            let elapsed = Date().timeIntervalSince(last)
            if elapsed < minInterval {
                let waitSeconds = minInterval - elapsed
                try? await Task.sleep(nanoseconds: UInt64(waitSeconds * 1_000_000_000))
            }
        }
        lastRequestDateByHost[host] = Date()
    }

    private func shouldFallbackToStaleCache(policy: APICachePolicy) -> Bool {
        switch policy {
        case .cacheFirst, .networkFirst:
            return true
        case .ignoreCache:
            return false
        }
    }

    private func cacheFileURL(for key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
        let hash = digest.map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent("\(hash).json")
    }

    private func readCache(for key: String) -> CachedHTTPPayload? {
        let url = cacheFileURL(for: key)
        guard let raw = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CachedHTTPPayload.self, from: raw)
    }

    private func writeCache(_ payload: CachedHTTPPayload, for key: String) {
        let url = cacheFileURL(for: key)
        if let encoded = try? JSONEncoder().encode(payload) {
            try? encoded.write(to: url, options: .atomic)
        }
    }

    private func removeCacheEntry(for key: String) {
        let url = cacheFileURL(for: key)
        try? FileManager.default.removeItem(at: url)
    }

    private func elapsedMs(since start: Date) -> Int {
        max(0, Int((Date().timeIntervalSince(start) * 1000.0).rounded()))
    }

    private func log(_ entry: NetworkLogEntry) async {
        await MainActor.run {
            NetworkLogger.shared.record(entry)
        }
    }

    private func describeDecodingError(_ error: Error) -> String {
        guard let decodingError = error as? DecodingError else {
            return error.localizedDescription
        }
        switch decodingError {
        case .keyNotFound(let key, let context):
            return "Missing key '\(key.stringValue)' at \(codingPathString(context.codingPath))"
        case .typeMismatch(let type, let context):
            return "Type mismatch \(type) at \(codingPathString(context.codingPath))"
        case .valueNotFound(let type, let context):
            return "Null value for \(type) at \(codingPathString(context.codingPath))"
        case .dataCorrupted(let context):
            return "Corrupted data at \(codingPathString(context.codingPath)): \(context.debugDescription)"
        @unknown default:
            return decodingError.localizedDescription
        }
    }

    private func codingPathString(_ path: [CodingKey]) -> String {
        let joined = path.map(\.stringValue).joined(separator: ".")
        return joined.isEmpty ? "root" : joined
    }
}
