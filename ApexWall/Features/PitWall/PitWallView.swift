import SwiftUI

private enum TelemetryCanvasMode: String, CaseIterable, Identifiable {
    case trackMap
    case pitWindow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .trackMap: return "赛道图"
        case .pitWindow: return "进站窗口"
        }
    }
}

/// Phase 2 Centerpiece: Pit Wall Command Center
/// - Top Status Capsule (GP name, live rolling lap counter, track flag pill, session picker trigger)
/// - Upper ~40% Visual Telemetry Card (switchable 120Hz Track Map <-> 360° Pit Window Radar)
/// - Lower ~60% High-Density Timing Tower (decoupled from 120fps animations)
/// - Bottom Floating `.ultraThinMaterial` Playback Capsule (play/pause, 1x/2x/5x/10x, timeline scrubber)
struct PitWallView: View {
    @State private var engine = RaceSessionEngine()
    @State private var canvasMode: TelemetryCanvasMode = .trackMap
    @State private var showSessionPicker: Bool = false

    @State private var dragProgress: Double = 0.0
    @State private var isDraggingScrubber: Bool = false

    var body: some View {
        GeometryReader { outerProxy in
            let upperHeight = min(340, max(210, outerProxy.size.height * 0.39))

            ZStack(alignment: .bottom) {
                PitColor.canvas.ignoresSafeArea()

                VStack(spacing: 10) {
                    topStatusCapsule
                        .padding(.horizontal, 14)
                        .padding(.top, 6)

                    if engine.isLoadingSession || (engine.isCatalogLoading && engine.currentSession == nil) {
                        loadingProgressView
                            .padding(.horizontal, 14)
                        Spacer()
                    } else if let errorMessage = engine.errorMessage, engine.currentSession == nil {
                        errorFallbackView(errorMessage)
                            .padding(.horizontal, 14)
                        Spacer()
                    } else {
                        // Upper ~40% Precision Telemetry Visual Panel (Track Map <-> Pit Window Radar)
                        upperTelemetryCard
                            .frame(height: upperHeight)
                            .padding(.horizontal, 14)

                        // Lower ~60% High-Density Timing Tower
                        TimingTowerView(
                            rows: engine.timingRows,
                            focusedDriverNumber: engine.focusedDriverNumber,
                            gapMode: engine.gapDisplayMode,
                            onSelectDriver: { driverNum in
                                engine.focusDriver(driverNum)
                            },
                            onToggleGapMode: {
                                engine.toggleGapDisplayMode()
                            }
                        )
                        .padding(.horizontal, 14)
                        .padding(.bottom, 6)
                    }
                }

                // Bottom Floating Native Material Playback Capsule
                if !engine.isLoadingSession && engine.currentSession != nil {
                    floatingPlaybackBar
                        .padding(.horizontal, 14)
                        .padding(.bottom, 10)
                }
            }
        }
        .task {
            await engine.loadInitialIfNeeded()
        }
        .onChange(of: engine.scrubberProgress) { _, newValue in
            if !isDraggingScrubber {
                dragProgress = newValue
            }
        }
        .sheet(isPresented: $showSessionPicker) {
            SessionPickerSheet(engine: engine)
        }
    }

    // MARK: - Top Status Capsule

