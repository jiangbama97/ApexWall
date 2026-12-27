import CoreGraphics
import Foundation
import Observation

// MARK: - Indexed Session Timeline (Non-Observed High-Speed Lookup)

private struct IndexedPosition: Sendable {
    let epoch: TimeInterval
    let position: Int
}

private struct IndexedInterval: Sendable {
    let epoch: TimeInterval
    let gapToLeader: OpenF1GapValue
    let interval: OpenF1GapValue
}

private struct IndexedLap: Sendable {
    let lapNumber: Int
    let startEpoch: TimeInterval
    let endEpoch: TimeInterval
    let lapDuration: Double?
    let isPitOutLap: Bool
    let sector1: SectorPerformance
    let sector2: SectorPerformance
    let sector3: SectorPerformance
}

private struct IndexedFlagEvent: Sendable {
    let epoch: TimeInterval
    let flag: TrackFlagState
}

private struct SessionTimelineIndex: Sendable {
    let drivers: [OpenF1Driver]
    let driversByNumber: [Int: OpenF1Driver]
    let positionsByDriver: [Int: [IndexedPosition]]
    let intervalsByDriver: [Int: [IndexedInterval]]
    let lapsByDriver: [Int: [IndexedLap]]
    let stintsByDriver: [Int: [OpenF1Stint]]
    let flagEvents: [IndexedFlagEvent]
    let replayStartEpoch: TimeInterval
    let replayEndEpoch: TimeInterval
    let referenceLapDuration: Double
    let totalLaps: Int

    static func build(from payload: SessionBootstrapPayload) -> SessionTimelineIndex {
        var driverMap: [Int: OpenF1Driver] = [:]
        for driver in payload.drivers {
            driverMap[driver.driverNumber] = driver
        }

        // Group & sort positions
        var posMap: [Int: [IndexedPosition]] = [:]
        for item in payload.positions {
            guard let epoch = OpenF1DateParser.parseEpoch(item.date) else { continue }
            posMap[item.driverNumber, default: []].append(IndexedPosition(epoch: epoch, position: item.position))
        }
        for key in posMap.keys {
            posMap[key]?.sort { $0.epoch < $1.epoch }
        }

        // Group & sort intervals
        var intMap: [Int: [IndexedInterval]] = [:]
        for item in payload.intervals {
            guard let epoch = OpenF1DateParser.parseEpoch(item.date) else { continue }
            intMap[item.driverNumber, default: []].append(IndexedInterval(
                epoch: epoch,
                gapToLeader: item.gapToLeader ?? .none,
                interval: item.interval ?? .none
            ))
        }
        for key in intMap.keys {
            intMap[key]?.sort { $0.epoch < $1.epoch }
        }

        // Group & sort stints
        var stintMap: [Int: [OpenF1Stint]] = [:]
        for stint in payload.stints {
            stintMap[stint.driverNumber, default: []].append(stint)
        }
        for key in stintMap.keys {
            stintMap[key]?.sort { ($0.lapStart ?? 0) < ($1.lapStart ?? 0) }
        }

        // Compute session-best & personal-best sector benchmarks as laps unfold chronologically
        let lapsWithEpochs: [(lap: OpenF1Lap, startEpoch: TimeInterval)] = payload.laps
            .compactMap { lap in
                guard let start = lap.startEpoch else { return nil }
                return (lap, start)
            }
            .sorted { $0.startEpoch < $1.startEpoch }

        var overallBestS1 = Double.greatestFiniteMagnitude
        var overallBestS2 = Double.greatestFiniteMagnitude
        var overallBestS3 = Double.greatestFiniteMagnitude
        var personalBestS1: [Int: Double] = [:]
        var personalBestS2: [Int: Double] = [:]
        var personalBestS3: [Int: Double] = [:]

        var lapMap: [Int: [IndexedLap]] = [:]
        for entry in lapsWithEpochs {
            let lap = entry.lap
            let dn = lap.driverNumber
            let duration = lap.lapDuration ?? payload.referenceLapDuration
            let endEpoch = entry.startEpoch + duration

            let s1 = evaluateSector(
                segments: lap.segmentsSector1,
                duration: lap.durationSector1,
                overallBest: &overallBestS1,
                personalBest: &personalBestS1[dn]
            )
            let s2 = evaluateSector(
                segments: lap.segmentsSector2,
                duration: lap.durationSector2,
                overallBest: &overallBestS2,
                personalBest: &personalBestS2[dn]
            )
            let s3 = evaluateSector(
                segments: lap.segmentsSector3,
                duration: lap.durationSector3,
                overallBest: &overallBestS3,
                personalBest: &personalBestS3[dn]
            )

            lapMap[dn, default: []].append(IndexedLap(
                lapNumber: lap.lapNumber,
                startEpoch: entry.startEpoch,
                endEpoch: endEpoch,
                lapDuration: lap.lapDuration,
                isPitOutLap: lap.isPitOutLap ?? false,
                sector1: s1,
                sector2: s2,
                sector3: s3
            ))
        }
        for key in lapMap.keys {
            lapMap[key]?.sort { $0.startEpoch < $1.startEpoch }
        }

        // Parse track flag timeline from race control events
        var flags: [IndexedFlagEvent] = []
        for event in payload.raceControl {
            guard let epoch = OpenF1DateParser.parseEpoch(event.date) else { continue }
            if let mapped = mapFlagState(event: event) {
                flags.append(IndexedFlagEvent(epoch: epoch, flag: mapped))
            }
        }
        flags.sort { $0.epoch < $1.epoch }

        return SessionTimelineIndex(
            drivers: payload.drivers,
            driversByNumber: driverMap,
            positionsByDriver: posMap,
            intervalsByDriver: intMap,
            lapsByDriver: lapMap,
            stintsByDriver: stintMap,
            flagEvents: flags,
            replayStartEpoch: payload.replayStartEpoch,
            replayEndEpoch: payload.replayEndEpoch,
            referenceLapDuration: payload.referenceLapDuration,
            totalLaps: payload.totalLaps
        )
    }

