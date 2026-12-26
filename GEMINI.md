# ApexWall — Cloud-Only Engineering Constitution

## 1. Project Identity & Environment
- **App Name**: ApexWall (`com.apexwall.ios`)
- **Goal**: Apple-grade, Pit Wall precision F1 telemetry & timing iOS app (iOS 17.0+, native SwiftUI).
- **Execution Mode (Pure Cloud / No Local macOS / No `gh` CLI)**:
  - You are running in a headless Linux cloud sandbox. NEVER run `xcodebuild`, `swift build`, `simctl`, or `gh` commands.
  - Project generation is strictly managed via `project.yml` (XcodeGen). NEVER create or hand-edit `.xcodeproj` or `.pbxproj`.
  - Do NOT modify `.github/workflows/*.yml` unless explicitly requested.
  - After completing a milestone and passing your static audit, commit changes / open a PR, summarize all modified files, and tell the user it is ready for manual GitHub Actions build.

## 2. Hard Technical Constraints
- **Swift Version**: Strictly `5.9` (`SWIFT_VERSION: "5.9"` in `project.yml`) to prevent Swift 6 strict concurrency failures in CI.
- **Zero External SPM Dependencies**: Use ONLY Apple native frameworks (`SwiftUI`, `Observation`, `Charts`, `AVFoundation`, `Foundation`, `UIKit` for haptics). Zero SPM keeps CI fast and reliable.
- **Architecture**: Modern iOS 17 `@Observable`. Strictly decouple high-frequency telemetry/playhead state (60–120fps) from low-frequency leaderboard/timing tower state.
- **Future Watch/Widget Readiness**: Keep models, services, and engines inside `ApexWall/Core/` without UIKit coupling (wrap haptics in `#if os(iOS)`).

## 3. Apple-Grade "Pit Wall" Visual Rules (Non-Negotiable)
- **OLED Precision Surface**:
  - Background canvas: `#000000` (pure OLED black).
  - Cards: `#0E1116` with `RoundedRectangle(cornerRadius: 16, style: .continuous)` and subtle `0.6pt` vertical hairline border (`white 0.14 -> 0.05`).
  - Floating controls (playback bar, delay slider): native `.ultraThinMaterial` capsules.
  - NO neon glow, NO gaming gradients. Reserve high-saturation colors strictly for F1 semantics (purple/green/yellow timing, tyre compounds, track flags, constructor strips).
- **Zero-Jitter Numerals**:
  - Every lap time, gap, interval, speed, gear, and countdown MUST use `.font(.system(..., design: .monospaced)).monospacedDigit()`.
  - Live changing numbers (lap count, countdown, position) MUST use `.contentTransition(.numericText())` + `.animation(.snappy, value: ...)`.
- **120Hz ProMotion & Haptics**:
  - Track map and Pit Window Radar MUST separate cached static geometry (`.drawingGroup()`) from dynamic car dots via `TimelineView(.animation)` + `Canvas`.
  - Use subtle `UISelectionFeedbackGenerator` haptics for Gap/Interval toggles, speed switches, and telemetry scrubbing.

## 4. Data Sources & Off-Season Resilience
- **Calendar & Standings**: **Jolpica-F1 API** (`https://api.jolpi.ca/ergast/f1/`). Never use deprecated `ergast.com`.
  - Off-season fallback: If the upcoming/current season has no standings or no upcoming race yet, automatically fall back to the latest completed season (`2026`) and clearly label the displayed season year. Format all session times to `Asia/Shanghai` (Beijing Time).
- **Telemetry & Replay**: **OpenF1 API** (`https://api.openf1.org/v1/`).
  - Respect free-tier rate limits (max 3 req/sec) with a throttled queue + local disk JSON cache (`cachesDirectory`) so reloaded sessions open instantly offline.
- **Built-in Diagnostics**:
  - Keep an in-memory `NetworkLogger` ring buffer (max 80 entries: URL, status, latency ms, payload bytes, decode error) accessible by triple-tapping the version label in `SeasonView`, with one-tap copy log and clear cache actions.

## 5. Mandatory Pre-Commit Static Audit (Critical Without Local Xcode)
Before finalizing ANY commit or PR, audit every added/modified `.swift` file line by line:
1. Check every `import` statement (`SwiftUI`, `Observation`, `Charts`, `AVFoundation`, `UIKit` where used).
2. Verify all struct/class initializers, exact parameter labels, `Codable` CodingKeys, and `Sendable` / `@MainActor` isolation.
3. Verify `SwiftUI` `ViewBuilder` branches return matching types and no iOS 18-only APIs leak in (target is strictly iOS 17.0+).
4. Confirm `project.yml` source paths and `Info.plist` configuration match the actual folder layout.
5. Update `PLAN.md` checkboxes accurately (leave CI Gate unchecked until the user confirms green build).
