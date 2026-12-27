import SwiftUI

/// High-density Pit Wall Timing Tower driven solely by low-frequency `engine.timingRows` snapshots.
/// Never redraws at 120fps during Track Map or Radar animation.
struct TimingTowerView: View {
    let rows: [TimingRowSnapshot]
    let focusedDriverNumber: Int?
    let gapMode: GapDisplayMode
    let onSelectDriver: (Int) -> Void
    let onToggleGapMode: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider()
                .overlay(PitColor.divider)

            if rows.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            TimingTowerRowView(
                                row: row,
                                isFocused: row.driverNumber == focusedDriverNumber,
                                gapMode: gapMode,
                                onSelectDriver: {
                                    PitHaptics.selection()
                                    onSelectDriver(row.driverNumber)
                                },
                                onToggleGapMode: {
                                    PitHaptics.selection()
                                    onToggleGapMode()
                                }
                            )

                            if index < rows.count - 1 {
                                Divider()
                                    .overlay(PitColor.divider)
                                    .padding(.leading, 36)
                            }
                        }
                    }
                    // Reserve room so the bottom rows scroll clear of the floating playback capsule
                    .padding(.bottom, 76)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(PitColor.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(PitColor.cardBorderGradient, lineWidth: 0.6)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Text("POS")
                .pitMono(9.5, weight: .semibold)
                .foregroundStyle(PitColor.textTertiary)
                .frame(width: 24, alignment: .trailing)

            Text("DRIVER")
                .pitMono(9.5, weight: .semibold)
                .foregroundStyle(PitColor.textTertiary)
                .frame(width: 62, alignment: .leading)

            Text("TYRE")
                .pitMono(9.5, weight: .semibold)
                .foregroundStyle(PitColor.textTertiary)
                .frame(width: 56, alignment: .leading)

            Text("S1 · S2 · S3")
                .pitMono(9.5, weight: .semibold)
                .foregroundStyle(PitColor.textTertiary)
                .frame(maxWidth: .infinity, alignment: .center)

            Button {
                PitHaptics.selection()
                onToggleGapMode()
            } label: {
                HStack(spacing: 3) {
                    Text(gapMode.shortLabel)
                        .pitMono(9.5, weight: .bold)
                        .foregroundStyle(PitColor.textPrimary)
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(PitColor.telemetryCyan)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(PitColor.surfaceElevated, in: Capsule())
            }
            .buttonStyle(.plain)
            .frame(width: 72, alignment: .trailing)
            .accessibilityLabel("切换 GAP 与 INT 秒差显示")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Text("暂无计时塔行数据")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(PitColor.textSecondary)
            Text("点击右上角赛段按钮载入正赛或排位赛回放")
                .font(.system(size: 11))
                .foregroundStyle(PitColor.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 32)
    }
}

// MARK: - Single Timing Tower Row

private struct TimingTowerRowView: View {
    let row: TimingRowSnapshot
    let isFocused: Bool
    let gapMode: GapDisplayMode
    let onSelectDriver: () -> Void
    let onToggleGapMode: () -> Void

    var body: some View {
        let teamColor = resolveTeamColor(teamName: row.teamName, hex: row.teamColourHex)
        let displayedGap = gapMode == .gap
            ? row.gapToLeader.formatted(isLeader: row.position == 1)
            : row.intervalToAhead.formatted(isLeader: row.position == 1)

        HStack(spacing: 8) {
            // Left tap region: focuses driver on Track Map & Pit Window Radar
            Button(action: onSelectDriver) {
                HStack(spacing: 8) {
                    // Position with numericText transition
                    Text(String(format: "%02d", row.position))
                        .pitMono(12, weight: .bold)
                        .foregroundStyle(rankColor(for: row.position))
                        .pitLiveNumber(value: row.position)
                        .frame(width: 24, alignment: .trailing)

                    // Constructor color strip
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(teamColor)
                        .frame(width: 3, height: 22)

                    // Driver 3-letter code + optional PIT tag
                    HStack(spacing: 4) {
                        Text(row.acronym)
                            .pitMono(12.5, weight: .bold)
                            .foregroundStyle(PitColor.textPrimary)

                        if row.isInPit {
                            Text("PIT")
                                .pitMono(8, weight: .bold)
                                .foregroundStyle(PitColor.telemetryCyan)
                                .padding(.horizontal, 3)
                                .padding(.vertical, 1)
                                .background(PitColor.telemetryCyan.opacity(0.16), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                        }
                    }
                    .frame(width: 56, alignment: .leading)

                    // Pirelli sidewall tyre badge + age
                    TyreBadgeView(compound: row.compound, size: 19, laps: row.tyreAgeLaps)
                        .frame(width: 56, alignment: .leading)

                    // S1 / S2 / S3 mini sector performance blocks
                    HStack(spacing: 4) {
                        sectorBlock(row.sector1)
                        sectorBlock(row.sector2)
                        sectorBlock(row.sector3)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Right tap region: toggles GAP / INT globally with haptic feedback
            Button(action: onToggleGapMode) {
                Text(displayedGap)
                    .pitMono(11.5, weight: row.position == 1 ? .bold : .semibold)
                    .foregroundStyle(gapTextColor(isLeader: row.position == 1, isLapped: displayedGap.contains("LAP")))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: 72, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(isFocused ? teamColor.opacity(0.13) : Color.clear)
        .overlay(alignment: .leading) {
            if isFocused {
                Rectangle()
                    .fill(teamColor)
                    .frame(width: 2.5)
            }
        }
    }

    private func sectorBlock(_ perf: SectorPerformance) -> some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(sectorColor(perf))
            .frame(width: 14, height: 4.5)
    }

    private func sectorColor(_ perf: SectorPerformance) -> Color {
        switch perf {
        case .purple: return PitColor.purpleBest
        case .green: return PitColor.greenPersonal
        case .yellow: return PitColor.yellowFlag
        case .pit: return PitColor.telemetryCyan
        case .none: return PitColor.barTrack
        }
    }

    private func rankColor(for position: Int) -> Color {
        switch position {
        case 1: return PitColor.yellowFlag
        case 2, 3: return PitColor.textPrimary
        default: return PitColor.textSecondary
        }
    }

    private func gapTextColor(isLeader: Bool, isLapped: Bool) -> Color {
        if isLeader { return PitColor.yellowFlag }
        if isLapped { return PitColor.textTertiary }
        return PitColor.textPrimary
    }

    private func resolveTeamColor(teamName: String, hex: String?) -> Color {
        let mapped = ConstructorPalette.color(for: nil, name: teamName)
        if mapped != ConstructorPalette.fallback {
            return mapped
        }
        if let hex, hex.count == 6 {
            return Color(hex: hex)
        }
        return mapped
    }
}
