import Foundation

/// Abstraction over telemetry/timing session sources so Phase 2 historical OpenF1 replay
/// can seamlessly share the engine with future live WebSocket providers.
public protocol SessionDataProvider: Sendable {
    func fetchAvailableSessions(preferredYears: [Int]) async throws -> (year: Int, sessions: [OpenF1Session])
    func loadSessionBootstrap(
        session: OpenF1Session,
        onProgress: @Sendable @MainActor (SessionLoadProgress) -> Void
    ) async throws -> SessionBootstrapPayload
    func fetchLocationWindow(
        sessionKey: Int,
        startEpoch: TimeInterval,
        endEpoch: TimeInterval
    ) async throws -> [TimedDriverLocation]
}

/// A parsed location record tagged with driver number for chunked storage.
public struct TimedDriverLocation: Sendable, Equatable {
    public let driverNumber: Int
    public let epoch: TimeInterval
    public let x: Double
    public let y: Double

    public init(driverNumber: Int, epoch: TimeInterval, x: Double, y: Double) {
        self.driverNumber = driverNumber
        self.epoch = epoch
        self.x = x
        self.y = y
    }
}

/// Curated classic/recent race entry for one-tap Pit Wall quick launch.
public struct FeaturedSessionPreset: Identifiable, Sendable, Equatable {
    public let id: Int
    public let title: String
    public let subtitle: String
    public let badge: String
    public let session: OpenF1Session
}

/// OpenF1 API service built strictly on top of the shared `APIClient` rate-limited disk cache.
/// Enforces chunked `/location` streaming (never downloads full-race coordinates at once).
public struct OpenF1Service: SessionDataProvider, Sendable {
    public static let baseURL = "https://api.openf1.org/v1"
    public static let historicalTTL: TimeInterval = 60 * 60 * 24 * 30 // 30 days for immutable past races
    public static let sessionListTTL: TimeInterval = 60 * 60 * 6      // 6 hours for session catalog

    private let client: APIClient

    public init(client: APIClient = .shared) {
        self.client = client
    }

    // MARK: - Session Catalog & Year Fallback

    /// Fetches Race and Qualifying sessions for the latest available season (2026 -> 2025 -> 2024 fallback).
    public func fetchAvailableSessions(
        preferredYears: [Int] = [2026, 2025, 2024]
    ) async throws -> (year: Int, sessions: [OpenF1Session]) {
        var lastError: Error?

        for year in preferredYears {
            do {
                let url = "\(Self.baseURL)/sessions?year=\(year)"
                let allSessions = try await client.fetch(
                    [OpenF1Session].self,
                    from: url,
                    cachePolicy: .cacheFirst(ttl: Self.sessionListTTL)
                )

                let nowEpoch = Date().timeIntervalSince1970
                let filtered = allSessions.filter { session in
                    guard session.isCancelled != true else { return false }
                    let name = session.sessionName.lowercased()
                    let isRaceOrQuali = name == "race" || name == "qualifying" || name == "sprint"
                    guard isRaceOrQuali else { return false }
                    // Only include sessions that have already started so replay data exists
                    if let start = session.startEpoch, start > nowEpoch {
                        return false
                    }
                    return true
                }
                .sorted { ($0.startEpoch ?? 0) > ($1.startEpoch ?? 0) }

                if !filtered.isEmpty {
                    return (year, filtered)
                }
            } catch {
                lastError = error
            }
        }

        if let lastError {
            throw lastError
        }
        return (preferredYears.first ?? 2026, [])
    }

    /// Selects up to 4 recent iconic Race sessions from a catalog for one-tap quick launch.
    public static func curatedPresets(from sessions: [OpenF1Session]) -> [FeaturedSessionPreset] {
        let races = sessions.filter { $0.sessionName.lowercased() == "race" }
        guard !races.isEmpty else { return [] }

        let iconicKeywords = ["yas marina", "interlagos", "são paulo", "las vegas", "singapore", "monza", "silverstone", "spa", "suzuka", "monaco"]
        var chosen: [OpenF1Session] = []

        // Always include the latest race first
        if let latest = races.first {
            chosen.append(latest)
        }

        for race in races.dropFirst() {
            guard chosen.count < 4 else { break }
            let haystack = "\(race.location ?? "") \(race.circuitShortName ?? "") \(race.countryName ?? "")".lowercased()
            if iconicKeywords.contains(where: { haystack.contains($0) }) {
                chosen.append(race)
            }
        }

        // Fill remaining slots with most recent races
        for race in races where chosen.count < 4 {
            if !chosen.contains(where: { $0.sessionKey == race.sessionKey }) {
                chosen.append(race)
            }
        }

        return chosen.enumerated().map { index, session in
            FeaturedSessionPreset(
                id: session.sessionKey,
                title: session.displayTitle,
                subtitle: "\(session.circuitShortName ?? session.countryName ?? "") · \(session.beijingStartLabel)",
                badge: index == 0 ? "LATEST" : "\(session.year)",
                session: session
            )
        }
    }

    // MARK: - Staged Lightweight Session Bootstrap (No Full-Race Location Pull!)

