import Foundation

/// Service wrapping the Jolpica-F1 API (`https://api.jolpi.ca/ergast/f1/`) with built-in
/// disk caching, Beijing Time (`Asia/Shanghai`) conversion, and off-season resilience.
public struct JolpicaService: Sendable {
    public static let baseURL = "https://api.jolpi.ca/ergast/f1"
    public static let guaranteedCompletedSeason = "2026"

    private let client: APIClient

    public init(client: APIClient = .shared) {
        self.client = client
    }

    /// Loads the complete Season Hub snapshot (calendar + driver & constructor standings).
    /// Automatically falls back to the latest completed season (`2026`) during off-season gaps.
    public func loadSeasonSnapshot(forceRefresh: Bool = false) async throws -> SeasonSnapshot {
        let policy: APICachePolicy = forceRefresh ? .ignoreCache : .cacheFirst(ttl: 60 * 30)
        let now = Date()
        let currentCalendarYear = Calendar(identifier: .gregorian).component(.year, from: now)

        // 1. Resolve race calendar & upcoming race with off-season fallback
        let scheduleResult = try await resolveSchedule(
            currentYear: currentCalendarYear,
            now: now,
            policy: policy
        )

        // 2. Resolve driver & constructor standings (falls back to 2026 if current season has no points yet)
        let standingsResult = try await resolveStandings(
            preferredSeason: scheduleResult.calendarSeason,
            currentYear: currentCalendarYear,
            policy: policy
        )

        // 3. Determine countdown target (next official session/race or provisional next-season opener)
        let countdownInfo = resolveCountdown(
            nextRace: scheduleResult.nextRace,
            calendarSeason: scheduleResult.calendarSeason,
            now: now
        )

        return SeasonSnapshot(
            calendarSeason: scheduleResult.calendarSeason,
            standingsSeason: standingsResult.season,
            standingsRound: standingsResult.round,
            isOffSeasonFallback: scheduleResult.isOffSeasonFallback,
            isStandingsFallback: standingsResult.isFallback,
            nextRace: scheduleResult.nextRace,
            featuredRace: scheduleResult.nextRace ?? scheduleResult.races.last,
            countdownTargetDate: countdownInfo.targetDate,
            countdownTargetLabel: countdownInfo.label,
            isCountdownProvisional: countdownInfo.isProvisional,
            races: scheduleResult.races,
            driverStandings: standingsResult.drivers,
            constructorStandings: standingsResult.constructors,
            loadedAt: now
        )
    }

    // MARK: - Schedule Resolution

    private struct ResolvedSchedule {
        let calendarSeason: String
        let races: [JolpicaRace]
        let nextRace: JolpicaRace?
        let isOffSeasonFallback: Bool
    }

    private func resolveSchedule(
        currentYear: Int,
        now: Date,
        policy: APICachePolicy
    ) async throws -> ResolvedSchedule {
        let currentRaces = try await fetchSchedule(season: "current", policy: policy)
        let currentSeasonLabel = currentRaces.first?.season ?? String(currentYear)

        if let upcoming = findNextUpcomingRace(in: currentRaces, now: now) {
            return ResolvedSchedule(
                calendarSeason: currentSeasonLabel,
                races: currentRaces,
                nextRace: upcoming,
                isOffSeasonFallback: false
            )
        }

        // Current season has finished (or has no upcoming race yet). Probe next year's schedule.
        let nextSeasonYear = max(currentYear + 1, (Int(currentSeasonLabel) ?? currentYear) + 1)
        if let nextSeasonRaces = try? await fetchSchedule(season: String(nextSeasonYear), policy: policy),
           !nextSeasonRaces.isEmpty {
            let upcomingNextYear = findNextUpcomingRace(in: nextSeasonRaces, now: now) ?? nextSeasonRaces.first
            return ResolvedSchedule(
                calendarSeason: nextSeasonRaces.first?.season ?? String(nextSeasonYear),
                races: nextSeasonRaces,
                nextRace: upcomingNextYear,
                isOffSeasonFallback: false
            )
        }

        // Next season calendar not published yet -> fall back cleanly to latest completed season (2026)
        if !currentRaces.isEmpty {
            return ResolvedSchedule(
                calendarSeason: currentSeasonLabel,
                races: currentRaces,
                nextRace: nil,
                isOffSeasonFallback: true
            )
        }

        let fallbackRaces = try await fetchSchedule(season: Self.guaranteedCompletedSeason, policy: policy)
        return ResolvedSchedule(
            calendarSeason: fallbackRaces.first?.season ?? Self.guaranteedCompletedSeason,
            races: fallbackRaces,
            nextRace: nil,
            isOffSeasonFallback: true
        )
    }

    private func findNextUpcomingRace(in races: [JolpicaRace], now: Date) -> JolpicaRace? {
        // Keep a race considered "current/upcoming" until 3 hours after main lights-out
        let graceCutoff = now.addingTimeInterval(-3 * 3600)
        for race in races {
            if let raceDate = race.mainRaceDate {
                if raceDate > graceCutoff {
                    return race
                }
            } else if let fallbackDay = parseDateOnly(race.date), fallbackDay > graceCutoff {
                return race
            }
        }
        return nil
    }

    // MARK: - Standings Resolution

    private struct ResolvedStandings {
        let season: String
        let round: String?
        let drivers: [DriverStanding]
        let constructors: [ConstructorStanding]
        let isFallback: Bool
    }

