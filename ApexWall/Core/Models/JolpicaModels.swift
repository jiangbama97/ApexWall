import Foundation

// MARK: - Jolpica-F1 API Wire Models

public struct JolpicaEnvelope<Payload: Decodable & Sendable>: Decodable, Sendable {
    public let mrData: Payload

    private enum CodingKeys: String, CodingKey {
        case mrData = "MRData"
    }
}

public struct JolpicaRaceMRData: Decodable, Sendable {
    public let series: String?
    public let total: String?
    public let raceTable: JolpicaRaceTable

    private enum CodingKeys: String, CodingKey {
        case series
        case total
        case raceTable = "RaceTable"
    }
}

public struct JolpicaRaceTable: Decodable, Sendable {
    public let season: String?
    public let races: [JolpicaRace]

    private enum CodingKeys: String, CodingKey {
        case season
        case races = "Races"
    }
}

public struct JolpicaRace: Decodable, Identifiable, Sendable, Equatable {
    public let season: String
    public let round: String
    public let url: String?
    public let raceName: String
    public let circuit: JolpicaCircuit
    public let date: String
    public let time: String?
    public let firstPractice: JolpicaSessionSlot?
    public let secondPractice: JolpicaSessionSlot?
    public let thirdPractice: JolpicaSessionSlot?
    public let sprintQualifying: JolpicaSessionSlot?
    public let sprint: JolpicaSessionSlot?
    public let qualifying: JolpicaSessionSlot?

    public var id: String { "\(season)-R\(round)" }

    public var roundNumber: Int {
        Int(round) ?? 0
    }

    private enum CodingKeys: String, CodingKey {
        case season
        case round
        case url
        case raceName
        case circuit = "Circuit"
        case date
        case time
        case firstPractice = "FirstPractice"
        case secondPractice = "SecondPractice"
        case thirdPractice = "ThirdPractice"
        case sprintQualifying = "SprintQualifying"
        case sprint = "Sprint"
        case qualifying = "Qualifying"
    }

    /// Chronologically sorted race weekend sessions (FP1, FP2/SQ, FP3/Sprint, Qualifying, Grand Prix).
    public var scheduleSessions: [RaceSessionEvent] {
        var items: [RaceSessionEvent] = []

        if let fp1 = firstPractice {
            items.append(RaceSessionEvent(
                id: "\(id)-fp1",
                code: "FP1",
                title: "一练",
                subtitle: "Free Practice 1",
                date: BeijingTimeFormatter.parseUTC(date: fp1.date, time: fp1.time),
                rawDate: fp1.date,
                isMainRace: false,
                isSprint: false
            ))
        }
        if let fp2 = secondPractice {
            items.append(RaceSessionEvent(
                id: "\(id)-fp2",
                code: "FP2",
                title: "二练",
                subtitle: "Free Practice 2",
                date: BeijingTimeFormatter.parseUTC(date: fp2.date, time: fp2.time),
                rawDate: fp2.date,
                isMainRace: false,
                isSprint: false
            ))
        }
        if let sq = sprintQualifying {
            items.append(RaceSessionEvent(
                id: "\(id)-sq",
                code: "SQ",
                title: "冲刺排位",
                subtitle: "Sprint Qualifying",
                date: BeijingTimeFormatter.parseUTC(date: sq.date, time: sq.time),
                rawDate: sq.date,
                isMainRace: false,
                isSprint: true
            ))
        }
        if let fp3 = thirdPractice {
            items.append(RaceSessionEvent(
                id: "\(id)-fp3",
                code: "FP3",
                title: "三练",
                subtitle: "Free Practice 3",
                date: BeijingTimeFormatter.parseUTC(date: fp3.date, time: fp3.time),
                rawDate: fp3.date,
                isMainRace: false,
                isSprint: false
            ))
        }
        if let sprint {
            items.append(RaceSessionEvent(
                id: "\(id)-sprint",
                code: "SPR",
                title: "冲刺赛",
                subtitle: "Sprint",
                date: BeijingTimeFormatter.parseUTC(date: sprint.date, time: sprint.time),
                rawDate: sprint.date,
                isMainRace: false,
                isSprint: true
            ))
        }
        if let qualifying {
            items.append(RaceSessionEvent(
                id: "\(id)-quali",
                code: "QUAL",
                title: "排位赛",
                subtitle: "Qualifying",
                date: BeijingTimeFormatter.parseUTC(date: qualifying.date, time: qualifying.time),
                rawDate: qualifying.date,
                isMainRace: false,
                isSprint: false
            ))
        }

        items.append(RaceSessionEvent(
            id: "\(id)-race",
            code: "RACE",
            title: "正赛",
            subtitle: "Grand Prix",
            date: BeijingTimeFormatter.parseUTC(date: date, time: time),
            rawDate: date,
            isMainRace: true,
            isSprint: false
        ))

        return items.sorted { lhs, rhs in
            switch (lhs.date, rhs.date) {
            case let (l?, r?): return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return lhs.rawDate < rhs.rawDate
            }
        }
    }

    public var isSprintWeekend: Bool {
        sprint != nil || sprintQualifying != nil
    }

    public var mainRaceDate: Date? {
        BeijingTimeFormatter.parseUTC(date: date, time: time)
    }
}

public struct JolpicaCircuit: Decodable, Sendable, Equatable {
    public let circuitId: String
    public let url: String?
    public let circuitName: String
    public let location: JolpicaLocation

    private enum CodingKeys: String, CodingKey {
        case circuitId
        case url
        case circuitName
        case location = "Location"
    }
}

