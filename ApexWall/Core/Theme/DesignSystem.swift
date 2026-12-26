import SwiftUI
#if os(iOS)
import UIKit
#endif

// MARK: - Hex Color Support

public extension Color {
    /// Initializes a `Color` from a 6-digit RGB hex string (with or without leading `#`).
    init(hex: String) {
        let sanitized = hex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var value: UInt64 = 0
        Scanner(string: sanitized).scanHexInt64(&value)

        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}

// MARK: - OLED Pit Wall Color Tokens

public enum PitColor {
    /// Pure OLED black primary canvas (`#000000`).
    public static let canvas = Color(hex: "000000")

    /// Primary instrument card surface (`#0E1116`).
    public static let surface = Color(hex: "0E1116")

    /// Elevated control / nested row surface (`#161B22`).
    public static let surfaceElevated = Color(hex: "161B22")

    /// Subtle track background for progress/points bars (`#1D232D`).
    public static let barTrack = Color(hex: "1D232D")

    /// Hairline divider color.
    public static let divider = Color.white.opacity(0.08)

    /// Vertical hairline card border gradient (`white 0.14 -> 0.05`).
    public static let cardBorderGradient = LinearGradient(
        colors: [
            Color.white.opacity(0.14),
            Color.white.opacity(0.05)
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    /// Floating glass capsule border gradient.
    public static let capsuleBorderGradient = LinearGradient(
        colors: [
            Color.white.opacity(0.18),
            Color.white.opacity(0.06)
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    // Typography hierarchy
    public static let textPrimary = Color.white
    public static let textSecondary = Color(white: 0.62)
    public static let textTertiary = Color(white: 0.42)

    // F1 Semantic Signals (high saturation reserved strictly for racing telemetry & flags)
    public static let purpleBest = Color(hex: "A855F7")
    public static let greenPersonal = Color(hex: "22C55E")
    public static let yellowFlag = Color(hex: "FACC15")
    public static let redFlag = Color(hex: "EF4444")
    public static let safetyCar = Color(hex: "F59E0B")
    public static let telemetryCyan = Color(hex: "38BDF8")
}

// MARK: - 2026 / 2027 F1 Constructor Palette

public enum ConstructorPalette {
    public static let mclaren = Color(hex: "FF8000")
    public static let ferrari = Color(hex: "E8002D")
    public static let redBull = Color(hex: "3671C6")
    public static let mercedes = Color(hex: "27F4D2")
    public static let astonMartin = Color(hex: "229971")
    public static let alpine = Color(hex: "0093CC")
    public static let williams = Color(hex: "64C4FF")
    public static let racingBulls = Color(hex: "6692FF")
    public static let haas = Color(hex: "B6BABD")
    public static let audi = Color(hex: "F50537")
    public static let cadillac = Color(hex: "D4AF37")
    public static let sauberLegacy = Color(hex: "52E252")
    public static let fallback = Color(hex: "8E95A0")

    /// Resolves a constructor's official livery accent color from Jolpica `constructorId` or display name.
    public static func color(for constructorId: String?, name: String? = nil) -> Color {
        let key = [constructorId, name]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")

        if key.contains("mclaren") { return mclaren }
        if key.contains("ferrari") { return ferrari }
        if key.contains("red_bull") || key.contains("red bull") { return redBull }
        if key.contains("mercedes") { return mercedes }
        if key.contains("aston") { return astonMartin }
        if key.contains("alpine") { return alpine }
        if key.contains("williams") { return williams }
        if key.contains("audi") { return audi }
        if key.contains("cadillac") || key.contains("andretti") { return cadillac }
        if key.contains("haas") { return haas }
        if key.contains("racing_bulls") || key.contains("racing bulls") || key.contains("vcarb") || key.contains("alphatauri") || constructorId?.lowercased() == "rb" || key.contains("rb f1") {
            return racingBulls
        }
        if key.contains("sauber") || key.contains("kick") || key.contains("stake") {
            return sauberLegacy
        }
        return fallback
    }

    /// Compact pit-wall constructor display label for tight telemetry rows.
    public static func compactName(for constructorId: String?, fallbackName: String) -> String {
        switch constructorId?.lowercased() {
        case "mercedes": return "Mercedes"
        case "ferrari": return "Ferrari"
        case "red_bull": return "Red Bull"
        case "mclaren": return "McLaren"
        case "aston_martin": return "Aston Martin"
        case "alpine": return "Alpine"
        case "williams": return "Williams"
        case "rb", "racing_bulls": return "Racing Bulls"
        case "haas": return "Haas"
        case "audi": return "Audi"
        case "cadillac": return "Cadillac"
        default: return fallbackName
        }
    }
}

// MARK: - Pirelli Tyre Compounds & Realistic Sidewall Badge

public enum TyreCompound: String, Codable, CaseIterable, Sendable {
    case soft = "SOFT"
    case medium = "MEDIUM"
    case hard = "HARD"
    case intermediate = "INTERMEDIATE"
    case wet = "WET"
    case unknown = "UNKNOWN"

    public init(apiString: String?) {
        switch apiString?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "S", "SOFT":
            self = .soft
        case "M", "MEDIUM":
            self = .medium
        case "H", "HARD":
            self = .hard
        case "I", "INTER", "INTERMEDIATE":
            self = .intermediate
        case "W", "WET", "FULL WET":
            self = .wet
        default:
            self = .unknown
        }
    }

    public var code: String {
        switch self {
        case .soft: return "S"
        case .medium: return "M"
        case .hard: return "H"
        case .intermediate: return "I"
        case .wet: return "W"
        case .unknown: return "?"
        }
    }

    public var sidewallColor: Color {
        switch self {
        case .soft: return Color(hex: "EF4444")
        case .medium: return Color(hex: "FACC15")
        case .hard: return Color(hex: "F1F5F9")
        case .intermediate: return Color(hex: "22C55E")
        case .wet: return Color(hex: "3B82F6")
        case .unknown: return Color(hex: "6B7280")
        }
    }

    public var label: String {
        switch self {
        case .soft: return "Soft"
        case .medium: return "Medium"
        case .hard: return "Hard"
        case .intermediate: return "Inter"
        case .wet: return "Wet"
        case .unknown: return "Unknown"
        }
    }
}

/// Minimalist Pirelli F1 tyre sidewall badge with segmented compound arcs and monospaced compound code.
public struct TyreBadgeView: View {
    public let compound: TyreCompound
    public var size: CGFloat
    public var laps: Int?

    public init(compound: TyreCompound, size: CGFloat = 24, laps: Int? = nil) {
        self.compound = compound
        self.size = size
        self.laps = laps
    }

    public var body: some View {
        HStack(spacing: 5) {
            ZStack {
                // Dark rubber tyre casing
                Circle()
                    .fill(Color(hex: "14171D"))
                    .overlay(
                        Circle()
                            .stroke(Color.white.opacity(0.08), lineWidth: max(0.75, size * 0.03))
                    )

                // Segmented Pirelli sidewall arcs (upper-left & lower-right signature)
                Circle()
                    .trim(from: 0.06, to: 0.44)
                    .stroke(
                        compound.sidewallColor,
                        style: StrokeStyle(lineWidth: max(2.2, size * 0.13), lineCap: .round)
                    )
                    .padding(size * 0.11)
                    .rotationEffect(.degrees(-25))

                Circle()
                    .trim(from: 0.56, to: 0.94)
                    .stroke(
                        compound.sidewallColor,
                        style: StrokeStyle(lineWidth: max(2.2, size * 0.13), lineCap: .round)
                    )
                    .padding(size * 0.11)
                    .rotationEffect(.degrees(-25))

                // Inner wheel rim core
                Circle()
                    .fill(Color(hex: "090B0E"))
                    .padding(size * 0.24)

                Text(compound.code)
                    .font(.system(size: size * 0.44, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(compound == .hard ? Color.white : compound.sidewallColor)
            }
            .frame(width: size, height: size)

            if let laps {
                Text("\(laps)L")
                    .font(.system(size: max(10, size * 0.46), weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(PitColor.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(laps.map { "\(compound.label) tyre, \($0) laps" } ?? "\(compound.label) tyre")
    }
}

// MARK: - Precision Surface Modifiers

public struct PitCardModifier: ViewModifier {
    public var cornerRadius: CGFloat
    public var padding: CGFloat

    public init(cornerRadius: CGFloat = 16, padding: CGFloat = 16) {
        self.cornerRadius = cornerRadius
        self.padding = padding
    }

    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(PitColor.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(PitColor.cardBorderGradient, lineWidth: 0.6)
            )
    }
}

public struct PitGlassCapsuleModifier: ViewModifier {
    public init() {}

    public func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(PitColor.capsuleBorderGradient, lineWidth: 0.6)
            )
    }
}

// MARK: - Zero-Jitter Typography & Surface Extensions

public extension View {
    /// Applies the standard ApexWall OLED instrument card surface (`#0E1116` + 0.6pt vertical hairline border).
    func pitCard(cornerRadius: CGFloat = 16, padding: CGFloat = 16) -> some View {
        modifier(PitCardModifier(cornerRadius: cornerRadius, padding: padding))
    }

    /// Applies the floating native `.ultraThinMaterial` capsule chrome.
    func pitGlassCapsule() -> some View {
        modifier(PitGlassCapsuleModifier())
    }

    /// Zero-jitter monospaced numerals for lap times, gaps, intervals, speeds, gears, and countdowns.
    func pitMono(_ size: CGFloat, weight: Font.Weight = .regular) -> some View {
        font(.system(size: size, weight: weight, design: .monospaced))
            .monospacedDigit()
    }

    /// Applies smooth numeric rolling transition for live updating counters and positions.
    func pitLiveNumber<V: Equatable>(value: V) -> some View {
        contentTransition(.numericText())
            .animation(.snappy, value: value)
    }
}

// MARK: - Cross-Platform Haptics (Watch/Widget Safe)

@MainActor
public enum PitHaptics {
    public enum ImpactStyle: Sendable {
        case light
        case medium
        case rigid
    }

    public enum NotificationType: Sendable {
        case success
        case warning
        case error
    }

    public static func selection() {
        #if os(iOS)
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
        #endif
    }

    public static func impact(_ style: ImpactStyle = .light) {
        #if os(iOS)
        let uiStyle: UIImpactFeedbackGenerator.FeedbackStyle
        switch style {
        case .light: uiStyle = .light
        case .medium: uiStyle = .medium
        case .rigid: uiStyle = .rigid
        }
        let generator = UIImpactFeedbackGenerator(style: uiStyle)
        generator.prepare()
        generator.impactOccurred()
        #endif
    }

    public static func notification(_ type: NotificationType) {
        #if os(iOS)
        let uiType: UINotificationFeedbackGenerator.FeedbackType
        switch type {
        case .success: uiType = .success
        case .warning: uiType = .warning
        case .error: uiType = .error
        }
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(uiType)
        #endif
    }
}
