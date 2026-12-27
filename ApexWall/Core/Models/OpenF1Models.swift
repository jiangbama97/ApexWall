import Foundation

// MARK: - Fast Zero-Allocation OpenF1 ISO-8601 UTC Timestamp Parser

/// High-throughput, thread-safe parser for OpenF1 ISO-8601 timestamps such as
/// `"2026-12-06T13:17:15.259000+00:00"` and `"2026-12-06T12:14:41+00:00"`.
public enum OpenF1DateParser {
    /// Parses an OpenF1 ISO-8601 timestamp string into Unix epoch seconds (`TimeInterval`).
    public static func parseEpoch(_ string: String?) -> TimeInterval? {
        guard let string, string.utf8.count >= 19 else { return nil }
        let bytes = Array(string.utf8)

        // Expected prefix: YYYY-MM-DDTHH:MM:SS (indices 0...18)
        guard bytes[4] == 45, bytes[7] == 45, (bytes[10] == 84 || bytes[10] == 32),
              bytes[13] == 58, bytes[16] == 58 else {
            return fallbackParse(string)
        }

        guard let year = parseInt(bytes, 0, 4),
              let month = parseInt(bytes, 5, 2),
              let day = parseInt(bytes, 8, 2),
              let hour = parseInt(bytes, 11, 2),
              let minute = parseInt(bytes, 14, 2),
              let second = parseInt(bytes, 17, 2) else {
            return fallbackParse(string)
        }

        var idx = 19
        var fraction: Double = 0.0
        if idx < bytes.count && bytes[idx] == 46 { // '.'
            idx += 1
            var divisor = 10.0
            while idx < bytes.count && bytes[idx] >= 48 && bytes[idx] <= 57 {
                fraction += Double(bytes[idx] - 48) / divisor
                divisor *= 10.0
                idx += 1
            }
        }

        var tzOffsetSeconds: Double = 0.0
        if idx < bytes.count {
            let marker = bytes[idx]
            if marker == 90 || marker == 122 { // 'Z' or 'z'
                tzOffsetSeconds = 0
            } else if marker == 43 || marker == 45 { // '+' or '-'
                let sign: Double = marker == 43 ? 1.0 : -1.0
                idx += 1
                if idx + 2 <= bytes.count, let tzH = parseInt(bytes, idx, 2) {
                    idx += 2
                    if idx < bytes.count && bytes[idx] == 58 { idx += 1 }
                    let tzM = (idx + 2 <= bytes.count) ? (parseInt(bytes, idx, 2) ?? 0) : 0
                    tzOffsetSeconds = sign * Double(tzH * 3600 + tzM * 60)
                }
            }
        }

        let days = daysFromCivil(year: year, month: month, day: day)
        let wholeSeconds = Double(days) * 86_400.0 + Double(hour * 3600 + minute * 60 + second)
        return wholeSeconds + fraction - tzOffsetSeconds
    }

    public static func parseDate(_ string: String?) -> Date? {
        parseEpoch(string).map { Date(timeIntervalSince1970: $0) }
    }

    /// Formats a Unix epoch timestamp into an OpenF1 query-safe UTC ISO-8601 string (`YYYY-MM-DDTHH:MM:SS`).
    public static func formatQueryISO(_ epoch: TimeInterval) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime]
        return formatter.string(from: Date(timeIntervalSince1970: epoch))
    }

    private static func parseInt(_ bytes: [UInt8], _ start: Int, _ count: Int) -> Int? {
        var result = 0
        for i in start..<(start + count) {
            let b = bytes[i]
            guard b >= 48 && b <= 57 else { return nil }
            result = result * 10 + Int(b - 48)
        }
        return result
    }

    /// Howard Hinnant's civil-to-days algorithm (days since 1970-01-01).
    private static func daysFromCivil(year y: Int, month m: Int, day d: Int) -> Int {
        let adjY = m <= 2 ? y - 1 : y
        let era = (adjY >= 0 ? adjY : adjY - 399) / 400
        let yoe = adjY - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    private static func fallbackParse(_ string: String) -> TimeInterval? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: string) {
            return date.timeIntervalSince1970
        }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: string)?.timeIntervalSince1970
    }
}

