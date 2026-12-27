import CoreGraphics
import Foundation

// MARK: - Normalized Static Circuit Geometry

/// Aspect-ratio-preserving normalized circuit layout (`[0, 1] x [0, 1]`) for fast `.drawingGroup()` rendering.
public struct NormalizedTrackGeometry: Sendable, Equatable {
    public let minX: Double
    public let maxX: Double
    public let minY: Double
    public let maxY: Double
    public let scaleSpan: Double
    public let xOffset: Double
    public let yOffset: Double
    public let outlinePoints: [CGPoint]
    public let startFinishPoint: CGPoint?
    public let startFinishTangentRadians: Double

    public var isEmpty: Bool {
        outlinePoints.count < 8
    }

    public static let empty = NormalizedTrackGeometry(
        minX: 0,
        maxX: 1,
        minY: 0,
        maxY: 1,
        scaleSpan: 1,
        xOffset: 0,
        yOffset: 0,
        outlinePoints: [],
        startFinishPoint: nil,
        startFinishTangentRadians: 0
    )

    /// Converts a raw OpenF1 `(x, y)` coordinate into normalized unit-square space with Y inverted for screen drawing.
    public func normalizeRaw(x: Double, y: Double) -> CGPoint {
        guard scaleSpan > 0.0001 else { return CGPoint(x: 0.5, y: 0.5) }
        let nx = ((x - minX) / scaleSpan) + xOffset
        let ny = 1.0 - (((y - minY) / scaleSpan) + yOffset)
        return CGPoint(x: nx, y: ny)
    }

    /// Maps a normalized `[0, 1]` point into a `Canvas` rect with uniform aspect ratio and guaranteed safe padding.
    public func pointInCanvas(_ normalized: CGPoint, canvasSize: CGSize, padding: CGFloat) -> CGPoint {
        let usableW = max(1, canvasSize.width - padding * 2)
        let usableH = max(1, canvasSize.height - padding * 2)
        let side = min(usableW, usableH)
        let originX = (canvasSize.width - side) * 0.5
        let originY = (canvasSize.height - side) * 0.5
        return CGPoint(
            x: originX + normalized.x * side,
            y: originY + normalized.y * side
        )
    }
}

// MARK: - Live Frame DTOs (Consumed by 120fps Canvas)

public struct TrackCarFrame: Identifiable, Sendable {
    public let driverNumber: Int
    public let acronym: String
    public let teamName: String
    public let teamColourHex: String?
    public let position: Int
    public let normalizedPoint: CGPoint
    public let isFocused: Bool

    public var id: Int { driverNumber }
}

public struct PitWindowDot: Identifiable, Sendable, Equatable {
    public let driverNumber: Int
    public let acronym: String
    public let teamName: String
    public let teamColourHex: String?
    public let position: Int
    /// Radians relative to 12 o'clock (0 = focused car, positive = clockwise ahead, negative = counter-clockwise behind).
    public let angleRadians: Double
    public let deltaSeconds: Double
    public let isFocused: Bool
    public let isLapped: Bool

    public var id: Int { driverNumber }
}

public struct PitExitPrediction: Sendable, Equatable {
    public let focusedDriverNumber: Int
    public let focusedAcronym: String
    public let focusedPosition: Int
    public let projectedPosition: Int
    public let pitLossSeconds: Double
    public let exitAngleRadians: Double
    public let carAheadAcronym: String?
    public let gapToCarAhead: Double?
    public let carBehindAcronym: String?
    public let gapToCarBehind: Double?
    public let summaryText: String
}

public struct PitWindowFrame: Sendable {
    public let dots: [PitWindowDot]
    public let prediction: PitExitPrediction?
    public let referenceLapDuration: Double

    public static let empty = PitWindowFrame(dots: [], prediction: nil, referenceLapDuration: 90.0)
}

// MARK: - Track Interpolator & Pit Window Math