    public func loadSessionBootstrap(
        session: OpenF1Session,
        onProgress: @Sendable @MainActor (SessionLoadProgress) -> Void
    ) async throws -> SessionBootstrapPayload {
        let sk = session.sessionKey
        let policy: APICachePolicy = .cacheFirst(ttl: Self.historicalTTL)

        await onProgress(SessionLoadProgress(fraction: 0.12, stageTitle: "同步车手与车队名单", detail: "/drivers"))
        let drivers = try await fetchArrayOrEmpty(
            OpenF1Driver.self,
            url: "\(Self.baseURL)/drivers?session_key=\(sk)",
            policy: policy,
            allowNotFound: false
        )

        await onProgress(SessionLoadProgress(fraction: 0.28, stageTitle: "同步单圈与三段计时", detail: "/laps"))
        let laps = try await fetchArrayOrEmpty(
            OpenF1Lap.self,
            url: "\(Self.baseURL)/laps?session_key=\(sk)",
            policy: policy,
            allowNotFound: true
        )

        await onProgress(SessionLoadProgress(fraction: 0.44, stageTitle: "同步轮胎配方与胎龄", detail: "/stints"))
        let stints = try await fetchArrayOrEmpty(
            OpenF1Stint.self,
            url: "\(Self.baseURL)/stints?session_key=\(sk)",
            policy: policy,
            allowNotFound: true
        )

        await onProgress(SessionLoadProgress(fraction: 0.60, stageTitle: "同步实时名次变更", detail: "/position"))
        let positions = try await fetchArrayOrEmpty(
            OpenF1PositionSample.self,
            url: "\(Self.baseURL)/position?session_key=\(sk)",
            policy: policy,
            allowNotFound: true
        )

        await onProgress(SessionLoadProgress(fraction: 0.74, stageTitle: "同步秒差与赛会旗语", detail: "/intervals & /race_control"))
        // Note: Qualifying sessions return HTTP 404 on /intervals -> safely decoded as empty array
        let intervals = try await fetchArrayOrEmpty(
            OpenF1IntervalSample.self,
            url: "\(Self.baseURL)/intervals?session_key=\(sk)",
            policy: policy,
            allowNotFound: true
        )
        let raceControl = try await fetchArrayOrEmpty(
            OpenF1RaceControlEvent.self,
            url: "\(Self.baseURL)/race_control?session_key=\(sk)",
            policy: policy,
            allowNotFound: true
        )

        // Compute replay timeline & representative clean lap for Pit Window Radar
        let timeline = computeTimelineBounds(session: session, laps: laps, positions: positions)
        let refLapDuration = computeRepresentativeLapDuration(laps: laps)

        await onProgress(SessionLoadProgress(fraction: 0.90, stageTitle: "构建高精度静态赛道线稿", detail: "1 圈参考轨迹 /location"))
        let referenceTrackPoints = await fetchSingleLapTrackOutline(
            sessionKey: sk,
            laps: laps,
            positions: positions,
            drivers: drivers,
            fallbackStartEpoch: timeline.startEpoch,
            policy: policy
        )

        await onProgress(SessionLoadProgress(fraction: 1.0, stageTitle: "指挥台数据就绪", detail: "Ready"))

        return SessionBootstrapPayload(
            session: session,
            drivers: deduplicateDrivers(drivers),
            laps: laps,
            stints: stints,
            positions: positions,
            intervals: intervals,
            raceControl: raceControl,
            referenceTrackPoints: referenceTrackPoints,
            replayStartEpoch: timeline.startEpoch,
            replayEndEpoch: timeline.endEpoch,
            referenceLapDuration: refLapDuration,
            totalLaps: timeline.totalLaps
        )
    }

    // MARK: - Windowed /location Chunk Fetching (Anti-OOM & Cache-Friendly)

    public func fetchLocationWindow(
        sessionKey: Int,
        startEpoch: TimeInterval,
        endEpoch: TimeInterval
    ) async throws -> [TimedDriverLocation] {
        let startISO = OpenF1DateParser.formatQueryISO(startEpoch)
        let endISO = OpenF1DateParser.formatQueryISO(endEpoch)
        let url = "\(Self.baseURL)/location?session_key=\(sessionKey)&date%3E=\(startISO)&date%3C=\(endISO)"

        let samples = try await fetchArrayOrEmpty(
            OpenF1LocationSample.self,
            url: url,
            policy: .cacheFirst(ttl: Self.historicalTTL),
            allowNotFound: true
        )

        var parsed: [TimedDriverLocation] = []
        parsed.reserveCapacity(samples.count)
        for sample in samples {
            // Skip zero-origin uninitialized telemetry points
            if sample.x == 0 && sample.y == 0 { continue }
            guard let epoch = OpenF1DateParser.parseEpoch(sample.date) else { continue }
            parsed.append(TimedDriverLocation(
                driverNumber: sample.driverNumber,
                epoch: epoch,
                x: sample.x,
                y: sample.y
            ))
        }
        return parsed
    }

    // MARK: - Private Helpers