// MARK: - Polymorphic Gap/Interval Value (Double or "+1 LAP" String or null)

/// OpenF1 `/intervals` returns `gap_to_leader` and `interval` as `Double`, `String` (e.g. `"+1 LAP"`), or `null`.
public enum OpenF1GapValue: Decodable, Sendable, Equatable {
    case seconds(Double)
    case lapped(String)
    case none

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .none
        } else if let doubleVal = try? container.decode(Double.self) {
            self = .seconds(doubleVal)
        } else if let intVal = try? container.decode(Int.self) {
            self = .seconds(Double(intVal))
        } else if let stringVal = try? container.decode(String.self) {
            let trimmed = stringVal.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                self = .none
            } else if let numeric = Double(trimmed) {
                self = .seconds(numeric)
            } else {
                self = .lapped(trimmed)
            }
        } else {
            self = .none
        }
    }

    public var numericSeconds: Double? {
        if case .seconds(let value) = self {
            return value
        }
        return nil
    }

    public var lappedText: String? {
        if case .lapped(let text) = self {
            return text
        }
        return nil
    }

    public func formatted(isLeader: Bool) -> String {
        if isLeader {
            return "LEADER"
        }
        switch self {
        case .seconds(let value):
            if value <= 0.0005 {
                return "0.000"
            }
            return String(format: "+%.3f", value)
        case .lapped(let text):
            return text.uppercased()
        case .none:
            return "—"
        }
    }
}

// MARK: - OpenF1 API Wire Models

public struct OpenF1Session: Decodable, Identifiable, Sendable, Equatable, Hashable {
    public let sessionKey: Int
    public let meetingKey: Int
    public let sessionType: String?
    public let sessionName: String
    public let dateStart: String?
    public let dateEnd: String?
    public let circuitKey: Int?
    public let circuitShortName: String?
    public let countryCode: String?
    public let countryName: String?
    public let location: String?
    public let year: Int
    public let isCancelled: Bool?

    public var id: Int { sessionKey }

    public var startEpoch: TimeInterval? {
        OpenF1DateParser.parseEpoch(dateStart)
    }

    public var endEpoch: TimeInterval? {
        OpenF1DateParser.parseEpoch(dateEnd)
    }

    public var displayTitle: String {
        let place = location ?? circuitShortName ?? countryName ?? "Grand Prix"
        return "\(place) GP"
    }

    public var compactBadgeTitle: String {
        let place = circuitShortName ?? location ?? countryName ?? "GP"
        return "\(year) \(place)"
    }

    public var beijingStartLabel: String {
        guard let epoch = startEpoch else { return "\(year)" }
        let date = Date(timeIntervalSince1970: epoch)
        return BeijingTimeFormatter.formatFullDateTime(date)
    }

    private enum CodingKeys: String, CodingKey {
        case sessionKey = "session_key"
        case meetingKey = "meeting_key"
        case sessionType = "session_type"
        case sessionName = "session_name"
        case dateStart = "date_start"
        case dateEnd = "date_end"
        case circuitKey = "circuit_key"
        case circuitShortName = "circuit_short_name"
        case countryCode = "country_code"
        case countryName = "country_name"
        case location
        case year
        case isCancelled = "is_cancelled"
    }
}

public struct OpenF1Driver: Decodable, Identifiable, Sendable, Equatable {
    public let driverNumber: Int
    public let broadcastName: String?
    public let fullName: String?
    public let nameAcronym: String?
    public let teamName: String?
    public let teamColour: String?
    public let firstName: String?
    public let lastName: String?
    public let headshotURL: String?
    public let countryCode: String?

    public var id: Int { driverNumber }