    private static func evaluateSector(
        segments: [Int?]?,
        duration: Double?,
        overallBest: inout Double,
        personalBest: inout Double?
    ) -> SectorPerformance {
        // First check explicit OpenF1 mini-sector telemetry codes (2051 purple, 2049 green, 2048 yellow, 2064 pit)
        if let segments {
            let codes = segments.compactMap { $0 }.filter { $0 > 0 }
            if !codes.isEmpty {
                if codes.contains(2064) { return .pit }
                if codes.contains(2051) {
                    if let d = duration, d < overallBest { overallBest = d }
                    if let d = duration, d < (personalBest ?? .greatestFiniteMagnitude) { personalBest = d }
                    return .purple
                }
                if codes.contains(2049) {
                    if let d = duration, d < (personalBest ?? .greatestFiniteMagnitude) { personalBest = d }
                    return .green
                }
                if codes.contains(2048) {
                    return .yellow
                }
            }
        }

        // Fallback to duration benchmark comparison
        guard let duration, duration > 5.0 else { return .none }
        if duration < overallBest {
            overallBest = duration
            personalBest = duration
            return .purple
        }
        if duration < (personalBest ?? .greatestFiniteMagnitude) {
            personalBest = duration
            return .green
        }
        return .yellow
    }

    private static func mapFlagState(event: OpenF1RaceControlEvent) -> TrackFlagState? {
        let category = (event.category ?? "").uppercased()
        let flag = (event.flag ?? "").uppercased()
        let message = (event.message ?? "").uppercased()

        if category == "SAFETYCAR" || message.contains("SAFETY CAR") {
            if message.contains("VIRTUAL") || message.contains("VSC") {
                if message.contains("ENDING") || message.contains("DEPLOYED") == false && message.contains("CLEAR") {
                    return .green
                }
                return .vsc
            }
            if message.contains("IN THIS LAP") || message.contains("ENDING") {
                return .green
            }
            return .safetyCar
        }

        switch flag {
        case "CHEQUERED":
            return .chequered
        case "RED":
            return .red
        case "DOUBLE YELLOW":
            return .doubleYellow
        case "YELLOW":
            return .yellow
        case "GREEN", "CLEAR":
            return .green
        default:
            return nil
        }
    }

    // MARK: - Fast Binary Search Queries

    func latestPosition(driverNumber: Int, at epoch: TimeInterval) -> Int? {
        guard let list = positionsByDriver[driverNumber], !list.isEmpty else { return nil }
        let idx = upperBound(list.count) { list[$0].epoch <= epoch }
        if idx > 0 {
            return list[idx - 1].position
        }
        return list.first?.position
    }

    func latestInterval(driverNumber: Int, at epoch: TimeInterval) -> (gap: OpenF1GapValue, interval: OpenF1GapValue) {
        guard let list = intervalsByDriver[driverNumber], !list.isEmpty else {
            return (.none, .none)
        }
        let idx = upperBound(list.count) { list[$0].epoch <= epoch }
        if idx > 0 {
            let sample = list[idx - 1]
            return (sample.gapToLeader, sample.interval)
        }
        return (.none, .none)
    }

