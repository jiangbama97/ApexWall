import SwiftUI

public enum AppTab: String, CaseIterable, Hashable {
    case pitWall
    case telemetry
    case control
    case season
}

struct RootTabView: View {
    @State private var selectedTab: AppTab = .pitWall

    var body: some View {
        TabView(selection: $selectedTab) {
            PitWallView()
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
