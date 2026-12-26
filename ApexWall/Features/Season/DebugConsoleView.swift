import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Hidden network diagnostics & disk cache inspector triggered by triple-tapping the version footer in `SeasonView`.
struct DebugConsoleView: View {
    @Environment(\.dismiss) private var dismiss

    let onCacheCleared: (() async -> Void)?

    @State private var logger = NetworkLogger.shared
    @State private var cacheStats = APICacheStats(fileCount: 0, totalBytes: 0)
    @State private var feedbackBanner: String?

    init(onCacheCleared: (() async -> Void)? = nil) {
        self.onCacheCleared = onCacheCleared
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    metricsCard
                    actionRow
                    if let feedbackBanner {
                        Text(feedbackBanner)
                            .pitMono(11, weight: .medium)
                            .foregroundStyle(PitColor.greenPersonal)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(PitColor.greenPersonal.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    logListSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(PitColor.canvas.ignoresSafeArea())
            .navigationTitle("Network Diagnostics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PitColor.textPrimary)
                }
            }
            .task {
                await refreshCacheStats()
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Subviews

    private var metricsCard: some View {
        let errorCount = logger.entries.filter { !$0.isSuccess }.count
        let cacheHitCount = logger.entries.filter(\.cacheHit).count

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("DIAGNOSTIC TELEMETRY")
                    .pitMono(10, weight: .semibold)
                    .foregroundStyle(PitColor.textTertiary)
                    .tracking(1.0)
                Spacer()
                Text(SeasonViewModel.appVersionString)
                    .pitMono(11, weight: .medium)
                    .foregroundStyle(PitColor.textSecondary)
            }

            HStack(spacing: 10) {
                statBlock(title: "REQUESTS", value: "\(logger.entries.count)/\(NetworkLogger.maxEntries)", tint: PitColor.textPrimary)
                statBlock(title: "CACHE HITS", value: "\(cacheHitCount)", tint: PitColor.telemetryCyan)
                statBlock(title: "ERRORS", value: "\(errorCount)", tint: errorCount > 0 ? PitColor.redFlag : PitColor.greenPersonal)
            }

            Divider()
                .overlay(PitColor.divider)

            HStack {
                Text("DISK JSON CACHE")
                    .pitMono(10, weight: .semibold)
                    .foregroundStyle(PitColor.textTertiary)
                Spacer()
                Text("\(cacheStats.fileCount) files · \(cacheStats.formattedSize)")
                    .pitMono(12, weight: .semibold)
                    .foregroundStyle(PitColor.textPrimary)
            }
        }
        .pitCard()
    }

    private func statBlock(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .pitMono(9, weight: .semibold)
                .foregroundStyle(PitColor.textTertiary)
            Text(value)
                .pitMono(16, weight: .bold)
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(PitColor.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button {
                copyLogs()
            } label: {
                Label("复制日志", systemImage: "doc.on.doc")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PitColor.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(PitColor.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(PitColor.cardBorderGradient, lineWidth: 0.6)
                    )
            }
            .buttonStyle(.plain)

            Button {
                Task {
                    await clearDiskCache()
                }
            } label: {
                Label("清除缓存", systemImage: "trash")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PitColor.redFlag)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(PitColor.redFlag.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(PitColor.redFlag.opacity(0.32), lineWidth: 0.6)
                    )
            }
            .buttonStyle(.plain)

            Button {
                PitHaptics.selection()
                logger.clear()
                showFeedback("已清空内存请求日志")
            } label: {
                Image(systemName: "eraser")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PitColor.textSecondary)
                    .frame(width: 44, height: 40)
                    .background(PitColor.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(PitColor.cardBorderGradient, lineWidth: 0.6)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("清空内存日志")
        }
    }

    private var logListSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("RECENT REQUESTS (RING BUFFER)")
                .pitMono(10, weight: .semibold)
                .foregroundStyle(PitColor.textTertiary)
                .tracking(1.0)
                .padding(.horizontal, 4)

            if logger.entries.isEmpty {
                Text("暂无网络请求记录")
                    .font(.system(size: 13))
                    .foregroundStyle(PitColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 28)
                    .pitCard()
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(logger.entries) { entry in
                        logRow(entry)
                    }
                }
            }
        }
    }

    private func logRow(_ entry: NetworkLogEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(entry.statusLabel)
                    .pitMono(10, weight: .bold)
                    .foregroundStyle(statusColor(for: entry))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(statusColor(for: entry).opacity(0.15), in: Capsule())

                Text(entry.method)
                    .pitMono(11, weight: .semibold)
                    .foregroundStyle(PitColor.textSecondary)

                Spacer()

                Text("\(entry.latencyMs) ms")
                    .pitMono(11, weight: .medium)
                    .foregroundStyle(PitColor.textPrimary)

                Text("·")
                    .foregroundStyle(PitColor.textTertiary)

                Text(entry.formattedBytes)
                    .pitMono(11, weight: .regular)
                    .foregroundStyle(PitColor.textSecondary)
            }

            Text(entry.shortPath)
                .pitMono(11, weight: .regular)
                .foregroundStyle(PitColor.textSecondary)
                .lineLimit(2)
                .textSelection(.enabled)

            HStack {
                Text(formatLogTimestamp(entry.timestamp))
                    .pitMono(10, weight: .regular)
                    .foregroundStyle(PitColor.textTertiary)
                Spacer()
                if entry.cacheHit {
                    Text("DISK CACHE")
                        .pitMono(9, weight: .semibold)
                        .foregroundStyle(PitColor.telemetryCyan)
                }
            }

            if let errorSummary = entry.errorSummary {
                Text(errorSummary)
                    .pitMono(11, weight: .medium)
                    .foregroundStyle(PitColor.redFlag)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PitColor.redFlag.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .pitCard(cornerRadius: 12, padding: 12)
    }

    // MARK: - Actions & Helpers

    private func statusColor(for entry: NetworkLogEntry) -> Color {
        if !entry.isSuccess {
            return PitColor.redFlag
        }
        return entry.cacheHit ? PitColor.telemetryCyan : PitColor.greenPersonal
    }

    private func copyLogs() {
        let cacheSummary = "\(cacheStats.fileCount) files (\(cacheStats.formattedSize))"
        let dump = logger.exportText(
            appVersion: SeasonViewModel.appVersionString,
            cacheSummary: cacheSummary
        )
        #if os(iOS)
        UIPasteboard.general.string = dump
        #endif
        PitHaptics.notification(.success)
        showFeedback("已复制 \(logger.entries.count) 条诊断日志到剪贴板")
    }

    private func clearDiskCache() async {
        do {
            try await APIClient.shared.clearCache()
            await refreshCacheStats()
            PitHaptics.notification(.warning)
            showFeedback("已清空本地 JSON 磁盘缓存")
            if let onCacheCleared {
                await onCacheCleared()
            }
        } catch {
            PitHaptics.notification(.error)
            showFeedback("清除缓存失败: \(error.localizedDescription)")
        }
    }

    private func refreshCacheStats() async {
        cacheStats = await APIClient.shared.cacheStats()
    }

    private func showFeedback(_ message: String) {
        withAnimation(.snappy) {
            feedbackBanner = message
        }
    }

    private func formatLogTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = BeijingTimeFormatter.timeZone
        formatter.dateFormat = "HH:mm:ss.SSS"
        return "\(formatter.string(from: date)) CST"
    }
}
