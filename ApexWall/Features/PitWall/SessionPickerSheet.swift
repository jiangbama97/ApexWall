import SwiftUI

/// OpenF1 Race / Qualifying Session Picker sheet with year switching and curated recent GP quick-launch cards.
struct SessionPickerSheet: View {
    @Environment(\.dismiss) private var dismiss

    let engine: RaceSessionEngine

    @State private var selectedYear: Int = 2026
    @State private var typeFilter: SessionFilter = .all

    private let selectableYears = [2026, 2025, 2024]

    enum SessionFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case race = "正赛"
        case qualifying = "排位赛"

        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    yearSelector

                    if !engine.featuredPresets.isEmpty {
                        curatedSection
                    }

                    filterBar
                    sessionListSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(PitColor.canvas.ignoresSafeArea())
            .navigationTitle("选择回放赛段")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") {
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PitColor.textPrimary)
                }
            }
            .onAppear {
                selectedYear = engine.availableYear
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Subviews

    private var yearSelector: some View {
        HStack(spacing: 6) {
            ForEach(selectableYears, id: \.self) { year in
                let isSelected = selectedYear == year
                Button {
                    guard selectedYear != year else { return }
                    PitHaptics.selection()
                    selectedYear = year
                    Task {
                        await engine.loadSessionCatalog(preferredYears: [year], autoOpenDefault: false)
                    }
                } label: {
                    Text("\(year) 赛季")
                        .pitMono(12, weight: isSelected ? .bold : .medium)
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
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(PitColor.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(PitColor.cardBorderGradient, lineWidth: 0.6)
        )
    }

    private var curatedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("QUICK LAUNCH · 经典正赛快捷入口")
                .pitMono(10, weight: .semibold)
                .foregroundStyle(PitColor.textTertiary)
                .tracking(0.8)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(engine.featuredPresets) { preset in
                    let isActive = engine.currentSession?.sessionKey == preset.session.sessionKey
                    Button {
                        PitHaptics.impact(.light)
                        dismiss()
                        Task {
                            await engine.selectSession(preset.session)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(preset.badge)
                                    .pitMono(9, weight: .bold)
                                    .foregroundStyle(isActive ? PitColor.greenPersonal : PitColor.safetyCar)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(
                                        (isActive ? PitColor.greenPersonal : PitColor.safetyCar).opacity(0.14),
                                        in: Capsule()
                                    )
                                Spacer()
                                if isActive {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(PitColor.greenPersonal)
                                }
                            }

                            Text(preset.title)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(PitColor.textPrimary)
                                .lineLimit(1)

                            Text(preset.session.circuitShortName ?? preset.session.countryName ?? "")
                                .font(.system(size: 11))
                                .foregroundStyle(PitColor.textSecondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .pitCard(cornerRadius: 13, padding: 12)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            ForEach(SessionFilter.allCases) { filter in
                let isSelected = typeFilter == filter
                Button {
                    PitHaptics.selection()
                    typeFilter = filter
                } label: {
                    Text(filter.rawValue)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? PitColor.canvas : PitColor.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(isSelected ? PitColor.textPrimary : PitColor.surfaceElevated)
                        )
                }
                .buttonStyle(.plain)
            }
            Spacer()
            if engine.isCatalogLoading {
                ProgressView()
                    .controlSize(.small)
                    .tint(PitColor.textSecondary)
            }
        }
    }

    private var filteredSessions: [OpenF1Session] {
        engine.availableSessions.filter { session in
            switch typeFilter {
            case .all:
                return true
            case .race:
                let name = session.sessionName.lowercased()
                return name == "race" || name == "sprint"
            case .qualifying:
                return session.sessionName.lowercased().contains("qualifying")
            }
        }
    }

    private var sessionListSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(engine.availableYear) SEASON SESSIONS · OPENF1")
                .pitMono(10, weight: .semibold)
                .foregroundStyle(PitColor.textTertiary)
                .tracking(0.8)

            if filteredSessions.isEmpty && !engine.isCatalogLoading {
                Text("当前筛选条件下暂无可用回放赛段")
                    .font(.system(size: 13))
                    .foregroundStyle(PitColor.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .pitCard()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(filteredSessions.enumerated()), id: \.element.id) { idx, session in
                        let isActive = engine.currentSession?.sessionKey == session.sessionKey
                        Button {
                            PitHaptics.impact(.light)
                            dismiss()
                            Task {
                                await engine.selectSession(session)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                    .fill(sessionColor(session))
                                    .frame(width: 3, height: 28)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(session.displayTitle)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(PitColor.textPrimary)
                                        Text(session.sessionName.uppercased())
                                            .pitMono(9, weight: .bold)
                                            .foregroundStyle(sessionColor(session))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(sessionColor(session).opacity(0.14), in: Capsule())
                                    }

                                    Text("\(session.circuitShortName ?? "") · \(session.beijingStartLabel) CST")
                                        .pitMono(10.5, weight: .regular)
                                        .foregroundStyle(PitColor.textSecondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                if isActive {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 15))
                                        .foregroundStyle(PitColor.greenPersonal)
                                } else {
                                    Image(systemName: "play.circle")
                                        .font(.system(size: 15))
                                        .foregroundStyle(PitColor.textTertiary)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < filteredSessions.count - 1 {
                            Divider()
                                .overlay(PitColor.divider)
                                .padding(.leading, 24)
                        }
                    }
                }
                .pitCard(cornerRadius: 16, padding: 0)
            }
        }
    }

    private func sessionColor(_ session: OpenF1Session) -> Color {
        switch session.sessionName.lowercased() {
        case "race": return ConstructorPalette.ferrari
        case "sprint": return PitColor.yellowFlag
        default: return PitColor.telemetryCyan
        }
    }
}