    private func resolveStandings(
        preferredSeason: String,
        currentYear: Int,
        policy: APICachePolicy
    ) async throws -> ResolvedStandings {
        // Try current season standings first
        let primaryDriverList = try? await fetchDriverStandings(season: "current", policy: policy)
        let primaryConstructorList = try? await fetchConstructorStandings(season: "current", policy: policy)

        let primaryDrivers = primaryDriverList?.driverStandings ?? []
        let primaryConstructors = primaryConstructorList?.constructorStandings ?? []

        if !primaryDrivers.isEmpty && !primaryConstructors.isEmpty {
            let resolvedSeason = primaryDriverList?.season ?? primaryConstructorList?.season ?? preferredSeason
            let isFallback = resolvedSeason != preferredSeason
            return ResolvedStandings(
                season: resolvedSeason,
                round: primaryDriverList?.round ?? primaryConstructorList?.round,
                drivers: primaryDrivers,
                constructors: primaryConstructors,
                isFallback: isFallback
            )
        }

        // Fall back to latest completed season (2026) when upcoming/current season has no standings yet
        let candidateYear = max(Int(Self.guaranteedCompletedSeason) ?? 2026, currentYear - 1)
        let fallbackSeasons = Array(Set([String(candidateYear), Self.guaranteedCompletedSeason])).sorted(by: >)

        for season in fallbackSeasons {
            let driverList = try? await fetchDriverStandings(season: season, policy: policy)
            let constructorList = try? await fetchConstructorStandings(season: season, policy: policy)
            let drivers = driverList?.driverStandings ?? []
            let constructors = constructorList?.constructorStandings ?? []

            if !drivers.isEmpty || !constructors.isEmpty {
                return ResolvedStandings(
                    season: driverList?.season ?? constructorList?.season ?? season,
                    round: driverList?.round ?? constructorList?.round,
                    drivers: drivers,
                    constructors: constructors,
                    isFallback: true
                )
            }
        }

        // Final attempt surfaces the real error if network failed completely without cache
        let finalDrivers = try await fetchDriverStandings(season: Self.guaranteedCompletedSeason, policy: policy)
        let finalConstructors = try await fetchConstructorStandings(season: Self.guaranteedCompletedSeason, policy: policy)
        return ResolvedStandings(
            season: finalDrivers?.season ?? Self.guaranteedCompletedSeason,
            round: finalDrivers?.round ?? finalConstructors?.round,
            drivers: finalDrivers?.driverStandings ?? [],
            constructors: finalConstructors?.constructorStandings ?? [],
            isFallback: true
        )
    }

    // MARK: - Countdown Target

    private struct ResolvedCountdown {
        let targetDate: Date?
        let label: String
        let isProvisional: Bool
    }

    private func resolveCountdown(
        nextRace: JolpicaRace?,
        calendarSeason: String,
        now: Date
    ) -> ResolvedCountdown {
        if let nextRace {
            // Find the next upcoming session within this race weekend (e.g. FP1 -> Quali -> Race)
            if let nextSession = nextRace.scheduleSessions.first(where: { ($0.date ?? .distantPast) > now }),
               let targetDate = nextSession.date {
                return ResolvedCountdown(
                    targetDate: targetDate,
                    label: "距离\(nextSession.title)开始",
                    isProvisional: false
                )
            }
            if let mainDate = nextRace.mainRaceDate, mainDate > now {
                return ResolvedCountdown(
                    targetDate: mainDate,
                    label: "距离正赛发车",
                    isProvisional: false
                )
            }
        }

        // Off-season standby: count down to provisional next-season opener (early March, 12:00 CST / 04:00 UTC)
        let lastYear = Int(calendarSeason) ?? 2026
        let nextSeasonYear = lastYear + 1
        var comps = DateComponents()
        comps.calendar = Calendar(identifier: .gregorian)
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        comps.year = nextSeasonYear
        comps.month = 3
        comps.day = 7
        comps.hour = 4
        comps.minute = 0
        comps.second = 0

        if let provisionalDate = comps.date, provisionalDate > now {
            return ResolvedCountdown(
                targetDate: provisionalDate,
                label: "预计 \(nextSeasonYear) 揭幕战倒计时",
                isProvisional: true
            )
        }

        return ResolvedCountdown(
            targetDate: nil,
            label: "休赛期待机中",
            isProvisional: true
        )
    }

    // MARK: - Raw Jolpica Endpoints

    private func fetchSchedule(season: String, policy: APICachePolicy) async throws -> [JolpicaRace] {
        let url = "\(Self.baseURL)/\(season).json?limit=100"
        let envelope = try await client.fetch(JolpicaEnvelope<JolpicaRaceMRData>.self, from: url, cachePolicy: policy)
        return envelope.mrData.raceTable.races
    }

    private func fetchDriverStandings(season: String, policy: APICachePolicy) async throws -> JolpicaStandingsList? {
        let url = "\(Self.baseURL)/\(season)/driverstandings.json?limit=100"
        let envelope = try await client.fetch(JolpicaEnvelope<JolpicaStandingsMRData>.self, from: url, cachePolicy: policy)
        return envelope.mrData.standingsTable.standingsLists.first
    }

    private func fetchConstructorStandings(season: String, policy: APICachePolicy) async throws -> JolpicaStandingsList? {
        let url = "\(Self.baseURL)/\(season)/constructorstandings.json?limit=100"
        let envelope = try await client.fetch(JolpicaEnvelope<JolpicaStandingsMRData>.self, from: url, cachePolicy: policy)
        return envelope.mrData.standingsTable.standingsLists.first
    }

    private func parseDateOnly(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: value)
    }
}