public struct JolpicaLocation: Decodable, Sendable, Equatable {
    public let lat: String?
    public let long: String?
    public let locality: String
    public let country: String
}

public struct JolpicaSessionSlot: Decodable, Sendable, Equatable {
    public let date: String
    public let time: String?
}

// MARK: - Standings Wire Models

public struct JolpicaStandingsMRData: Decodable, Sendable {
    public let series: String?
    public let total: String?
    public let standingsTable: JolpicaStandingsTable

    private enum CodingKeys: String, CodingKey {
        case series
        case total
        case standingsTable = "StandingsTable"
    }
}

public struct JolpicaStandingsTable: Decodable, Sendable {
    public let season: String?
    public let round: String?
    public let standingsLists: [JolpicaStandingsList]

    private enum CodingKeys: String, CodingKey {
        case season
        case round
        case standingsLists = "StandingsLists"
    }
}

public struct JolpicaStandingsList: Decodable, Sendable {
    public let season: String
    public let round: String?
    public let driverStandings: [DriverStanding]?
    public let constructorStandings: [ConstructorStanding]?

    private enum CodingKeys: String, CodingKey {
        case season
        case round
        case driverStandings = "DriverStandings"
        case constructorStandings = "ConstructorStandings"
    }
}

public struct DriverStanding: Decodable, Identifiable, Sendable, Equatable {
    public let position: String?
    public let positionText: String
    public let points: String
    public let wins: String
    public let driver: JolpicaDriver
    public let constructors: [JolpicaConstructor]

    public var id: String { driver.driverId }

    public var numericPosition: Int {
        Int(position ?? positionText) ?? 99
    }

    public var numericPoints: Double {
        Double(points) ?? 0
    }

    public var numericWins: Int {
        Int(wins) ?? 0
    }

    public var primaryConstructor: JolpicaConstructor? {
        constructors.last
    }

    private enum CodingKeys: String, CodingKey {
        case position
        case positionText
        case points
        case wins
        case driver = "Driver"
        case constructors = "Constructors"
    }
}

public struct ConstructorStanding: Decodable, Identifiable, Sendable, Equatable {
    public let position: String?
    public let positionText: String
    public let points: String
    public let wins: String
    public let constructor: JolpicaConstructor

    public var id: String { constructor.constructorId }

    public var numericPosition: Int {
        Int(position ?? positionText) ?? 99
    }

    public var numericPoints: Double {
        Double(points) ?? 0
    }

    public var numericWins: Int {
        Int(wins) ?? 0
    }

    private enum CodingKeys: String, CodingKey {
        case position
        case positionText
        case points
        case wins
        case constructor = "Constructor"
    }
}

public struct JolpicaDriver: Decodable, Sendable, Equatable {
    public let driverId: String
    public let permanentNumber: String?
    public let code: String?
    public let givenName: String
    public let familyName: String
    public let nationality: String?

    public var displayCode: String {
        if let code, !code.isEmpty {
            return code
        }
        return String(familyName.prefix(3)).uppercased()
    }

    public var fullName: String {
        "\(givenName) \(familyName)"
    }
}

public struct JolpicaConstructor: Decodable, Sendable, Equatable {
    public let constructorId: String
    public let name: String
    public let nationality: String?
}

// MARK: - Domain View Models

public struct RaceSessionEvent: Identifiable, Sendable, Equatable {
    public let id: String
    public let code: String
    public let title: String
    public let subtitle: String
    public let date: Date?
    public let rawDate: String
    public let isMainRace: Bool
    public let isSprint: Bool

    public var beijingDateText: String {
        guard let date else { return rawDate }
        return BeijingTimeFormatter.formatSessionDate(date)
    }

    public var beijingTimeText: String {
        guard let date else { return "TBA" }
        return BeijingTimeFormatter.formatSessionTime(date)
    }
}

/// Complete season hub payload returned by `JolpicaService`.
public struct SeasonSnapshot: Sendable, Equatable {
    public let calendarSeason: String
    public let standingsSeason: String
    public let standingsRound: String?
    public let isOffSeasonFallback: Bool
    public let isStandingsFallback: Bool
    public let nextRace: JolpicaRace?
    public let featuredRace: JolpicaRace?
    public let countdownTargetDate: Date?
    public let countdownTargetLabel: String
    public let isCountdownProvisional: Bool
    public let races: [JolpicaRace]
    public let driverStandings: [DriverStanding]
    public let constructorStandings: [ConstructorStanding]
    public let loadedAt: Date
}

// MARK: - Asia/Shanghai (Beijing Time) Parsing & Formatting

public enum BeijingTimeFormatter {
    public static let timeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 28_800) ?? .gmt

    /// Parses Jolpica UTC `date` (`YYYY-MM-DD`) and optional `time` (`HH:mm:ssZ`) into a `Date`.
    public static func parseUTC(date: String, time: String?) -> Date? {
        guard let time, !time.isEmpty else { return nil }
        let combined = "\(date)T\(time)"

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let parsed = iso.date(from: combined) {
            return parsed
        }

        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return iso.date(from: combined)
    }

    /// Formats a date in `Asia/Shanghai` as `03月08日 周日`.
    public static func formatSessionDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = timeZone
        formatter.dateFormat = "MM月dd日 EEE"
        return formatter.string(from: date)
    }

    /// Formats a time in `Asia/Shanghai` as `12:00`.
    public static func formatSessionTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    /// Formats a full timestamp in `Asia/Shanghai` as `2026-03-08 12:00`.
    public static func formatFullDateTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }
}
