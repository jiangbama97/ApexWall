import Foundation
import Observation

/// A single recorded network or disk-cache telemetry request for in-app diagnostics.
public struct NetworkLogEntry: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let method: String
    public let url: String
    public let statusCode: Int?
    public let latencyMs: Int
    public let payloadBytes: Int
    public let cacheHit: Bool
    public let decodeError: String?
    public let networkError: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        method: String = "GET",
        url: String,
        statusCode: Int? = nil,
        latencyMs: Int,
        payloadBytes: Int = 0,
        cacheHit: Bool = false,
        decodeError: String? = nil,
        networkError: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.method = method
        self.url = url
        self.statusCode = statusCode
        self.latencyMs = latencyMs
        self.payloadBytes = payloadBytes
        self.cacheHit = cacheHit
        self.decodeError = decodeError
        self.networkError = networkError
    }

    public var isSuccess: Bool {
        guard decodeError == nil, networkError == nil else { return false }
        if let code = statusCode {
            return (200..<300).contains(code)
        }
        return cacheHit
    }

    public var shortPath: String {
        guard let parsed = URL(string: url) else { return url }
        let host = parsed.host ?? ""
        let query = parsed.query.map { "?\($0)" } ?? ""
        return "\(host)\(parsed.path)\(query)"
    }

    public var statusLabel: String {
        if cacheHit {
            return "CACHE"
        }
        if let code = statusCode {
            return "\(code)"
        }
        return "ERR"
    }

    public var formattedBytes: String {
        if payloadBytes >= 1_048_576 {
            return String(format: "%.1f MB", Double(payloadBytes) / 1_048_576.0)
        } else if payloadBytes >= 1_024 {
            return String(format: "%.1f KB", Double(payloadBytes) / 1_024.0)
        } else {
            return "\(payloadBytes) B"
        }
    }

    public var errorSummary: String? {
        if let decodeError, !decodeError.isEmpty {
            return "Decode: \(decodeError)"
        }
        if let networkError, !networkError.isEmpty {
            return "Network: \(networkError)"
        }
        if let code = statusCode, !(200..<300).contains(code) {
            return "HTTP \(code)"
        }
        return nil
    }
}

/// Thread-safe, main-actor observable in-memory ring buffer storing the latest 80 API requests.
@Observable
@MainActor
public final class NetworkLogger {
    public static let shared = NetworkLogger()
    public static let maxEntries = 80

    public private(set) var entries: [NetworkLogEntry] = []

    private init() {}

    public func record(_ entry: NetworkLogEntry) {
        entries.insert(entry, at: 0)
        if entries.count > Self.maxEntries {
            entries.removeLast(entries.count - Self.maxEntries)
        }
    }

    public func clear() {
        entries.removeAll()
    }

    /// Generates a plain-text diagnostic dump suitable for clipboard export.
    public func exportText(appVersion: String, cacheSummary: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var lines: [String] = [
            "=== ApexWall Network Diagnostics ===",
            "Generated: \(formatter.string(from: Date()))",
            "App Version: \(appVersion)",
            "Disk Cache: \(cacheSummary)",
            "Recorded Entries: \(entries.count) / \(Self.maxEntries)",
            "------------------------------------"
        ]

        if entries.isEmpty {
            lines.append("(No network requests recorded yet)")
        } else {
            for entry in entries {
                let ts = formatter.string(from: entry.timestamp)
                let flag = entry.cacheHit ? "CACHE" : "NET"
                let status = entry.statusCode.map(String.init) ?? "---"
                var line = "[\(ts)] \(entry.method) \(status) (\(flag)) \(entry.latencyMs)ms \(entry.formattedBytes) \(entry.url)"
                if let err = entry.errorSummary {
                    line += " | ERROR: \(err)"
                }
                lines.append(line)
            }
        }

        return lines.joined(separator: "\n")
    }
}
