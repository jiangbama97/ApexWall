import SwiftUI

/// 120Hz ProMotion Track Map separating `.drawingGroup()` cached static circuit geometry
/// from `TimelineView(.animation)` + `Canvas` dynamic car dots and tap-to-focus interaction.
struct TrackMapCanvasView: View {
    let engine: RaceSessionEngine

    private let canvasPadding: CGFloat = 22

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if engine.trackGeometry.isEmpty {
                    emptyTrackPlaceholder
                } else {
                    // Layer 1: Cached static circuit outline & start/finish line (rendered once per session)
                    StaticCircuitLayer(geometry: engine.trackGeometry, padding: canvasPadding)
                        .drawingGroup()

                    // Layer 2: 60–120fps dynamic car positions (zero SwiftUI view-tree mutations)
                    TimelineView(.animation(paused: !engine.isPlaying)) { context in
                        let _ = engine.scrubberProgress
                        let _ = engine.focusedDriverNumber
                        let _ = engine.isLocationBuffering
                        let cars = engine.interpolatedCarFrames(at: context.date)

                        Canvas { graphics, size in
                            drawCars(cars, in: &graphics, size: size)
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                handleTap(at: value.location, canvasSize: proxy.size)
                            }
                    )
                }

                // Subtle top-left focus pill & bottom-right chunk buffer status
                VStack {
                    HStack {
                        if let focusedRow = engine.timingRows.first(where: { $0.driverNumber == engine.focusedDriverNumber }) {
                            focusBadge(for: focusedRow)
                        }
                        Spacer()
                    }
                    Spacer()
                    HStack {
                        Spacer()
                        if engine.isLocationBuffering {
                            HStack(spacing: 5) {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(PitColor.telemetryCyan)
                                Text("缓冲轨迹窗口…")
                                    .pitMono(9, weight: .medium)
                                    .foregroundStyle(PitColor.textSecondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .pitGlassCapsule()
                        }
                    }
                }
                .padding(10)
                .allowsHitTesting(false)
            }
        }
    }

    // MARK: - Dynamic Car Drawing

    private func drawCars(_ cars: [TrackCarFrame], in graphics: inout GraphicsContext, size: CGSize) {
        let geometry = engine.trackGeometry
        var placedLabelRects: [CGRect] = []

        // First pass: draw all car dots
        var screenPoints: [(car: TrackCarFrame, point: CGPoint, color: Color)] = []
        screenPoints.reserveCapacity(cars.count)

        for car in cars {
            let pt = geometry.pointInCanvas(car.normalizedPoint, canvasSize: size, padding: canvasPadding)
            let color = resolveTeamColor(teamName: car.teamName, hex: car.teamColourHex)
            screenPoints.append((car, pt, color))

            if car.isFocused {
                // Crisp focus ring & target halo (precision instrument style, no neon blur)
                let haloRect = CGRect(x: pt.x - 12, y: pt.y - 12, width: 24, height: 24)
                graphics.fill(Path(ellipseIn: haloRect), with: .color(color.opacity(0.24)))
                graphics.stroke(Path(ellipseIn: haloRect), with: .color(Color.white.opacity(0.85)), lineWidth: 1.2)

                let dotRect = CGRect(x: pt.x - 6.5, y: pt.y - 6.5, width: 13, height: 13)
                graphics.fill(Path(ellipseIn: dotRect), with: .color(color))
                graphics.stroke(Path(ellipseIn: dotRect), with: .color(Color.white), lineWidth: 1.5)
            } else {
                let dotRect = CGRect(x: pt.x - 4.8, y: pt.y - 4.8, width: 9.6, height: 9.6)
                graphics.fill(Path(ellipseIn: dotRect), with: .color(color))
                graphics.stroke(Path(ellipseIn: dotRect), with: .color(PitColor.canvas), lineWidth: 1.2)
            }
        }

        // Second pass: collision-avoidant 3-letter driver tags (focused first, then P1..P22)
        let labelOrder = screenPoints.sorted { lhs, rhs in
            if lhs.car.isFocused != rhs.car.isFocused {
                return lhs.car.isFocused
            }
            return lhs.car.position < rhs.car.position
        }

        for item in labelOrder {
            let isPriority = item.car.isFocused || item.car.position <= 5
            let tagSize = CGSize(width: 28, height: 13)
            let candidateOrigin = CGPoint(
                x: min(max(4, item.point.x + 8), size.width - tagSize.width - 4),
                y: min(max(4, item.point.y - tagSize.height * 0.5), size.height - tagSize.height - 4)
            )
            let candidateRect = CGRect(origin: candidateOrigin, size: tagSize)

            let collides = placedLabelRects.contains { $0.intersects(candidateRect.insetBy(dx: -2, dy: -1)) }
            if collides && !item.car.isFocused {
                continue
            }
            if !isPriority && placedLabelRects.count >= 10 {
                continue
            }

            placedLabelRects.append(candidateRect)

            let pillPath = Path(roundedRect: candidateRect, cornerRadius: 3.5, style: .continuous)
            graphics.fill(
                pillPath,
                with: .color(item.car.isFocused ? PitColor.surfaceElevated.opacity(0.95) : PitColor.canvas.opacity(0.78))
            )
            graphics.stroke(
                pillPath,
                with: .color(item.car.isFocused ? item.color : Color.white.opacity(0.14)),
                lineWidth: item.car.isFocused ? 1.0 : 0.5
            )

            let text: Text = Text(item.car.acronym)
                .font(.system(size: 8.5, weight: item.car.isFocused ? .bold : .semibold, design: .monospaced))
                .foregroundStyle(item.car.isFocused ? Color.white : Color.white.opacity(0.84))
            graphics.draw(text, at: CGPoint(x: candidateRect.midX, y: candidateRect.midY), anchor: .center)
        }
    }

    private func handleTap(at location: CGPoint, canvasSize: CGSize) {
        let cars = engine.interpolatedCarFrames(at: Date())
        let geometry = engine.trackGeometry
        var nearest: (driverNumber: Int, distance: CGFloat)?

        for car in cars {
            let pt = geometry.pointInCanvas(car.normalizedPoint, canvasSize: canvasSize, padding: canvasPadding)
            let dist = hypot(pt.x - location.x, pt.y - location.y)
            if dist <= 28.0 {
                if let current = nearest {
                    if dist < current.distance {
                        nearest = (car.driverNumber, dist)
                    }
                } else {
                    nearest = (car.driverNumber, dist)
                }
            }
        }

        if let hit = nearest {
            PitHaptics.selection()
            engine.focusDriver(hit.driverNumber)
        }
    }

    private func focusBadge(for row: TimingRowSnapshot) -> some View {
        let color = resolveTeamColor(teamName: row.teamName, hex: row.teamColourHex)
        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text("P\(String(format: "%02d", row.position)) \(row.acronym)")
                .pitMono(10, weight: .bold)
                .foregroundStyle(PitColor.textPrimary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .pitGlassCapsule()
    }

    private var emptyTrackPlaceholder: some View {
        VStack(spacing: 8) {
            Image(systemName: "road.lanes")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(PitColor.textTertiary)
            Text("赛道几何轨迹待加载")
                .font(.system(size: 12))
                .foregroundStyle(PitColor.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

// MARK: - Cached Static Circuit Geometry Layer

private struct StaticCircuitLayer: View {
    let geometry: NormalizedTrackGeometry
    let padding: CGFloat

    var body: some View {
        Canvas { graphics, size in
            let pts = geometry.outlinePoints.map {
                geometry.pointInCanvas($0, canvasSize: size, padding: padding)
            }
            guard pts.count >= 4 else { return }

            var trackPath = Path()
            trackPath.move(to: pts[0])
            for pt in pts.dropFirst() {
                trackPath.addLine(to: pt)
            }
            trackPath.closeSubpath()

            // Outer asphalt kerb boundary
            graphics.stroke(
                trackPath,
                with: .color(Color.white.opacity(0.12)),
                style: StrokeStyle(lineWidth: 10.5, lineCap: .round, lineJoin: .round)
            )
            // Inner asphalt surface
            graphics.stroke(
                trackPath,
                with: .color(Color(hex: "1B212C")),
                style: StrokeStyle(lineWidth: 7.0, lineCap: .round, lineJoin: .round)
            )
            // Subtle racing reference centerline
            graphics.stroke(
                trackPath,
                with: .color(Color.white.opacity(0.24)),
                style: StrokeStyle(lineWidth: 1.0, lineCap: .round, lineJoin: .round)
            )

            // Crisp Start/Finish line perpendicular tick
            if let sfNorm = geometry.startFinishPoint {
                let sf = geometry.pointInCanvas(sfNorm, canvasSize: size, padding: padding)
                let normalAngle = geometry.startFinishTangentRadians + Double.pi * 0.5
                let halfLen: CGFloat = 8.0
                let dx = CGFloat(cos(normalAngle)) * halfLen
                let dy = CGFloat(sin(normalAngle)) * halfLen

                var sfLine = Path()
                sfLine.move(to: CGPoint(x: sf.x - dx, y: sf.y - dy))
                sfLine.addLine(to: CGPoint(x: sf.x + dx, y: sf.y + dy))
                graphics.stroke(sfLine, with: .color(PitColor.redFlag), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))

                var centerTick = Path()
                centerTick.move(to: CGPoint(x: sf.x - dx * 0.45, y: sf.y - dy * 0.45))
                centerTick.addLine(to: CGPoint(x: sf.x + dx * 0.45, y: sf.y + dy * 0.45))
                graphics.stroke(centerTick, with: .color(Color.white), style: StrokeStyle(lineWidth: 2.6, lineCap: .butt))
            }
        }
    }
}
