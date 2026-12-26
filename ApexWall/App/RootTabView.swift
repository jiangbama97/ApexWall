import SwiftUI

public enum AppTab: String, CaseIterable, Hashable {
    case pitWall
    case telemetry
    case control
    case season
}

struct RootTabView: View {
    // Phase 1 defaults to Season Hub
    @State private var selectedTab: AppTab = .season

    var body: some View {
        TabView(selection: $selectedTab) {
            FeaturePlaceholderView(
                moduleCode: "MOD-01",
                phaseTag: "PHASE 2",
                title: "Pit Wall",
                subtitle: "实时计时塔 · 120Hz 赛道图 · 360° 进站窗口雷达",
                systemImage: "flag.checkered.2.crossed",
                highlights: [
                    "OpenF1 3.7Hz -> 120fps 平滑赛道插值与回放倍速",
                    "Gap / Interval 一键切换与车手聚焦高亮",
                    "静态赛道缓存与动态车点分层渲染"
                ],
                showTyrePreview: true
            )
            .tabItem {
                Label("Pit Wall", systemImage: "flag.checkered")
            }
            .tag(AppTab.pitWall)

            FeaturePlaceholderView(
                moduleCode: "MOD-02",
                phaseTag: "PHASE 3",
                title: "Telemetry",
                subtitle: "双车手遥测实验室 · 多通道同步游标",
                systemImage: "waveform.path.ecg",
                highlights: [
                    "Speed / Throttle-Brake / Gear / Delta-T 四轨对齐图表",
                    "顶部固定迷你赛道同步映射当前游标弯角",
                    "触感反馈逐米微调与单圈对比"
                ],
                showTyrePreview: false
            )
            .tabItem {
                Label("Telemetry", systemImage: "chart.xyaxis.line")
            }
            .tag(AppTab.telemetry)

            FeaturePlaceholderView(
                moduleCode: "MOD-03",
                phaseTag: "PHASE 3",
                title: "Control",
                subtitle: "赛会控制指令 · 气象条 · Team Radio 音频波形",
                systemImage: "antenna.radiowaves.left.and.right",
                highlights: [
                    "赛道温度 / 气温 / 湿度 / 降水概率实时状态条",
                    "FIA 赛会黄旗、安全车与调查通告时间线",
                    "原生 AVPlayer 车队无线电音频回放"
                ],
                showTyrePreview: false
            )
            .tabItem {
                Label("Control", systemImage: "dot.radiowaves.left.and.right")
            }
            .tag(AppTab.control)

            SeasonView()
                .tabItem {
                    Label("Season", systemImage: "calendar")
                }
                .tag(AppTab.season)
        }
        .tint(Color.white)
        .background(PitColor.canvas.ignoresSafeArea())
        .onChange(of: selectedTab) { _, _ in
            PitHaptics.selection()
        }
    }
}