    /// Linearly interpolated numeric gap-to-leader for silky 120fps Pit Window Radar dots.
    func interpolatedGapSeconds(driverNumber: Int, at epoch: TimeInterval) -> (seconds: Double?, isLapped: Bool) {
        guard let list = intervalsByDriver[driverNumber], !list.isEmpty else {
            return (nil, false)
        }
        let idx = upperBound(list.count) { list[$0].epoch <= epoch }
        guard idx > 0 else {
            let first = list[0].gapToLeader
            return (first.numericSeconds, first.lappedText != nil)
        }

        let prev = list[idx - 1]
        if let lapped = prev.gapToLeader.lappedText, !lapped.isEmpty {
            return (nil, true)
        }
        guard let g1 = prev.gapToLeader.numericSeconds else {
            return (nil, false)
        }

        if idx < list.count {
            let next = list[idx]
            let dt = next.epoch - prev.epoch
            if dt > 0.001 && dt <= 15.0, let g2 = next.gapToLeader.numericSeconds {
                let t = min(1.0, max(0.0, (epoch - prev.epoch) / dt))
                return (g1 + (g2 - g1) * t, false)
            }
        }
        return (g1, false)
    }

    func currentLap(driverNumber: Int, at epoch: TimeInterval) -> IndexedLap? {
        guard let list = lapsByDriver[driverNumber], !list.isEmpty else { return nil }
        let idx = upperBound(list.count) { list[$0].startEpoch <= epoch }
        if idx > 0 {
            return list[idx - 1]
        }
        return list.first
    }

    func latestCompletedLap(driverNumber: Int, at epoch: TimeInterval) -> IndexedLap? {
        guard let list = lapsByDriver[driverNumber], !list.isEmpty else { return nil }
        let idx = upperBound(list.count) { list[$0].endEpoch <= epoch }
        if idx > 0 {
            return list[idx - 1]
        }
        return nil
    }

    func stint(driverNumber: Int, lapNumber: Int) -> OpenF1Stint? {
        guard let list = stintsByDriver[driverNumber], !list.isEmpty else { return nil }
        if let exact = list.last(where: { lapNumber >= ($0.lapStart ?? 1) && lapNumber <= ($0.lapEnd ?? 999) }) {
            return exact
        }
        return list.last(where: { lapNumber >= ($0.lapStart ?? 1) }) ?? list.first
    }

    func trackFlag(at epoch: TimeInterval) -> TrackFlagState {
        guard !flagEvents.isEmpty else { return .green }
        let idx = upperBound(flagEvents.count) { flagEvents[$0].epoch <= epoch }
        if idx > 0 {
            return flagEvents[idx - 1].flag
        }
        return .green
    }