    private func fetchSingleLapTrackOutline(
        sessionKey: Int,
        laps: [OpenF1Lap],
        positions: [OpenF1PositionSample],
        drivers: [OpenF1Driver],
        fallbackStartEpoch: TimeInterval,
        policy: APICachePolicy
    ) async -> [TimedTrackPoint] {
        // Prefer a clean flying lap (lap >= 3, not pit out, realistic duration) by the eventual race leader
        let leaderNumber = positions.last(where: { $0.position == 1 })?.driverNumber
            ?? drivers.first?.driverNumber

        let cleanLaps = laps.filter { lap in
            guard lap.lapNumber >= 2,
                  lap.isPitOutLap != true,
                  let duration = lap.lapDuration,
                  duration >= 50.0 && duration <= 155.0,
                  lap.startEpoch != nil else {
                return false
            }
            return true
        }

        let targetLap: OpenF1Lap? =
            cleanLaps.first(where: { $0.driverNumber == leaderNumber && $0.lapNumber >= 4 })
            ?? cleanLaps.first(where: { $0.driverNumber == leaderNumber })
            ?? cleanLaps.first

        let driverNum: Int
        let windowStart: TimeInterval
        let windowEnd: TimeInterval

        if let lap = targetLap, let start = lap.startEpoch, let duration = lap.lapDuration {
            driverNum = lap.driverNumber
            windowStart = start - 1.0
            windowEnd = start + duration + 1.5
        } else if let fallbackDriver = leaderNumber {
            driverNum = fallbackDriver
            windowStart = fallbackStartEpoch + 30.0
            windowEnd = fallbackStartEpoch + 135.0
        } else {
            return []
        }

        let startISO = OpenF1DateParser.formatQueryISO(windowStart)
        let endISO = OpenF1DateParser.formatQueryISO(windowEnd)
        let url = "\(Self.baseURL)/location?session_key=\(sessionKey)&driver_number=\(driverNum)&date%3E=\(startISO)&date%3C=\(endISO)"

        guard let samples = try? await fetchArrayOrEmpty(
            OpenF1LocationSample.self,
            url: url,
            policy: policy,
            allowNotFound: true
        ) else {
            return []
        }

        var points: [TimedTrackPoint] = []
        points.reserveCapacity(samples.count)
        for sample in samples {
            if sample.x == 0 && sample.y == 0 { continue }
            guard let epoch = OpenF1DateParser.parseEpoch(sample.date) else { continue }
            points.append(TimedTrackPoint(epoch: epoch, x: sample.x, y: sample.y))
        }
        return points.sorted { $0.epoch < $1.epoch }
    }

    private func fetchArrayOrEmpty<T: Decodable & Sendable>(
        _ type: T.Type,
        url: String,
        policy: APICachePolicy,
        allowNotFound: Bool
    ) async throws -> [T] {
        do {
            return try await client.fetch([T].self, from: url, cachePolicy: policy)
        } catch let apiError as APIError {
            if allowNotFound, case .httpStatus(404, _) = apiError {
                return []
            }
            throw apiError
        }
    }

    private func deduplicateDrivers(_ drivers: [OpenF1Driver]) -> [OpenF1Driver] {
        var seen: Set<Int> = []
        var unique: [OpenF1Driver] = []
        for driver in drivers {
            if seen.insert(driver.driverNumber).inserted {
                unique.append(driver)
            }
        }
        return unique
    }

    private func computeTimelineBounds(
        session: OpenF1Session,
        laps: [OpenF1Lap],
        positions: [OpenF1PositionSample]
    ) -> (startEpoch: TimeInterval, endEpoch: TimeInterval, totalLaps: Int) {
        let totalLaps = max(1, laps.map(\.lapNumber).max() ?? 1)

        let lapStarts = laps.compactMap(\.startEpoch)
        let earliestLapStart = lapStarts.min()

        var latestLapEnd: TimeInterval?
        for lap in laps {
            if let start = lap.startEpoch {
                let end = start + (lap.lapDuration ?? 95.0)
                if let currentMax = latestLapEnd {
                    if end > currentMax { latestLapEnd = end }
                } else {
                    latestLapEnd = end
                }
            }
        }

        let posEpochs = positions.compactMap { OpenF1DateParser.parseEpoch($0.date) }

        let startEpoch = earliestLapStart
            ?? session.startEpoch
            ?? posEpochs.min()
            ?? Date().timeIntervalSince1970

        let rawEnd = latestLapEnd
            ?? session.endEpoch
            ?? posEpochs.max()
            ?? (startEpoch + 5400.0)

        let endEpoch = max(startEpoch + 60.0, rawEnd + 10.0)
        return (startEpoch, endEpoch, totalLaps)
    }

    private func computeRepresentativeLapDuration(laps: [OpenF1Lap]) -> Double {
        let valid = laps
            .filter { $0.isPitOutLap != true }
            .compactMap(\.lapDuration)
            .filter { $0 >= 55.0 && $0 <= 155.0 }
            .sorted()

        guard !valid.isEmpty else { return 90.0 }
        // 35th percentile closely tracks clean racing pace without SC distortion
        let idx = min(valid.count - 1, Int(Double(valid.count) * 0.35))
        return valid[idx]
    }
}
