import SwiftUI

/// Precision OLED standby screen for Phase 2 / Phase 3 modules so all four tabs maintain visual unity.
struct FeaturePlaceholderView: View {
    let moduleCode: String
    let phaseTag: String
    let title: String
    let subtitle: String
    let systemImage: String
    let highlights: [String]
    let showTyrePreview: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Header status card
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(PitColor.telemetryCyan)
                                    .frame(width: 6, height: 6)
                                Text(moduleCode)
                                    .pitMono(11, weight: .semibold)
                                    .foregroundStyle(PitColor.textSecondary)
                            }
                            Spacer()
                            Text(phaseTag)
                                .pitMono(11, weight: .semibold)
                                .foregroundStyle(PitColor.textPrimary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(PitColor.surfaceElevated, in: Capsule())
                        }

                        HStack(alignment: .center, spacing: 14) {
                            Image(systemName: systemImage)
                                .font(.system(size: 24, weight: .medium))
                                .foregroundStyle(PitColor.textPrimary)
                                .frame(width: 48, height: 48)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(PitColor.surfaceElevated)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(PitColor.cardBorderGradient, lineWidth: 0.6)
                                )

                            VStack(alignment: .leading, spacing: 4) {
                                Text(title)
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(PitColor.textPrimary)
                                Text(subtitle)
                                    .font(.system(size: 13))
                                    .foregroundStyle(PitColor.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        Divider()
                            .overlay(PitColor.divider)

                        VStack(alignment: .leading, spacing: 10) {
                            Text("SCHEDULED CAPABILITIES")
                                .pitMono(10, weight: .semibold)
                                .foregroundStyle(PitColor.textTertiary)
                                .tracking(1.0)

                            ForEach(highlights, id: \.self) { item in
                                HStack(alignment: .top, spacing: 10) {
                                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                        .fill(PitColor.textTertiary)
                                        .frame(width: 3, height: 14)
                                        .padding(.top, 2)
                                    Text(item)
                                        .font(.system(size: 14))
                                        .foregroundStyle(PitColor.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .pitCard()

                    if showTyrePreview {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("COMPOUND TELEMETRY SPEC")
                                    .pitMono(10, weight: .semibold)
                                    .foregroundStyle(PitColor.textTertiary)
                                    .tracking(1.0)
                                Spacer()
                                Text("PIRELLI F1")
                                    .pitMono(10, weight: .medium)
                                    .foregroundStyle(PitColor.textSecondary)
                            }

                            HStack(spacing: 0) {
                                ForEach([TyreCompound.soft, .medium, .hard, .intermediate, .wet], id: \.self) { compound in
                                    VStack(spacing: 6) {
                                        TyreBadgeView(compound: compound, size: 28)
                                        Text(compound.label.uppercased())
                                            .pitMono(9, weight: .medium)
                                            .foregroundStyle(PitColor.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .pitCard()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(PitColor.canvas.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