    public var acronym: String {
        if let nameAcronym, !nameAcronym.isEmpty {
            return nameAcronym
        }
        if let lastName, !lastName.isEmpty {
            return String(lastName.prefix(3)).uppercased()
        }
        return String(format: "#%02d", driverNumber)
    }

    public var displayName: String {
        if let fullName, !fullName.isEmpty {
            return fullName
        }
        return [firstName, lastName].compactMap { $0 }.joined(separator: " ")
    }

    private enum CodingKeys: String, CodingKey {
        case driverNumber = "driver_number"
        case broadcastName = "broadcast_name"
        case fullName = "full_name"
        case nameAcronym = "name_acronym"
        case teamName = "team_name"
        case teamColour = "team_colour"
        case firstName = "first_name"
        case lastName = "last_name"
        case headshotURL = "headshot_url"
        case countryCode = "country_code"
    }
}

public struct OpenF1Lap: Decodable, Sendable, Equatable {
    public let driverNumber: Int
    public let lapNumber: Int
    public let dateStart: String?
    public let durationSector1: Double?
    public let durationSector2: Double?
    public let durationSector3: Double?
    public let lapDuration: Double?
    public let isPitOutLap: Bool?
    public let segmentsSector1: [Int?]?
    public let segmentsSector2: [Int?]?
    public let segmentsSector3: [Int?]?
    public let i1Speed: Int?
    public let i2Speed: Int?
    public let stSpeed: Int?

    public var startEpoch: TimeInterval? {
        OpenF1DateParser.parseEpoch(dateStart)
    }

    private enum CodingKeys: String, CodingKey {
        case driverNumber = "driver_number"
        case lapNumber = "lap_number"
        case dateStart = "date_start"
        case durationSector1 = "duration_sector_1"
        case durationSector2 = "duration_sector_2"
        case durationSector3 = "duration_sector_3"
        case lapDuration = "lap_duration"
        case isPitOutLap = "is_pit_out_lap"
        case segmentsSector1 = "segments_sector_1"
        case segmentsSector2 = "segments_sector_2"
        case segmentsSector3 = "segments_sector_3"
        case i1Speed = "i1_speed"
        case i2Speed = "i2_speed"
        case stSpeed = "st_speed"
    }
}

public struct OpenF1Stint: Decodable, Sendable, Equatable {
    public let driverNumber: Int
    public let stintNumber: Int?
    public let lapStart: Int?
    public let lapEnd: Int?
    public let compound: String?
    public let tyreAgeAtStart: Int?

    private enum CodingKeys: String, CodingKey {
        case driverNumber = "driver_number"
        case stintNumber = "stint_number"
        case lapStart = "lap_start"
        case lapEnd = "lap_end"
        case compound
        case tyreAgeAtStart = "tyre_age_at_start"
    }
}

public struct OpenF1PositionSample: Decodable, Sendable, Equatable {
    public let date: String
    public let driverNumber: Int
    public let position: Int

    private enum CodingKeys: String, CodingKey {
        case date
        case driverNumber = "driver_number"
        case position
    }
}

public struct OpenF1IntervalSample: Decodable, Sendable, Equatable {
    public let date: String
    public let driverNumber: Int
    public let gapToLeader: OpenF1GapValue?
    public let interval: OpenF1GapValue?

    private enum CodingKeys: String, CodingKey {
        case date
        case driverNumber = "driver_number"
        case gapToLeader = "gap_to_leader"
        case interval
    }
}

public struct OpenF1LocationSample: Decodable, Sendable, Equatable {
    public let date: String
    public let driverNumber: Int
    public let x: Double
    public let y: Double
    public let z: Double?

    private enum CodingKeys: String, CodingKey {
        case date
        case driverNumber = "driver_number"
        case x
        case y
        case z
    }
}

public struct OpenF1RaceControlEvent: Decodable, Sendable, Equatable {
    public let date: String
    public let driverNumber: Int?
    public let lapNumber: Int?
    public let category: String?
    public let flag: String?
    public let scope: String?
    public let sector: Int?
    public let message: String?

