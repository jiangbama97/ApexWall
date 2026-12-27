# ApexWall Development Plan

## Phase 1: Skeleton & Season Standby Hub
- [x] Create `.gitignore` and `project.yml` (XcodeGen, iOS 17.0+, Swift 5.9, zero SPM)
- [x] Build `DesignSystem.swift` (OLED tokens, 2026/2027 constructor colors, TyreBadgeView, PitCardModifier, PitHaptics)
- [x] Build `APIClient.swift` + `NetworkLogger.swift` (disk cache, throttling, debug log buffer)
- [x] Build `JolpicaService.swift` (calendar in Asia/Shanghai, driver & constructor standings, off-season fallback)
- [x] Build `RootTabView.swift` (4 tabs) + complete `SeasonView` (next race hero card, numericText countdown, timetable, standings, triple-tap DebugConsoleView)
- [x] **Gate 1 (User CI)**: Green `.ipa` build verified on iPhone (CI Verified — 441 KB artifact)

## Phase 2: OpenF1 Replay Engine, Timing Tower, Track Map & Pit Window Ring
- [x] Build `OpenF1Service.swift` (2026 GP picker, throttled queue + disk cache + loading progress)
- [x] Build `RaceSessionEngine.swift` & `TrackInterpolator.swift` (play/pause, 1x/2x/5x/10x, scrubber, 3.7Hz -> 120fps interpolation)
- [x] Build `PitWallView` (status capsule, switchable Track Map <-> 360° Pit Window Radar, high-density Timing Tower with Gap/Int toggle & driver focus)
- [ ] **Gate 2 (User CI)**: Green `.ipa` build verified on iPhone

## Phase 3: Telemetry Lab, Race Control & Radio, Landscape Cockpit
- [ ] Build `TelemetryView` (dual-driver lap selector, pinned mini-track, aligned Swift Charts for Speed/Throttle-Brake/Gear/Delta-T with haptic scrubbing)
- [ ] Build `RaceControlView` (weather strip + FIA messages + AVPlayer Team Radio cards with waveform)
- [ ] Landscape Cockpit layout for `PitWallView` + minimalist dark AppIcon asset
- [ ] **Gate 3 (User CI)**: Tag `v0.3.0` green `.ipa` release