public enum TrackInterpolator {
    /// Builds an aspect-preserving normalized track outline from a single clean reference lap.
    public static func buildGeometry(from rawPoints: [TimedTrackPoint]) -> NormalizedTrackGeometry {
        let valid = rawPoints.filter { !($0.x == 0 && $0.y == 0) }
        guard valid.count >= 10 else { return .empty }

        var minX = Double.greatestFiniteMagnitude
        var maxX = -Double.greatestFiniteMagnitude
        var minY = Double.greatestFiniteMagnitude
        var maxY = -Double.greatestFiniteMagnitude

        for pt in valid {
            if pt.x < minX { minX = pt.x }
            if pt.x > maxX { maxX = pt.x }
            if pt.y < minY { minY = pt.y }
            if pt.y > maxY { maxY = pt.y }
        }

        let spanX = max(1.0, maxX - minX)
        let spanY = max(1.0, maxY - minY)
        let scaleSpan = max(spanX, spanY)

        // Center shorter axis inside [0, 1] square
        let xOffset = (1.0 - (spanX / scaleSpan)) * 0.5
        let yOffset = (1.0 - (spanY / scaleSpan)) * 0.5

        let baseGeometry = NormalizedTrackGeometry(
            minX: minX,
            maxX: maxX,
            minY: minY,
            maxY: maxY,
            scaleSpan: scaleSpan,
            xOffset: xOffset,
            yOffset: yOffset,
            outlinePoints: [],
            startFinishPoint: nil,
            startFinishTangentRadians: 0
        )

        // Subsample gently if needed while preserving corner crispness
        let strideStep = max(1, valid.count / 340)
        var normalized: [CGPoint] = []
        normalized.reserveCapacity(min(valid.count, 360))
        var idx = 0
        while idx < valid.count {
            let p = baseGeometry.normalizeRaw(x: valid[idx].x, y: valid[idx].y)
            if let last = normalized.last {
                let dx = p.x - last.x
                let dy = p.y - last.y
                if (dx * dx + dy * dy) > 0.000004 {
                    normalized.append(p)
                }
            } else {
                normalized.append(p)
            }
            idx += strideStep
        }

        let sfPoint = normalized.first
        var sfTangent: Double = 0
        if normalized.count >= 4, let first = normalized.first {
            let next = normalized[min(3, normalized.count - 1)]
            sfTangent = atan2(Double(next.y - first.y), Double(next.x - first.x))
        }

        return NormalizedTrackGeometry(
            minX: minX,
            maxX: maxX,
            minY: minY,
            maxY: maxY,
            scaleSpan: scaleSpan,
            xOffset: xOffset,
            yOffset: yOffset,
            outlinePoints: normalized,
            startFinishPoint: sfPoint,
            startFinishTangentRadians: sfTangent
        )
    }

    /// Interpolates a car's continuous `(x, y)` coordinate at `epoch` from ~3.7Hz sorted samples.
    /// Uses Catmull-Rom cubic interpolation for smooth corner trajectories and falls back to linear on edges.
    public static func interpolate(
        samples: [TimedTrackPoint],
        at epoch: TimeInterval
    ) -> (x: Double, y: Double)? {
        guard !samples.isEmpty else { return nil }

        if let first = samples.first, epoch <= first.epoch {
            return (first.epoch - epoch) <= 2.0 ? (first.x, first.y) : nil
        }
        if let last = samples.last, epoch >= last.epoch {
            return (epoch - last.epoch) <= 2.0 ? (last.x, last.y) : nil
        }

        // Binary search for index `right` such that samples[right - 1].epoch <= epoch <= samples[right].epoch
        var low = 0
        var high = samples.count - 1
        while low < high {
            let mid = (low + high) / 2
            if samples[mid].epoch < epoch {
                low = mid + 1
            } else {
                high = mid
            }
        }

        let rightIdx = max(1, low)
        let leftIdx = rightIdx - 1
        let p1 = samples[leftIdx]
        let p2 = samples[rightIdx]
        let dt = p2.epoch - p1.epoch
        guard dt > 0.0001 else { return (p1.x, p1.y) }

        // Avoid interpolating across huge telemetry dropouts (> 6s)
        if dt > 6.0 {
            return (epoch - p1.epoch) < (p2.epoch - epoch) ? (p1.x, p1.y) : (p2.x, p2.y)
        }

        let t = min(1.0, max(0.0, (epoch - p1.epoch) / dt))

        // Catmull-Rom spline when tight 4-point neighborhood exists (3.7Hz ~0.27s intervals)
        if leftIdx >= 1 && rightIdx + 1 < samples.count && dt <= 1.2 {
            let p0 = samples[leftIdx - 1]
            let p3 = samples[rightIdx + 1]
            if (p1.epoch - p0.epoch) <= 1.2 && (p3.epoch - p2.epoch) <= 1.2 {
                let x = catmullRom(p0.x, p1.x, p2.x, p3.x, t: t)
                let y = catmullRom(p0.y, p1.y, p2.y, p3.y, t: t)
                return (x, y)
            }
        }

        let x = p1.x + (p2.x - p1.x) * t
        let y = p1.y + (p2.y - p1.y) * t
        return (x, y)
    }

    private static func catmullRom(_ v0: Double, _ v1: Double, _ v2: Double, _ v3: Double, t: Double) -> Double {
        let t2 = t * t
        let t3 = t2 * t
        return 0.5 * (
            (2.0 * v1)
            + (-v0 + v2) * t
            + (2.0 * v0 - 5.0 * v1 + 4.0 * v2 - v3) * t2
            + (-v0 + 3.0 * v1 - 3.0 * v2 + v3) * t3
        )
    }

