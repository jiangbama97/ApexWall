import SwiftUI

/// 360° Polar Pit Window Radar separating `.drawingGroup()` cached radar grid from
/// 120fps `TimelineView(.animation)` + `Canvas` car dots and dashed virtual pit-exit ghost projection.
struct PitWindowRadarView: View {
    let engine: RaceSessionEngine

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { proxy in
                ZStack {
                    // Layer 1: Cached static 360° polar radar scale & cardinal reference ticks
                    StaticRadarRingLayer()
                        .drawingGroup()

                    // Layer 2: 120fps live cars + dashed pit-loss arc + virtual pit-exit ghost dot
                    TimelineView(.animation(paused: !engine.isPlaying)) { context in
                        let _ = engine.scrubberProgress
                        let _ = engine.focusedDriverNumber
                        let _ = engine.pitLossSeconds
                        let frame = engine.livePitWindowFrame(at: context.date)

                        Canvas { graphics, size in
                            drawRadar(frame: frame, in: &graphics, size: size)
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                handleTap(at: value.location, canvasSize: proxy.size)
                            }
                    )

                    // Top-left reference lap readout & top-right ±0.5s pit-loss stepper
                    VStack {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("0° FOCUS")
                                    .pitMono(8.5, weight: .bold)
                                    .foregroundStyle(PitColor.textTertiary)
                                    .tracking(0.6)
                                if let prediction = engine.pitExitSummary {
                                    Text("P\(String(format: "%02d", prediction.focusedPosition)) \(prediction.focusedAcronym)")
                                        .pitMono(11, weight: .bold)
                                        .foregroundStyle(PitColor.textPrimary)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(PitColor.surfaceElevated.opacity(0.85), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                            Spacer()

                            pitLossControl
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                }
            }

            // Bottom projected pit-exit drop-in telemetry strip
            pitExitReadoutBar
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
        }
    }

    // MARK: - Controls & Prediction Bar

    private var pitLossControl: some View {
        HStack(spacing: 6) {
            Button {
                PitHaptics.selection()
                engine.adjustPitLoss(by: -0.5)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(PitColor.textPrimary)
                    .frame(width: 22, height: 22)
                    .background(PitColor.surfaceElevated, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("减少进站损耗 0.5 秒")

            VStack(spacing: 0) {
                Text("PIT LOSS")
                    .pitMono(7.5, weight: .semibold)
                    .foregroundStyle(PitColor.textTertiary)
                Text(String(format: "%.1fs", engine.pitLossSeconds))
                    .pitMono(11, weight: .bold)
                    .foregroundStyle(PitColor.safetyCar)
                    .pitLiveNumber(value: engine.pitLossSeconds)
            }

            Button {
                PitHaptics.selection()
                engine.adjustPitLoss(by: 0.5)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(PitColor.textPrimary)
                    .frame(width: 22, height: 22)
                    .background(PitColor.surfaceElevated, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("增加进站损耗 0.5 秒")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .pitGlassCapsule()
    }

    private var pitExitReadoutBar: some View {
        HStack(spacing: 8) {
            Circle()
                .strokeBorder(PitColor.safetyCar, style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
                .frame(width: 9, height: 9)

            if let prediction = engine.pitExitSummary {
                Text(prediction.summaryText)
                    .pitMono(10.5, weight: .semibold)
                    .foregroundStyle(PitColor.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            } else {
                Text("等待间隔遥测数据计算进站窗口…")
                    .pitMono(10.5, weight: .medium)
                    .foregroundStyle(PitColor.textSecondary)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(PitColor.surfaceElevated, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(PitColor.cardBorderGradient, lineWidth: 0.5)
        )
    }

    // MARK: - 120fps Radar Drawing

    private func drawRadar(frame: PitWindowFrame, in graphics: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.52)
        let radius = max(36, min(size.width * 0.36, size.height * 0.38))

        // Center reference lap label
        let lapLabel: Text = Text(String(format: "REF %.1fs", frame.referenceLapDuration))
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .foregroundStyle(PitColor.textTertiary)
        graphics.draw(lapLabel, at: CGPoint(x: center.x, y: center.y - 6), anchor: .center)

        if let pred = frame.prediction {
            let projectedLabel: Text = Text(String(format: "EXIT P%02d", pred.projectedPosition))
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(PitColor.safetyCar)
            graphics.draw(projectedLabel, at: CGPoint(x: center.x, y: center.y + 9), anchor: .center)

            // Draw dashed pit-loss sweep arc counter-clockwise from 12 o'clock (-π/2) to virtual exit angle
            let topAngle = -Double.pi * 0.5
            let exitCanvasAngle = topAngle + pred.exitAngleRadians
            var arcPath = Path()
            arcPath.addArc(
                center: center,
                radius: radius,
                startAngle: .radians(topAngle),
                endAngle: .radians(exitCanvasAngle),
                clockwise: true // Note: in SwiftUI y-down coordinates, clockwise: true goes counter-clockwise visually!
            )
            graphics.stroke(
                arcPath,
                with: .color(PitColor.safetyCar.opacity(0.65)),
                style: StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: [4, 4])
            )

            // Virtual Pit-Exit Ghost Dot
            let ghostPoint = polarPoint(center: center, radius: radius, relativeAngle: pred.exitAngleRadians)
            let ghostOuter = CGRect(x: ghostPoint.x - 10, y: ghostPoint.y - 10, width: 20, height: 20)
            graphics.fill(Path(ellipseIn: ghostOuter), with: .color(PitColor.safetyCar.opacity(0.16)))
            graphics.stroke(
                Path(ellipseIn: ghostOuter),
                with: .color(PitColor.safetyCar),
                style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5])
            )
            let ghostCore = CGRect(x: ghostPoint.x - 3.5, y: ghostPoint.y - 3.5, width: 7, height: 7)
            graphics.fill(Path(ellipseIn: ghostCore), with: .color(PitColor.safetyCar))

            let exitTagPoint = polarPoint(center: center, radius: radius + 18, relativeAngle: pred.exitAngleRadians)
            let exitTag: Text = Text("EXIT")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(PitColor.safetyCar)
            graphics.draw(exitTag, at: exitTagPoint, anchor: .center)
        }

        // Draw competitor & focused car dots
        let exitAngle = frame.prediction?.exitAngleRadians ?? -1.5
        var placedLabelRects: [CGRect] = []

        // Render lapped / non-focused first, focused car last on top
        let orderedDots = frame.dots.sorted { lhs, rhs in
            if lhs.isFocused != rhs.isFocused { return !lhs.isFocused }
            if lhs.isLapped != rhs.isLapped { return lhs.isLapped }
            return lhs.position > rhs.position
        }

        for dot in orderedDots {
            let dotRadius = dot.isLapped ? radius * 0.84 : radius
            let pt = polarPoint(center: center, radius: dotRadius, relativeAngle: dot.angleRadians)
            let color = resolveTeamColor(teamName: dot.teamName, hex: dot.teamColourHex)

            if dot.isFocused {
                let ringRect = CGRect(x: pt.x - 9, y: pt.y - 9, width: 18, height: 18)
                graphics.fill(Path(ellipseIn: ringRect), with: .color(color.opacity(0.26)))
                graphics.stroke(Path(ellipseIn: ringRect), with: .color(Color.white), lineWidth: 1.3)

                let core = CGRect(x: pt.x - 5.2, y: pt.y - 5.2, width: 10.4, height: 10.4)
                graphics.fill(Path(ellipseIn: core), with: .color(color))
            } else {
                let r: CGFloat = dot.isLapped ? 3.5 : 4.5
                let rect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                graphics.fill(Path(ellipseIn: rect), with: .color(color.opacity(dot.isLapped ? 0.45 : 0.95)))
                graphics.stroke(Path(ellipseIn: rect), with: .color(PitColor.canvas), lineWidth: 1.0)
            }

            // Show crisp acronym labels for focused car and cars near the pit exit zone or top 6
            let nearExit = abs(TrackInterpolator.wrapAngleRadians(dot.angleRadians - exitAngle)) < 0.72
            let shouldLabel = dot.isFocused || (!dot.isLapped && (nearExit || dot.position <= 5))
            guard shouldLabel else { continue }

            let labelPos = polarPoint(center: center, radius: dotRadius + (dot.isFocused ? 17 : 15), relativeAngle: dot.angleRadians)
            let labelRect = CGRect(x: labelPos.x - 14, y: labelPos.y - 6, width: 28, height: 12)
            let collides = placedLabelRects.contains { $0.intersects(labelRect.insetBy(dx: -1, dy: -1)) }
            if collides && !dot.isFocused { continue }

            placedLabelRects.append(labelRect)
            let labelText: Text = Text(dot.acronym)
                .font(.system(size: 8.5, weight: dot.isFocused || nearExit ? .bold : .medium, design: .monospaced))
                .foregroundStyle(dot.isFocused ? Color.white : (nearExit ? PitColor.textPrimary : PitColor.textSecondary))
            graphics.draw(labelText, at: labelPos, anchor: .center)
        }
    }

    private func handleTap(at location: CGPoint, canvasSize: CGSize) {
        let frame = engine.livePitWindowFrame(at: Date())
        let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.52)
        let radius = max(36, min(canvasSize.width * 0.36, canvasSize.height * 0.38))

        var nearest: (driverNumber: Int, distance: CGFloat)?
        for dot in frame.dots {
            let dotRadius = dot.isLapped ? radius * 0.84 : radius
            let pt = polarPoint(center: center, radius: dotRadius, relativeAngle: dot.angleRadians)
            let dist = hypot(pt.x - location.x, pt.y - location.y)
            if dist <= 26.0 {
                if let current = nearest {
                    if dist < current.distance { nearest = (dot.driverNumber, dist) }
                } else {
                    nearest = (dot.driverNumber, dist)
                }
            }
        }

        if let hit = nearest {
            PitHaptics.selection()
            engine.focusDriver(hit.driverNumber)
        }
    }

    /// Maps relative angle (`0` = 12 o'clock top, positive = clockwise) into Canvas coordinates.
    private func polarPoint(center: CGPoint, radius: CGFloat, relativeAngle: Double) -> CGPoint {
        let canvasAngle = relativeAngle - Double.pi * 0.5
        return CGPoint(
            x: center.x + CGFloat(cos(canvasAngle)) * radius,
            y: center.y + CGFloat(sin(canvasAngle)) * radius
        )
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

// MARK: - Cached Static 360° Polar Radar Grid

private struct StaticRadarRingLayer: View {
    var body: some View {
        Canvas { graphics, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.52)
            let radius = max(36, min(size.width * 0.36, size.height * 0.38))

            // Outer reference ring (main track lap loop)
            let mainCircle = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            graphics.stroke(Path(ellipseIn: mainCircle), with: .color(Color.white.opacity(0.16)), lineWidth: 1.5)

            // Inner lapped-traffic reference orbit
            let innerRadius = radius * 0.84
            let innerCircle = CGRect(x: center.x - innerRadius, y: center.y - innerRadius, width: innerRadius * 2, height: innerRadius * 2)
            graphics.stroke(
                Path(ellipseIn: innerCircle),
                with: .color(Color.white.opacity(0.06)),
                style: StrokeStyle(lineWidth: 0.8, dash: [3, 4])
            )

            // 12 radial clock ticks (30° steps)
            for step in 0..<12 {
                let angle = (Double(step) / 12.0) * 2.0 * Double.pi - Double.pi * 0.5
                let isCardinal = step % 3 == 0
                let tickStart = radius - (isCardinal ? 6.0 : 3.5)
                let tickEnd = radius + (isCardinal ? 4.0 : 2.0)

                var tick = Path()
                tick.move(to: CGPoint(
                    x: center.x + CGFloat(cos(angle)) * tickStart,
                    y: center.y + CGFloat(sin(angle)) * tickStart
                ))
                tick.addLine(to: CGPoint(
                    x: center.x + CGFloat(cos(angle)) * tickEnd,
                    y: center.y + CGFloat(sin(angle)) * tickEnd
                ))
                graphics.stroke(
                    tick,
                    with: .color(step == 0 ? Color.white.opacity(0.75) : Color.white.opacity(isCardinal ? 0.22 : 0.10)),
                    lineWidth: step == 0 ? 1.8 : 0.9
                )
            }
        }
    }
}