    private func upperBound(_ count: Int, predicate: (Int) -> Bool) -> Int {
        var low = 0
        var high = count
        while low < high {
            let mid = (low + high) / 2
            if predicate(mid) {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }
}

// MARK: - Quantized LRU Location Chunk Cache (Anti-OOM 100s Windows)

private final class LocationChunkStore {
    static let chunkDuration: TimeInterval = 100.0
    static let chunkOverlap: TimeInterval = 2.5
    static let maxResidentChunks = 6

    private var chunks: [Int: [Int: [TimedTrackPoint]]] = [:]
    private var lruOrder: [Int] = []
    private var inFlight: Set<Int> = []

    func reset() {
        chunks.removeAll()
        lruOrder.removeAll()
        inFlight.removeAll()
    }

    func chunkIndex(for epoch: TimeInterval, replayStart: TimeInterval) -> Int {
        max(0, Int(floor((epoch - replayStart) / Self.chunkDuration)))
    }

    func windowBounds(for chunkIndex: Int, replayStart: TimeInterval, replayEnd: TimeInterval) -> (start: TimeInterval, end: TimeInterval) {
        let rawStart = replayStart + Double(chunkIndex) * Self.chunkDuration
        let rawEnd = rawStart + Self.chunkDuration
        return (
            max(replayStart - 4.0, rawStart - Self.chunkOverlap),
            min(replayEnd + 6.0, rawEnd + Self.chunkOverlap)
        )
    }

    func hasChunk(_ index: Int) -> Bool {
        chunks[index] != nil
    }

    func isFetching(_ index: Int) -> Bool {
        inFlight.contains(index)
    }

    func markFetching(_ index: Int) {
        inFlight.insert(index)
    }

    func finishFetching(_ index: Int) {
        inFlight.remove(index)
    }

    func store(chunkIndex: Int, locations: [TimedDriverLocation]) {
        var grouped: [Int: [TimedTrackPoint]] = [:]
        for item in locations {
            grouped[item.driverNumber, default: []].append(
                TimedTrackPoint(epoch: item.epoch, x: item.x, y: item.y)
            )
        }
        for key in grouped.keys {
            grouped[key]?.sort { $0.epoch < $1.epoch }
        }

        chunks[chunkIndex] = grouped
        touch(chunkIndex)
        evictIfNeeded()
    }

    func samples(for driverNumber: Int, chunkIndex: Int) -> [TimedTrackPoint]? {
        chunks[chunkIndex]?[driverNumber]
    }

    private func touch(_ index: Int) {
        if let pos = lruOrder.firstIndex(of: index) {
            lruOrder.remove(at: pos)
        }
        lruOrder.append(index)
    }

    private func evictIfNeeded() {
        while lruOrder.count > Self.maxResidentChunks {
            let oldest = lruOrder.removeFirst()
            chunks.removeValue(forKey: oldest)
        }
    }
}

// MARK: - Decoupled High-Frequency / Low-Frequency Race Session Engine

/// Pit Wall replay engine with strict separation between:
/// - **Low-frequency `@Observable` UI state** (timing tower, lap counter, track flag, scrubber updated at ~2Hz or on user interaction)
/// - **High-frequency `@ObservationIgnored` clock & chunk store** (queried directly at 60–120fps by `TimelineView` + `Canvas` without triggering SwiftUI view-tree diffs)
@Observable
@MainActor
public final class RaceSessionEngine {
    // MARK: - Low-Frequency Observable State (Timing Tower & Controls)

    public private(set) var availableYear: Int = 2026
    public private(set) var availableSessions: [OpenF1Session] = []
    public private(set) var featuredPresets: [FeaturedSessionPreset] = []
    public private(set) var isCatalogLoading: Bool = false

    public private(set) var currentSession: OpenF1Session?
    public private(set) var trackGeometry: NormalizedTrackGeometry = .empty

    public private(set) var isLoadingSession: Bool = false
    public private(set) var loadProgress: SessionLoadProgress = SessionLoadProgress(fraction: 0, stageTitle: "准备就绪", detail: "")
    public private(set) var errorMessage: String?

    public private(set) var isPlaying: Bool = false
    public private(set) var playbackSpeed: ReplaySpeed = .x1
    public private(set) var isLocationBuffering: Bool = false

    public private(set) var currentLap: Int = 1
    public private(set) var totalLaps: Int = 1
    public private(set) var trackFlag: TrackFlagState = .green
    public private(set) var timingRows: [TimingRowSnapshot] = []
    public private(set) var pitExitSummary: PitExitPrediction?

    public private(set) var scrubberProgress: Double = 0.0
    public private(set) var elapsedTimeLabel: String = "00:00"

    public var focusedDriverNumber: Int?
    public var gapDisplayMode: GapDisplayMode = .gap
    public var pitLossSeconds: Double = 21.5

    /// Placeholder anti-spoiler broadcast sync delay (seconds) reserved for future live WebSocket mode.
    public var spoilerDelaySeconds: TimeInterval = 0.0

    // MARK: - High-Frequency Non-Observed State (120fps Canvas Clock & Chunk Store)

    @ObservationIgnored private let provider: SessionDataProvider
    @ObservationIgnored private var index: SessionTimelineIndex?
    @ObservationIgnored private let locationStore = LocationChunkStore()

    @ObservationIgnored private var anchorWallDate: Date = Date()
    @ObservationIgnored private var anchorSessionEpoch: TimeInterval = 0
    @ObservationIgnored private var isUserScrubbing: Bool = false

    @ObservationIgnored private var heartbeatTask: Task<Void, Never>?
    @ObservationIgnored private var sessionLoadTask: Task<Void, Never>?
    @ObservationIgnored private var chunkFetchTasks: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var hasInitializedCatalog: Bool = false

    public init(provider: SessionDataProvider = OpenF1Service()) {
        self.provider = provider
    }

    // MARK: - Lifecycle & Session Loading

    public func loadInitialIfNeeded() async {
        guard !hasInitializedCatalog else { return }
        hasInitializedCatalog = true
        await loadSessionCatalog(autoOpenDefault: true)
    }

    public func loadSessionCatalog(preferredYears: [Int] = [2026, 2025, 2024], autoOpenDefault: Bool = false) async {
        guard !isCatalogLoading else { return }
        isCatalogLoading = true
        errorMessage = nil

        do {
            let result = try await provider.fetchAvailableSessions(preferredYears: preferredYears)
            self.availableYear = result.year
            self.availableSessions = result.sessions
            self.featuredPresets = OpenF1Service.curatedPresets(from: result.sessions)
            self.isCatalogLoading = false

            if autoOpenDefault, currentSession == nil, let defaultSession = featuredPresets.first?.session ?? result.sessions.first {
                await selectSession(defaultSession)
            }
        } catch {
            self.isCatalogLoading = false
            self.errorMessage = error.localizedDescription
        }
    }

    public func selectSession(_ session: OpenF1Session) async {
        stopPlaybackLoop()
        cancelChunkFetches()
        sessionLoadTask?.cancel()

        isPlaying = false
        isLoadingSession = true
        errorMessage = nil
        currentSession = session
        timingRows = []
        pitExitSummary = nil
        trackGeometry = .empty
        locationStore.reset()
        loadProgress = SessionLoadProgress(fraction: 0.05, stageTitle: "连接 OpenF1 遥测源", detail: session.displayTitle)

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let payload = try await self.provider.loadSessionBootstrap(session: session) { [weak self] progress in
                    self?.loadProgress = progress
                }
                guard !Task.isCancelled else { return }

                // Build fast lookup indices off the main actor so UI stays responsive
                let builtIndex = await Task.detached(priority: .userInitiated) {
                    SessionTimelineIndex.build(from: payload)
                }.value
                let builtGeometry = await Task.detached(priority: .userInitiated) {
                    TrackInterpolator.buildGeometry(from: payload.referenceTrackPoints)
                }.value
                guard !Task.isCancelled else { return }

                self.index = builtIndex
                self.trackGeometry = builtGeometry
                self.totalLaps = builtIndex.totalLaps
                self.anchorSessionEpoch = builtIndex.replayStartEpoch + min(12.0, (builtIndex.replayEndEpoch - builtIndex.replayStartEpoch) * 0.01)
                self.anchorWallDate = Date()

                // Snapshot initial low-frequency state & focus P1 by default
                self.refreshLowFrequencyState(at: self.anchorSessionEpoch)
                if self.focusedDriverNumber == nil || builtIndex.driversByNumber[self.focusedDriverNumber ?? -1] == nil {
                    self.focusedDriverNumber = self.timingRows.first?.driverNumber ?? builtIndex.drivers.first?.driverNumber
                    self.refreshPitExitSummary(at: self.anchorSessionEpoch)
                }

                self.isLoadingSession = false

                // Immediately fetch the first 100s location chunk for instant Track Map car dots
                self.ensureLocationChunks(around: self.anchorSessionEpoch)
            } catch {
                guard !Task.isCancelled else { return }
                self.isLoadingSession = false
                self.errorMessage = error.localizedDescription
            }
        }
        sessionLoadTask = task
        await task.value
    }

