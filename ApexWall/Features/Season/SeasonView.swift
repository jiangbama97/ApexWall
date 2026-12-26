import SwiftUI

/// Phase 1 centerpiece: Season Standby Hub, Live Numeric Countdown, Beijing Time Timetable,
/// Championship Standings (Drivers & Constructors), and Triple-Tap Network Diagnostics.
struct SeasonView: View {
    @State private var viewModel = SeasonViewModel()
    @State private var showDebugConsole = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let snapshot = viewModel.snapshot {
                        if let inlineError = viewModel.errorMessage {
                            inlineErrorBanner(inlineError)
                        }
                        heroCard(snapshot: snapshot)
                        standingsSection(snapshot: snapshot)
                    } else if viewModel.isLoading {
                        loadingCard
                    } else if let errorMessage = viewModel.errorMessage {
                        errorStateCard(errorMessage)
                    } else {
                        loadingCard
                    }

                    versionFooter
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
            .background(PitColor.canvas.ignoresSafeArea())
            .refreshable {
                PitHaptics.impact(.light)
                await viewModel.refresh(force: true)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(ConstructorPalette.ferrari)
                            .frame(width: 3, height: 16)
                        Text("APEXWALL")
                            .pitMono(14, weight: .bold)
                            .foregroundStyle(PitColor.textPrimary)
                            .tracking(1.4)
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 10) {
                        if let snapshot = viewModel.snapshot {
                            Text(snapshot.isOffSeasonFallback ? "\(snapshot.calendarSeason) ARCHIVE" : "\(snapshot.calendarSeason) SEASON")
                                .pitMono(10, weight: .semibold)
                                .foregroundStyle(snapshot.isOffSeasonFallback ? PitColor.safetyCar : PitColor.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(PitColor.surfaceElevated, in: Capsule())
                        }

                        Button {
                            PitHaptics.selection()
                            Task {
                                await viewModel.refresh(force: true)
                            }
                        } label: {
                            Group {
                                if viewModel.isLoading {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(PitColor.textPrimary)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(PitColor.textSecondary)
                                }
                            }
                            .frame(width: 28, height: 28)
                        }
                        .disabled(viewModel.isLoading)
                        .accessibilityLabel("刷新赛季数据")
                    }
                }
            }
            .task {
                await viewModel.loadIfNeeded()
            }
            .sheet(isPresented: $showDebugConsole) {
                DebugConsoleView {
                    await viewModel.refresh(force: true)
                }
            }
        }
    }

    // MARK: - Hero Card (Next Race / Off-Season Standby + Live Countdown + Beijing Timetable)

    private func heroCard(snapshot: SeasonSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // Top status ribbon
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(snapshot.isOffSeasonFallback ? PitColor.safetyCar : PitColor.greenPersonal)
                        .frame(width: 6, height: 6)
                    Text(heroStatusTag(for: snapshot))
                        .pitMono(10, weight: .bold)
                        .foregroundStyle(snapshot.isOffSeasonFallback ? PitColor.safetyCar : PitColor.textPrimary)
                        .tracking(0.8)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    (snapshot.isOffSeasonFallback ? PitColor.safetyCar : PitColor.greenPersonal).opacity(0.14),
                    in: Capsule()
                )

                if let featured = snapshot.featuredRace, featured.isSprintWeekend {
                    Text("SPRINT")
                        .pitMono(10, weight: .bold)
                        .foregroundStyle(PitColor.yellowFlag)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(PitColor.yellowFlag.opacity(0.14), in: Capsule())
                }

                Spacer()

                if let featured = snapshot.featuredRace {
                    Text("R\(String(format: "%02d", featured.roundNumber))")
                        .pitMono(12, weight: .bold)
                        .foregroundStyle(PitColor.textSecondary)
                }
            }

            // Race / Season title block
            if let featured = snapshot.featuredRace {
                VStack(alignment: .leading, spacing: 5) {
                    if snapshot.isOffSeasonFallback {
                        Text("\(snapshot.calendarSeason) 赛季已收官 · 展示收官站档案")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(PitColor.textSecondary)
                    }

                    Text(featured.raceName)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(PitColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(PitColor.textTertiary)
                        Text("\(featured.circuit.circuitName) · \(featured.circuit.location.locality), \(featured.circuit.location.country)")
                            .font(.system(size: 13))
                            .foregroundStyle(PitColor.textSecondary)
                            .lineLimit(2)
                    }
                }
            }

            // Live 1Hz ticking countdown with zero-jitter monospaced numericText transitions
            if let targetDate = snapshot.countdownTargetDate {
                CountdownPanelView(
                    targetDate: targetDate,
                    label: snapshot.countdownTargetLabel,
                    isProvisional: snapshot.isCountdownProvisional
                )
            }

            // Expandable Beijing Time Session Timetable
            if let featured = snapshot.featuredRace, !featured.scheduleSessions.isEmpty {
                Divider()
                    .overlay(PitColor.divider)

                timetableSection(race: featured, isArchived: snapshot.isOffSeasonFallback)
            }
        }
        .pitCard()
    }

    private func heroStatusTag(for snapshot: SeasonSnapshot) -> String {
        if snapshot.isOffSeasonFallback {
            return "OFF-SEASON · \(snapshot.calendarSeason) FINAL"
        }
        return "NEXT GRAND PRIX · \(snapshot.calendarSeason)"
    }

    private func timetableSection(race: JolpicaRace, isArchived: Bool) -> some View {
        let sessions = race.scheduleSessions
        let now = Date()
        let nextSessionId = isArchived
            ? nil
            : sessions.first(where: { ($0.date ?? .distantPast) > now })?.id

        return VStack(alignment: .leading, spacing: 10) {
            Button {
                PitHaptics.selection()
                withAnimation(.snappy(duration: 0.25)) {
                    viewModel.isTimetableExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PitColor.textSecondary)

                    Text("赛段日程 · 北京时间")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PitColor.textPrimary)

                    Text("UTC+8")
                        .pitMono(10, weight: .medium)
                        .foregroundStyle(PitColor.textTertiary)

                    Spacer()

                    if !viewModel.isTimetableExpanded, let mainRace = sessions.last {
                        Text("\(mainRace.beijingDateText) \(mainRace.beijingTimeText)")
                            .pitMono(11, weight: .medium)
                            .foregroundStyle(PitColor.textSecondary)
                    }

                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(PitColor.textSecondary)
                        .rotationEffect(.degrees(viewModel.isTimetableExpanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if viewModel.isTimetableExpanded {
                VStack(spacing: 6) {
                    ForEach(sessions) { session in
                        let isHighlighted = session.id == nextSessionId
                        sessionRow(session: session, isHighlighted: isHighlighted)
                    }
                }
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func sessionRow(session: RaceSessionEvent, isHighlighted: Bool) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(sessionAccentColor(for: session, isHighlighted: isHighlighted))
                .frame(width: 3, height: 24)

            Text(session.code)
                .pitMono(11, weight: .bold)
                .foregroundStyle(session.isMainRace ? PitColor.textPrimary : PitColor.textSecondary)
                .frame(width: 38, alignment: .leading)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(session.title)
                        .font(.system(size: 13, weight: session.isMainRace || isHighlighted ? .semibold : .medium))
                        .foregroundStyle(PitColor.textPrimary)
                    if isHighlighted {
                        Text("NEXT")
                            .pitMono(9, weight: .bold)
                            .foregroundStyle(PitColor.greenPersonal)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(PitColor.greenPersonal.opacity(0.16), in: Capsule())
                    }
                }
                Text(session.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(PitColor.textTertiary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 1) {
                Text(session.beijingTimeText)
                    .pitMono(13, weight: .semibold)
                    .foregroundStyle(session.isMainRace || isHighlighted ? PitColor.textPrimary : PitColor.textSecondary)
                Text(session.beijingDateText)
                    .pitMono(10, weight: .regular)
                    .foregroundStyle(PitColor.textTertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHighlighted ? PitColor.surfaceElevated : PitColor.surfaceElevated.opacity(0.55))
        )
    }

    private func sessionAccentColor(for session: RaceSessionEvent, isHighlighted: Bool) -> Color {
        if isHighlighted { return PitColor.greenPersonal }
        if session.isMainRace { return ConstructorPalette.ferrari }
        if session.isSprint { return PitColor.yellowFlag }
        return PitColor.textTertiary.opacity(0.6)
    }

    // MARK: - Championship Standings Section

    private func standingsSection(snapshot: SeasonSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Section title & clear season year badge
            HStack(alignment: .center) {
                Text("CHAMPIONSHIP STANDINGS")
                    .pitMono(11, weight: .semibold)
                    .foregroundStyle(PitColor.textSecondary)
                    .tracking(1.0)

                Spacer()

                HStack(spacing: 5) {
                    Text(snapshot.standingsSeason)
                        .pitMono(11, weight: .bold)
                        .foregroundStyle(snapshot.isStandingsFallback || snapshot.isOffSeasonFallback ? PitColor.safetyCar : PitColor.textPrimary)
                    if let round = snapshot.standingsRound {
                        Text("· R\(round)")
                            .pitMono(11, weight: .medium)
                            .foregroundStyle(PitColor.textSecondary)
                    }
                    if snapshot.isStandingsFallback || snapshot.isOffSeasonFallback {
                        Text("FINAL")
                            .pitMono(9, weight: .bold)
                            .foregroundStyle(PitColor.safetyCar)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(PitColor.safetyCar.opacity(0.14), in: Capsule())
                    }
                }
            }
            .padding(.horizontal, 2)

            // Precision OLED Segmented Control
            standingsModeSwitcher

            // Table Card
            if viewModel.standingsMode == .drivers {
                driverStandingsCard(standings: snapshot.driverStandings)
            } else {
                constructorStandingsCard(standings: snapshot.constructorStandings)
            }
        }
    }

    private var standingsModeSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(StandingsMode.allCases) { mode in
                let isSelected = viewModel.standingsMode == mode
                Button {
                    guard viewModel.standingsMode != mode else { return }
                    PitHaptics.selection()
                    withAnimation(.snappy(duration: 0.22)) {
                        viewModel.standingsMode = mode
                    }
                } label: {
                    Text(mode.title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? PitColor.textPrimary : PitColor.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isSelected ? PitColor.surfaceElevated : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(PitColor.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(PitColor.cardBorderGradient, lineWidth: 0.6)
        )
    }

    private func driverStandingsCard(standings: [DriverStanding]) -> some View {
        let maxPts = viewModel.maxDriverPoints

        return VStack(spacing: 0) {
            if standings.isEmpty {
                emptyStandingsRow(message: "暂无车手积分数据")
            } else {
                ForEach(Array(standings.enumerated()), id: \.element.id) { index, item in
                    driverRow(item, maxPoints: maxPts)
                    if index < standings.count - 1 {
                        Divider()
                            .overlay(PitColor.divider)
                            .padding(.leading, 48)
                    }
                }
            }
        }
        .pitCard(cornerRadius: 16, padding: 0)
    }

    private func driverRow(_ standing: DriverStanding, maxPoints: Double) -> some View {
        let team = standing.primaryConstructor
        let teamColor = ConstructorPalette.color(for: team?.constructorId, name: team?.name)
        let teamName = team.map { ConstructorPalette.compactName(for: $0.constructorId, fallbackName: $0.name) } ?? "—"
        let ratio = min(1.0, max(0.0, standing.numericPoints / maxPoints))

        return HStack(spacing: 12) {
            // Rank
            Text(String(format: "%02d", standing.numericPosition))
                .pitMono(14, weight: .bold)
                .foregroundStyle(rankColor(for: standing.numericPosition))
                .frame(width: 24, alignment: .trailing)

            // Team color vertical strip
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(teamColor)
                .frame(width: 3.5, height: 34)

            // Driver identity & proportional points bar
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(standing.driver.displayCode)
                        .pitMono(13, weight: .bold)
                        .foregroundStyle(PitColor.textPrimary)

                    Text(standing.driver.fullName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(PitColor.textSecondary)
                        .lineLimit(1)

                    if let number = standing.driver.permanentNumber, !number.isEmpty {
                        Text("#\(number)")
                            .pitMono(10, weight: .regular)
                            .foregroundStyle(PitColor.textTertiary)
                    }
                }

                HStack(spacing: 8) {
                    Text(teamName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PitColor.textTertiary)
                        .lineLimit(1)

                    if standing.numericWins > 0 {
                        Text("\(standing.numericWins) 胜")
                            .pitMono(10, weight: .semibold)
                            .foregroundStyle(PitColor.yellowFlag)
                    }

                    Spacer(minLength: 4)
                }

                PointsShareBar(ratio: ratio, color: teamColor)
            }

            // Right-aligned monospaced points
            VStack(alignment: .trailing, spacing: 1) {
                Text(SeasonViewModel.formatPoints(standing.points, numeric: standing.numericPoints))
                    .pitMono(16, weight: .bold)
                    .foregroundStyle(PitColor.textPrimary)
                Text("PTS")
                    .pitMono(9, weight: .semibold)
                    .foregroundStyle(PitColor.textTertiary)
            }
            .frame(minWidth: 46, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func constructorStandingsCard(standings: [ConstructorStanding]) -> some View {
        let maxPts = viewModel.maxConstructorPoints

        return VStack(spacing: 0) {
            if standings.isEmpty {
                emptyStandingsRow(message: "暂无车队积分数据")
            } else {
                ForEach(Array(standings.enumerated()), id: \.element.id) { index, item in
                    constructorRow(item, maxPoints: maxPts)
                    if index < standings.count - 1 {
                        Divider()
                            .overlay(PitColor.divider)
                            .padding(.leading, 48)
                    }
                }
            }
        }
        .pitCard(cornerRadius: 16, padding: 0)
    }

    private func constructorRow(_ standing: ConstructorStanding, maxPoints: Double) -> some View {
        let teamColor = ConstructorPalette.color(for: standing.constructor.constructorId, name: standing.constructor.name)
        let displayName = ConstructorPalette.compactName(
            for: standing.constructor.constructorId,
            fallbackName: standing.constructor.name
        )
        let ratio = min(1.0, max(0.0, standing.numericPoints / maxPoints))

        return HStack(spacing: 12) {
            // Rank
            Text(String(format: "%02d", standing.numericPosition))
                .pitMono(14, weight: .bold)
                .foregroundStyle(rankColor(for: standing.numericPosition))
                .frame(width: 24, alignment: .trailing)

            // Team color vertical strip
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(teamColor)
                .frame(width: 4, height: 34)

            // Team name, wins & proportional points bar
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(displayName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(PitColor.textPrimary)
                        .lineLimit(1)

                    if standing.numericWins > 0 {
                        Text("\(standing.numericWins) 胜")
                            .pitMono(10, weight: .semibold)
                            .foregroundStyle(PitColor.yellowFlag)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(PitColor.yellowFlag.opacity(0.12), in: Capsule())
                    }
                }

                PointsShareBar(ratio: ratio, color: teamColor)
            }

            // Right-aligned monospaced points
            VStack(alignment: .trailing, spacing: 1) {
                Text(SeasonViewModel.formatPoints(standing.points, numeric: standing.numericPoints))
                    .pitMono(16, weight: .bold)
                    .foregroundStyle(PitColor.textPrimary)
                Text("PTS")
                    .pitMono(9, weight: .semibold)
                    .foregroundStyle(PitColor.textTertiary)
            }
            .frame(minWidth: 46, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func rankColor(for position: Int) -> Color {
        switch position {
        case 1: return PitColor.yellowFlag
        case 2, 3: return PitColor.textPrimary
        default: return PitColor.textSecondary
        }
    }

    private func emptyStandingsRow(message: String) -> some View {
        Text(message)
            .font(.system(size: 13))
            .foregroundStyle(PitColor.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
    }

    // MARK: - Loading, Error & Hidden Diagnostics Footer

    private var loadingCard: some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(PitColor.textPrimary)
            Text("正在同步 Jolpica-F1 赛季与积分数据…")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(PitColor.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .pitCard()
    }

    private func errorStateCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(PitColor.redFlag)
                Text("赛季数据加载失败")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PitColor.textPrimary)
            }

            Text(message)
                .pitMono(12, weight: .regular)
                .foregroundStyle(PitColor.textSecondary)

            Button {
                PitHaptics.selection()
                Task {
                    await viewModel.refresh(force: true)
                }
            } label: {
                Text("重新加载")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PitColor.canvas)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(PitColor.textPrimary, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .pitCard()
    }

    private func inlineErrorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PitColor.safetyCar)
            Text("刷新失败，当前显示缓存数据：\(message)")
                .font(.system(size: 12))
                .foregroundStyle(PitColor.textSecondary)
                .lineLimit(2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PitColor.safetyCar.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var versionFooter: some View {
        VStack(spacing: 4) {
            Text("ApexWall \(SeasonViewModel.appVersionString) · Jolpica-F1 · Asia/Shanghai")
                .pitMono(11, weight: .medium)
                .foregroundStyle(PitColor.textTertiary)

            if let loadedAt = viewModel.snapshot?.loadedAt {
                Text("SYNC \(BeijingTimeFormatter.formatFullDateTime(loadedAt)) CST")
                    .pitMono(10, weight: .regular)
                    .foregroundStyle(PitColor.textTertiary.opacity(0.75))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .onTapGesture(count: 3) {
            PitHaptics.impact(.medium)
            showDebugConsole = true
        }
        .accessibilityHint("连点三次打开网络诊断控制台")
    }
}

// MARK: - Live Ticking Countdown Panel

private struct CountdownPanelView: View {
    let targetDate: Date
    let label: String
    let isProvisional: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let remaining = max(0, Int(targetDate.timeIntervalSince(context.date)))
            let days = remaining / 86_400
            let hours = (remaining % 86_400) / 3_600
            let minutes = (remaining % 3_600) / 60
            let seconds = remaining % 60

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text(label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PitColor.textSecondary)
                    if isProvisional {
                        Text("PROVISIONAL")
                            .pitMono(9, weight: .bold)
                            .foregroundStyle(PitColor.textTertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(PitColor.surfaceElevated, in: Capsule())
                    }
                    Spacer()
                    Text(BeijingTimeFormatter.formatFullDateTime(targetDate))
                        .pitMono(10, weight: .medium)
                        .foregroundStyle(PitColor.textTertiary)
                }

                HStack(spacing: 8) {
                    countdownCell(value: days, formatWidth: days >= 100 ? 3 : 2, unit: "DAYS")
                    countdownCell(value: hours, formatWidth: 2, unit: "HRS")
                    countdownCell(value: minutes, formatWidth: 2, unit: "MIN")
                    countdownCell(value: seconds, formatWidth: 2, unit: "SEC", isAccent: true)
                }
            }
        }
    }

    private func countdownCell(value: Int, formatWidth: Int, unit: String, isAccent: Bool = false) -> some View {
        let formatted = String(format: "%0\(formatWidth)d", value)

        return VStack(spacing: 3) {
            Text(formatted)
                .pitMono(24, weight: .bold)
                .foregroundStyle(isAccent ? PitColor.textPrimary : PitColor.textPrimary.opacity(0.95))
                .pitLiveNumber(value: value)
            Text(unit)
                .pitMono(9, weight: .semibold)
                .foregroundStyle(PitColor.textTertiary)
                .tracking(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(PitColor.surfaceElevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(PitColor.cardBorderGradient, lineWidth: 0.5)
        )
    }
}

// MARK: - Constructor Points Proportion Bar

private struct PointsShareBar: View {
    let ratio: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            let width = max(ratio > 0 ? 4 : 0, proxy.size.width * CGFloat(ratio))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(PitColor.barTrack)
                Capsule()
                    .fill(color)
                    .frame(width: width)
            }
        }
        .frame(height: 3.5)
    }
}