    private enum CodingKeys: String, CodingKey {
        case date
        case driverNumber = "driver_number"
        case lapNumber = "lap_number"
        case category
        case flag
        case scope
        case sector
        case message
    }
}

// MARK: - Indexed Engine & UI Domain Models

public enum ReplaySpeed: Double, CaseIterable, Identifiable, Sendable {
    case x1 = 1.0
    case x2 = 2.0
    case x5 = 5.0
    case x10 = 10.0

    public var id: Double { rawValue }

    public var label: String {
        switch self {
        case .x1: return "1x"
        case .x2: return "2x"
        case .x5: return "5x"
        case .x10: return "10x"
        }
    }

    public var next: ReplaySpeed {
        switch self {
        case .x1: return .x2
        case .x2: return .x5
        case .x5: return .x10
        case .x10: return .x1
        }
    }
}

public enum GapDisplayMode: String, CaseIterable, Sendable {
    case gap
    case interval

    public var shortLabel: String {
        switch self {
        case .gap: return "GAP"
        case .interval: return "INT"
        }
    }

    public var toggled: GapDisplayMode {
        self == .gap ? .interval : .gap
    }
}

public enum TrackFlagState: String, Sendable, Equatable {
    case green = "GREEN"
    case yellow = "YELLOW"
    case doubleYellow = "DBL YEL"
    case vsc = "VSC"
    case safetyCar = "SC"
    case red = "RED FLAG"
    case chequered = "CHEQUERED"
}

public enum SectorPerformance: Int, Sendable, Equatable {
    case none = 0
    case yellow = 1
    case green = 2
    case purple = 3
    case pit = 4
}

/// Low-frequency immutable row snapshot consumed by `TimingTowerView`.
public struct TimingRowSnapshot: Identifiable, Sendable, Equatable {
    public let driverNumber: Int
    public let position: Int
    public let acronym: String
    public let fullName: String
    public let teamName: String
    public let teamColourHex: String?
    public let compound: TyreCompound
    public let tyreAgeLaps: Int
    public let currentLapNumber: Int
    public let gapToLeader: OpenF1GapValue
    public let intervalToAhead: OpenF1GapValue
    public let sector1: SectorPerformance
    public let sector2: SectorPerformance
    public let sector3: SectorPerformance
    public let lastLapDuration: Double?
    public let isInPit: Bool

    public var id: Int { driverNumber }
}

/// Lightweight parsed location point used inside chunked high-frequency interpolation buffers.
public struct TimedTrackPoint: Sendable, Equatable {
    public let epoch: TimeInterval
    public let x: Double
    public let y: Double

    public init(epoch: TimeInterval, x: Double, y: Double) {
        self.epoch = epoch
        self.x = x
        self.y = y
    }
}

/// Complete lightweight initial session payload (no bulk full-race `/location` array!).
public struct SessionBootstrapPayload: Sendable {
    public let session: OpenF1Session
    public let drivers: [OpenF1Driver]
    public let laps: [OpenF1Lap]
    public let stints: [OpenF1Stint]
    public let positions: [OpenF1PositionSample]
    public let intervals: [OpenF1IntervalSample]
    public let raceControl: [OpenF1RaceControlEvent]
    public let referenceTrackPoints: [TimedTrackPoint]
    public let replayStartEpoch: TimeInterval
    public let replayEndEpoch: TimeInterval
    public let referenceLapDuration: Double
    public let totalLaps: Int
}

/// Progress reported during non-blocking staged session initialization.
public struct SessionLoadProgress: Sendable, Equatable {
    public let fraction: Double
    public let stageTitle: String
    public let detail: String

    public init(fraction: Double, stageTitle: String, detail: String) {
        self.fraction = fraction
        self.stageTitle = stageTitle
        self.detail = detail
    }
}