    // MARK: - Playback Controls

    public func togglePlayPause() {
        guard index != nil else { return }
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    public func play() {
        guard let index else { return }
        if anchorSessionEpoch >= index.replayEndEpoch - 0.5 {
            anchorSessionEpoch = index.replayStartEpoch
        }
        anchorWallDate = Date()
        isPlaying = true
        ensureLocationChunks(around: anchorSessionEpoch)
        startPlaybackLoop()
    }

    public func pause() {
        guard isPlaying else { return }
        let nowEpoch = liveSessionEpoch(at: Date())
        anchorSessionEpoch = nowEpoch
        anchorWallDate = Date()
        isPlaying = false
        stopPlaybackLoop()
        refreshLowFrequencyState(at: nowEpoch)
    }

    public func setSpeed(_ speed: ReplaySpeed) {
        let now = Date()
        if isPlaying {
            anchorSessionEpoch = liveSessionEpoch(at: now)
            anchorWallDate = now
        }
        playbackSpeed = speed
    }

    public func cycleSpeed() {
        setSpeed(playbackSpeed.next)
    }

    public func beginScrubbing() {
        let now = Date()
        if isPlaying {
            anchorSessionEpoch = liveSessionEpoch(at: now)
            anchorWallDate = now
        }
        isUserScrubbing = true
    }

    public func scrub(to normalizedProgress: Double) {
        guard let index else { return }
        let clamped = min(1.0, max(0.0, normalizedProgress))
        let targetEpoch = index.replayStartEpoch + clamped * (index.replayEndEpoch - index.replayStartEpoch)
        anchorSessionEpoch = targetEpoch
        anchorWallDate = Date()
        scrubberProgress = clamped
        refreshLowFrequencyState(at: targetEpoch)
    }

    public func endScrubbing(at normalizedProgress: Double) {
        scrub(to: normalizedProgress)
        isUserScrubbing = false
        ensureLocationChunks(around: anchorSessionEpoch)
    }

    // MARK: - Pit Wall User Interactions

    public func focusDriver(_ driverNumber: Int) {
        focusedDriverNumber = driverNumber
        refreshPitExitSummary(at: liveSessionEpoch(at: Date()))
    }

    public func toggleGapDisplayMode() {
        gapDisplayMode = gapDisplayMode.toggled
    }

    public func adjustPitLoss(by delta: Double) {
        let updated = (pitLossSeconds + delta).roundedToHalfSecond()
        pitLossSeconds = min(35.0, max(12.0, updated))
        refreshPitExitSummary(at: liveSessionEpoch(at: Date()))
    }

    // MARK: - High-Frequency 120fps Sampling (Called inside TimelineView Canvas — Zero Observable Writes)

    /// Exact replay timestamp at `wallDate`, smoothly advancing at `playbackSpeed` without mutating `@Observable` state.
    public func liveSessionEpoch(at wallDate: Date) -> TimeInterval {
        guard let index else { return anchorSessionEpoch }
        let rawEpoch: TimeInterval
        if isPlaying && !isUserScrubbing {
            let dt = max(0, wallDate.timeIntervalSince(anchorWallDate))
            rawEpoch = anchorSessionEpoch + dt * playbackSpeed.rawValue
        } else {
            rawEpoch = anchorSessionEpoch
        }
        let adjusted = rawEpoch - spoilerDelaySeconds
        return min(index.replayEndEpoch, max(index.replayStartEpoch, adjusted))
    }

    /// Computes interpolated 20–22 car positions on the normalized track at 60–120fps.
    public func interpolatedCarFrames(at wallDate: Date) -> [TrackCarFrame] {
        guard let index, !trackGeometry.isEmpty else { return [] }
        let epoch = liveSessionEpoch(at: wallDate)
        let chunkIdx = locationStore.chunkIndex(for: epoch, replayStart: index.replayStartEpoch)

        var frames: [TrackCarFrame] = []
        frames.reserveCapacity(index.drivers.count)

        for driver in index.drivers {
            let dn = driver.driverNumber
            let rawPos: (x: Double, y: Double)? =
                interpolateInChunk(driverNumber: dn, chunkIndex: chunkIdx, epoch: epoch)
                ?? interpolateInChunk(driverNumber: dn, chunkIndex: max(0, chunkIdx - 1), epoch: epoch)
                ?? interpolateInChunk(driverNumber: dn, chunkIndex: chunkIdx + 1, epoch: epoch)

            guard let rawPos else { continue }
            let normalized = trackGeometry.normalizeRaw(x: rawPos.x, y: rawPos.y)
            let position = index.latestPosition(driverNumber: dn, at: epoch) ?? 99

            frames.append(TrackCarFrame(
                driverNumber: dn,
                acronym: driver.acronym,
                teamName: driver.teamName ?? "",
                teamColourHex: driver.teamColour,
                position: position,
                normalizedPoint: normalized,
                isFocused: dn == focusedDriverNumber
            ))
        }

        // Draw backmarkers first so leaders & focused driver render crisp on top
        frames.sort { lhs, rhs in
            if lhs.isFocused != rhs.isFocused {
                return !lhs.isFocused
            }
            return lhs.position > rhs.position
        }
        return frames
    }

    /// Computes live 120fps 360° Pit Window Radar car dots around the focused driver.
    public func livePitWindowFrame(at wallDate: Date) -> PitWindowFrame {
        guard let index else { return .empty }
        let epoch = liveSessionEpoch(at: wallDate)

        var entries: [(driverNumber: Int, acronym: String, teamName: String, teamColourHex: String?, position: Int, gapToLeaderSeconds: Double?, isLapped: Bool)] = []
        entries.reserveCapacity(index.drivers.count)

        for driver in index.drivers {
            let dn = driver.driverNumber
            let pos = index.latestPosition(driverNumber: dn, at: epoch) ?? 99
            let gapSample = index.interpolatedGapSeconds(driverNumber: dn, at: epoch)
            let gapSeconds: Double? = pos == 1 ? 0.0 : gapSample.seconds

            entries.append((
                driverNumber: dn,
                acronym: driver.acronym,
                teamName: driver.teamName ?? "",
                teamColourHex: driver.teamColour,
                position: pos,
                gapToLeaderSeconds: gapSeconds,
                isLapped: gapSample.isLapped
            ))
        }

        return TrackInterpolator.buildPitWindow(
            cars: entries,
            focusedDriverNumber: focusedDriverNumber,
            pitLossSeconds: pitLossSeconds,
            referenceLapDuration: index.referenceLapDuration
        )
    }

    private func interpolateInChunk(driverNumber: Int, chunkIndex: Int, epoch: TimeInterval) -> (x: Double, y: Double)? {
        guard let samples = locationStore.samples(for: driverNumber, chunkIndex: chunkIndex) else {
            return nil
        }
        return TrackInterpolator.interpolate(samples: samples, at: epoch)
    }

    // MARK: - Low-Frequency 2Hz Heartbeat (Updates Timing Tower & Triggers Prefetch)

    private func startPlaybackLoop() {
        stopPlaybackLoop()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000) // 2Hz low-frequency UI tick
                guard !Task.isCancelled, let self else { break }
                guard self.isPlaying, !self.isUserScrubbing, let index = self.index else { continue }

                let nowEpoch = self.liveSessionEpoch(at: Date())
                self.refreshLowFrequencyState(at: nowEpoch)
                self.ensureLocationChunks(around: nowEpoch)

                if nowEpoch >= index.replayEndEpoch - 0.1 {
                    self.anchorSessionEpoch = index.replayEndEpoch
                    self.isPlaying = false
                    break
                }
            }
        }
    }

    private func stopPlaybackLoop() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
    }

    private func refreshLowFrequencyState(at epoch: TimeInterval) {
        guard let index else { return }

        let totalSpan = max(1.0, index.replayEndEpoch - index.replayStartEpoch)
        let elapsed = max(0.0, epoch - index.replayStartEpoch)
        if !isUserScrubbing {
            scrubberProgress = min(1.0, max(0.0, elapsed / totalSpan))
        }
        elapsedTimeLabel = formatElapsed(elapsed)
        trackFlag = index.trackFlag(at: epoch)

        var rows: [TimingRowSnapshot] = []
        rows.reserveCapacity(index.drivers.count)
        var leaderLap = 1

        for driver in index.drivers {
            let dn = driver.driverNumber
            let pos = index.latestPosition(driverNumber: dn, at: epoch) ?? 99
            let currentLapObj = index.currentLap(driverNumber: dn, at: epoch)
            let completedLapObj = index.latestCompletedLap(driverNumber: dn, at: epoch)
            let lapNum = currentLapObj?.lapNumber ?? 1
            if pos == 1 {
                leaderLap = max(leaderLap, lapNum)
            }

            let stint = index.stint(driverNumber: dn, lapNumber: lapNum)
            let compound = TyreCompound(apiString: stint?.compound)
            let stintStartLap = stint?.lapStart ?? 1
            let startAge = stint?.tyreAgeAtStart ?? 0
            let tyreAge = max(0, startAge + max(0, lapNum - stintStartLap))

            let intervalPair = index.latestInterval(driverNumber: dn, at: epoch)
            let sectorSource = completedLapObj ?? currentLapObj
            let isInPit = (currentLapObj?.isPitOutLap == true) && ((epoch - (currentLapObj?.startEpoch ?? 0)) < 18.0)

            rows.append(TimingRowSnapshot(
                driverNumber: dn,
                position: pos,
                acronym: driver.acronym,
                fullName: driver.displayName,
                teamName: driver.teamName ?? "",
                teamColourHex: driver.teamColour,
                compound: compound,
                tyreAgeLaps: tyreAge,
                currentLapNumber: lapNum,
                gapToLeader: pos == 1 ? .seconds(0) : intervalPair.gap,
                intervalToAhead: pos == 1 ? .seconds(0) : intervalPair.interval,
                sector1: sectorSource?.sector1 ?? .none,
                sector2: sectorSource?.sector2 ?? .none,
                sector3: sectorSource?.sector3 ?? .none,
                lastLapDuration: completedLapObj?.lapDuration,
                isInPit: isInPit
            ))
        }

        rows.sort { lhs, rhs in
            if lhs.position != rhs.position {
                return lhs.position < rhs.position
            }
            return lhs.driverNumber < rhs.driverNumber
        }

        currentLap = min(totalLaps, max(1, leaderLap))
        timingRows = rows
        refreshPitExitSummary(at: epoch)
    }

    private func refreshPitExitSummary(at epoch: TimeInterval) {
        let frame = livePitWindowFrame(at: Date())
        // Re-evaluate directly at explicit epoch when paused/scrubbing for exact alignment
        if !isPlaying {
            guard let index else { return }
            let entries = index.drivers.map { driver -> (driverNumber: Int, acronym: String, teamName: String, teamColourHex: String?, position: Int, gapToLeaderSeconds: Double?, isLapped: Bool) in
                let dn = driver.driverNumber
                let pos = index.latestPosition(driverNumber: dn, at: epoch) ?? 99
                let gapSample = index.interpolatedGapSeconds(driverNumber: dn, at: epoch)
                return (dn, driver.acronym, driver.teamName ?? "", driver.teamColour, pos, pos == 1 ? 0.0 : gapSample.seconds, gapSample.isLapped)
            }
            pitExitSummary = TrackInterpolator.buildPitWindow(
                cars: entries,
                focusedDriverNumber: focusedDriverNumber,
                pitLossSeconds: pitLossSeconds,
                referenceLapDuration: index.referenceLapDuration
            ).prediction
        } else {
            pitExitSummary = frame.prediction
        }
    }

    // MARK: - Windowed Chunk Fetching & Background Prefetch

    private func ensureLocationChunks(around epoch: TimeInterval) {
        guard let index, let session = currentSession else { return }
        let currentIdx = locationStore.chunkIndex(for: epoch, replayStart: index.replayStartEpoch)
        let maxChunkIdx = locationStore.chunkIndex(for: index.replayEndEpoch, replayStart: index.replayStartEpoch)

        // Cancel distant stale fetches if user scrubbed far away
        for (idx, task) in chunkFetchTasks where abs(idx - currentIdx) > 2 {
            task.cancel()
            chunkFetchTasks.removeValue(forKey: idx)
            locationStore.finishFetching(idx)
        }

        if !locationStore.hasChunk(currentIdx) {
            isLocationBuffering = true
            fetchChunk(index: currentIdx, sessionKey: session.sessionKey, timeline: index, isPrimary: true)
        } else {
            isLocationBuffering = false
        }

        // Silently prefetch next 100s chunk once past halfway (or immediately after current is ready)
        let chunkOffset = (epoch - index.replayStartEpoch) - Double(currentIdx) * LocationChunkStore.chunkDuration
        let shouldPrefetchNext = (currentIdx + 1 <= maxChunkIdx) && (chunkOffset >= LocationChunkStore.chunkDuration * 0.45 || locationStore.hasChunk(currentIdx))
        if shouldPrefetchNext && !locationStore.hasChunk(currentIdx + 1) {
            fetchChunk(index: currentIdx + 1, sessionKey: session.sessionKey, timeline: index, isPrimary: false)
        }
    }

    private func fetchChunk(index chunkIdx: Int, sessionKey: Int, timeline: SessionTimelineIndex, isPrimary: Bool) {
        guard !locationStore.hasChunk(chunkIdx), !locationStore.isFetching(chunkIdx) else { return }
        locationStore.markFetching(chunkIdx)

        let bounds = locationStore.windowBounds(
            for: chunkIdx,
            replayStart: timeline.replayStartEpoch,
            replayEnd: timeline.replayEndEpoch
        )

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let points = try await self.provider.fetchLocationWindow(
                    sessionKey: sessionKey,
                    startEpoch: bounds.start,
                    endEpoch: bounds.end
                )
                guard !Task.isCancelled, self.currentSession?.sessionKey == sessionKey else {
                    self.locationStore.finishFetching(chunkIdx)
                    return
                }
                self.locationStore.store(chunkIndex: chunkIdx, locations: points)
                self.locationStore.finishFetching(chunkIdx)
                self.chunkFetchTasks.removeValue(forKey: chunkIdx)

                let activeIdx = self.locationStore.chunkIndex(
                    for: self.liveSessionEpoch(at: Date()),
                    replayStart: timeline.replayStartEpoch
                )
                if self.locationStore.hasChunk(activeIdx) {
                    self.isLocationBuffering = false
                }
            } catch {
                self.locationStore.finishFetching(chunkIdx)
                self.chunkFetchTasks.removeValue(forKey: chunkIdx)
                if isPrimary {
                    self.isLocationBuffering = false
                }
            }
        }
        chunkFetchTasks[chunkIdx] = task
    }

    private func cancelChunkFetches() {
        for (_, task) in chunkFetchTasks {
            task.cancel()
        }
        chunkFetchTasks.removeAll()
        isLocationBuffering = false
    }

    private func formatElapsed(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

private extension Double {
    func roundedToHalfSecond() -> Double {
        (self * 2.0).rounded() / 2.0
    }
}