    private var topStatusCapsule: some View {
        HStack(spacing: 8) {
            // Session switcher button
            Button {
                PitHaptics.selection()
                showSessionPicker = true
            } label: {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(ConstructorPalette.ferrari)
                        .frame(width: 3, height: 14)

                    Text(engine.currentSession?.displayTitle ?? "选择赛段")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(PitColor.textPrimary)
                        .lineLimit(1)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(PitColor.textSecondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(PitColor.surfaceElevated, in: Capsule())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            // Live rolling lap counter
            HStack(spacing: 4) {
                Text("LAP")
                    .pitMono(9.5, weight: .semibold)
                    .foregroundStyle(PitColor.textTertiary)
                Text(String(format: "%02d", engine.currentLap))
                    .pitMono(12, weight: .bold)
                    .foregroundStyle(PitColor.textPrimary)
                    .pitLiveNumber(value: engine.currentLap)
                Text("/\(String(format: "%02d", engine.totalLaps))")
                    .pitMono(11, weight: .medium)
                    .foregroundStyle(PitColor.textSecondary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(PitColor.surfaceElevated, in: Capsule())

            // Track Flag Status Pill
            HStack(spacing: 5) {
                Circle()
                    .fill(flagColor(for: engine.trackFlag))
                    .frame(width: 6, height: 6)
                Text(engine.trackFlag.rawValue)
                    .pitMono(9.5, weight: .bold)
                    .foregroundStyle(flagColor(for: engine.trackFlag))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(flagColor(for: engine.trackFlag).opacity(0.15), in: Capsule())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(PitColor.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(PitColor.cardBorderGradient, lineWidth: 0.6)
        )
    }

    // MARK: - Upper ~40% Visual Telemetry Card (Track Map <-> Pit Window Radar)

    private var upperTelemetryCard: some View {
        VStack(spacing: 0) {
            // Card mode header
            HStack(spacing: 8) {
                if let session = engine.currentSession {
                    Text("\(session.year) · \(session.sessionName.uppercased())")
                        .pitMono(9.5, weight: .semibold)
                        .foregroundStyle(PitColor.textTertiary)
                        .lineLimit(1)
                }

                Spacer()

                // Compact native-feel segmented switch
                HStack(spacing: 2) {
                    ForEach(TelemetryCanvasMode.allCases) { mode in
                        let isSelected = canvasMode == mode
                        Button {
                            guard canvasMode != mode else { return }
                            PitHaptics.selection()
                            withAnimation(.snappy(duration: 0.22)) {
                                canvasMode = mode
                            }
                        } label: {
                            Text(mode.title)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? PitColor.textPrimary : PitColor.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule()
                                        .fill(isSelected ? PitColor.surfaceElevated : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(PitColor.canvas.opacity(0.6), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
            }
            .padding(.horizontal, 12)
            .padding(.top, 9)
            .padding(.bottom, 4)

            // Active 120Hz visualization
            Group {
                if canvasMode == .trackMap {
                    TrackMapCanvasView(engine: engine)
                        .transition(.opacity)
                } else {
                    PitWindowRadarView(engine: engine)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    // MARK: - Bottom Floating `.ultraThinMaterial` Playback Bar

    private var floatingPlaybackBar: some View {
        HStack(spacing: 10) {
            // Play / Pause Button
            Button {
                PitHaptics.impact(.light)
                engine.togglePlayPause()
            } label: {
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(PitColor.canvas)
                    .frame(width: 32, height: 32)
                    .background(PitColor.textPrimary, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(engine.isPlaying ? "暂停回放" : "开始回放")

            // Speed Switcher (1x / 2x / 5x / 10x)
            Button {
                PitHaptics.selection()
                engine.cycleSpeed()
            } label: {
                Text(engine.playbackSpeed.label)
                    .pitMono(11.5, weight: .bold)
                    .foregroundStyle(engine.playbackSpeed == .x1 ? PitColor.textPrimary : PitColor.telemetryCyan)
                    .pitLiveNumber(value: engine.playbackSpeed.rawValue)
                    .frame(minWidth: 34)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 6)
                    .background(PitColor.surfaceElevated.opacity(0.85), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("切换回放倍速")

            // Smooth Scrubber + Monospaced Elapsed Time
            VStack(spacing: 1) {
                Slider(
                    value: Binding(
                        get: { dragProgress },
                        set: { newValue in
                            dragProgress = newValue
                            if isDraggingScrubber {
                                engine.scrub(to: newValue)
                            }
                        }
                    ),
                    in: 0...1,
                    onEditingChanged: { editing in
                        if editing {
                            isDraggingScrubber = true
                            engine.beginScrubbing()
                            PitHaptics.selection()
                        } else {
                            isDraggingScrubber = false
                            engine.endScrubbing(at: dragProgress)
                            PitHaptics.selection()
                        }
                    }
                )
                .tint(PitColor.textPrimary)
            }

            Text(engine.elapsedTimeLabel)
                .pitMono(10.5, weight: .semibold)
                .foregroundStyle(PitColor.textSecondary)
                .frame(minWidth: 46, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .pitGlassCapsule()
    }

    // MARK: - Staged Loading & Error States

    private var loadingProgressView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(PitColor.telemetryCyan)
                    Text(engine.loadProgress.stageTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PitColor.textPrimary)
                }
                Spacer()
                Text("\(Int((engine.loadProgress.fraction * 100).rounded()))%")
                    .pitMono(12, weight: .bold)
                    .foregroundStyle(PitColor.telemetryCyan)
                    .pitLiveNumber(value: Int((engine.loadProgress.fraction * 100).rounded()))
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(PitColor.barTrack)
                    Capsule()
                        .fill(PitColor.telemetryCyan)
                        .frame(width: max(8, proxy.size.width * CGFloat(engine.loadProgress.fraction)))
                        .animation(.snappy, value: engine.loadProgress.fraction)
                }
            }
            .frame(height: 5)

            HStack {
                Text(engine.loadProgress.detail)
                    .pitMono(11, weight: .regular)
                    .foregroundStyle(PitColor.textSecondary)
                Spacer()
                Text("OpenF1 分片按需架构")
                    .pitMono(10, weight: .medium)
                    .foregroundStyle(PitColor.textTertiary)
            }
        }
        .pitCard()
    }

    private func errorFallbackView(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(PitColor.redFlag)
                Text("赛段遥测加载失败")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PitColor.textPrimary)
            }

            Text(message)
                .pitMono(11.5, weight: .regular)
                .foregroundStyle(PitColor.textSecondary)

            HStack(spacing: 10) {
                Button {
                    PitHaptics.selection()
                    Task {
                        if let session = engine.currentSession {
                            await engine.selectSession(session)
                        } else {
                            await engine.loadSessionCatalog(autoOpenDefault: true)
                        }
                    }
                } label: {
                    Text("重试加载")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PitColor.canvas)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(PitColor.textPrimary, in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    PitHaptics.selection()
                    showSessionPicker = true
                } label: {
                    Text("切换其他赛段")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PitColor.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(PitColor.surfaceElevated, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .pitCard()
    }

    // MARK: - Helpers

    private func flagColor(for flag: TrackFlagState) -> Color {
        switch flag {
        case .green: return PitColor.greenPersonal
        case .yellow, .doubleYellow: return PitColor.yellowFlag
        case .vsc, .safetyCar: return PitColor.safetyCar
        case .red: return PitColor.redFlag
        case .chequered: return PitColor.textPrimary
        }
    }
}