    /// Computes 360° Pit Window Radar coordinates and exact projected pit-exit drop-in traffic.
    public static func buildPitWindow(
        cars: [(driverNumber: Int, acronym: String, teamName: String, teamColourHex: String?, position: Int, gapToLeaderSeconds: Double?, isLapped: Bool)],
        focusedDriverNumber: Int?,
        pitLossSeconds: Double,
        referenceLapDuration: Double
    ) -> PitWindowFrame {
        guard !cars.isEmpty else { return .empty }
        let safeLap = max(55.0, min(160.0, referenceLapDuration))

        // Resolve focus target (explicit selection -> fallback to P1)
        let focusedCar = cars.first(where: { $0.driverNumber == focusedDriverNumber })
            ?? cars.min(by: { $0.position < $1.position })
            ?? cars[0]

        let focusedGap = focusedCar.gapToLeaderSeconds ?? 0.0

        var dots: [PitWindowDot] = []
        dots.reserveCapacity(cars.count)

        for car in cars {
            let delta: Double
            if car.driverNumber == focusedCar.driverNumber {
                delta = 0.0
            } else if let gap = car.gapToLeaderSeconds {
                delta = gap - focusedGap
            } else {
                // Approximate spacing for lapped/unavailable cars so radar stays populated cleanly
                delta = Double(car.position - focusedCar.position) * 2.2
            }

            // Ahead (delta < 0) -> clockwise positive; Behind (delta > 0) -> counter-clockwise negative
            let rawAngle = (-delta / safeLap) * 2.0 * Double.pi
            let wrappedAngle = wrapAngleRadians(rawAngle)

            dots.append(PitWindowDot(
                driverNumber: car.driverNumber,
                acronym: car.acronym,
                teamName: car.teamName,
                teamColourHex: car.teamColourHex,
                position: car.position,
                angleRadians: wrappedAngle,
                deltaSeconds: delta,
                isFocused: car.driverNumber == focusedCar.driverNumber,
                isLapped: car.isLapped
            ))
        }

        // Virtual pit-exit projection
        let projectedGap = focusedGap + pitLossSeconds
        let exitAngle = wrapAngleRadians((-pitLossSeconds / safeLap) * 2.0 * Double.pi)

        let competitors = cars
            .filter { $0.driverNumber != focusedCar.driverNumber && $0.gapToLeaderSeconds != nil && !$0.isLapped }
            .sorted { ($0.gapToLeaderSeconds ?? 0) < ($1.gapToLeaderSeconds ?? 0) }

        var carsAheadCount = 0
        var closestAhead: (acronym: String, gap: Double)?
        var closestBehind: (acronym: String, gap: Double)?

        for comp in competitors {
            guard let compGap = comp.gapToLeaderSeconds else { continue }
            if compGap <= projectedGap {
                carsAheadCount += 1
                closestAhead = (comp.acronym, projectedGap - compGap)
            } else if closestBehind == nil {
                closestBehind = (comp.acronym, compGap - projectedGap)
            }
        }

        let projectedPos = carsAheadCount + 1
        let summaryText: String
        if let ahead = closestAhead, let behind = closestBehind {
            summaryText = String(
                format: "出站预计 P%02d · %@ (+%.1fs) 与 %@ (-%.1fs) 之间",
                projectedPos,
                ahead.acronym,
                ahead.gap,
                behind.acronym,
                behind.gap
            )
        } else if let behind = closestBehind {
            summaryText = String(
                format: "出站预计 P%02d · 洁净空气领先 %@ %.1fs",
                projectedPos,
                behind.acronym,
                behind.gap
            )
        } else if let ahead = closestAhead {
            summaryText = String(
                format: "出站预计 P%02d · 落后 %@ +%.1fs",
                projectedPos,
                ahead.acronym,
                ahead.gap
            )
        } else {
            summaryText = String(format: "出站预计 P%02d · 进站损耗 %.1fs", projectedPos, pitLossSeconds)
        }

        let prediction = PitExitPrediction(
            focusedDriverNumber: focusedCar.driverNumber,
            focusedAcronym: focusedCar.acronym,
            focusedPosition: focusedCar.position,
            projectedPosition: projectedPos,
            pitLossSeconds: pitLossSeconds,
            exitAngleRadians: exitAngle,
            carAheadAcronym: closestAhead?.acronym,
            gapToCarAhead: closestAhead?.gap,
            carBehindAcronym: closestBehind?.acronym,
            gapToCarBehind: closestBehind?.gap,
            summaryText: summaryText
        )

        return PitWindowFrame(
            dots: dots,
            prediction: prediction,
            referenceLapDuration: safeLap
        )
    }

    /// Wraps an angle in radians into `[-π, π)`.
    public static func wrapAngleRadians(_ angle: Double) -> Double {
        let twoPi = 2.0 * Double.pi
        var wrapped = angle.truncatingRemainder(dividingBy: twoPi)
        if wrapped >= Double.pi { wrapped -= twoPi }
        if wrapped < -Double.pi { wrapped += twoPi }
        return wrapped
    }
}
