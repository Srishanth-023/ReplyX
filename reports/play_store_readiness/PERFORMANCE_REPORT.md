# ReplyX — Performance & Resource Optimization Report

Date: 2026-12-23
Version: `1.0.1` (`versionCode: 2`)

## 1. Host-Measured Flutter Benchmark (`performance_benchmark_test.dart`)

Measured in the Flutter widget test harness on 2026-12-23 (`app/test/performance_benchmark_test.dart`):
- `startupMs=1263` (first run before warm cache: `1240` ms)
- `startupCalls={bootstrap: 1, takeInitialRoute: 1}` (single bootstrap pass, no redundant MethodChannel storms)
- `toggleCalls={setPause: 1}` (1-shot toggle update)
- `logScrollMs=1465`
- `typingMs=104`
- `describeCallsPlain=0`
- `backdropFilters=1`

> **Methodology note:** Host widget-test timings include Dart test harness overhead and are useful for regression comparisons (call counts, rebuild isolation, `BackdropFilter` count), **not** as substitutes for physical-device release-mode startup/FPS numbers.

## 2. Structural Optimizations Verified in Source
- **Event-driven background execution**: `WatchdogService` uses `START_NOT_STICKY` and stops when idle; no background polling loops.
- **BroadcastReceiver offloading**: `PhoneStateReceiver`, `AutoModeReceiver`, `DailySummaryReceiver`, and `MissedCallAlarmReceiver` offload SQLite/Calendar work off the main thread via `goAsync()` + `AppExecutors.io` with `UserManager.isUserUnlocked` guards.
- **Widget efficiency**: `ReplyXWidgetProvider` and `ReplyXModeWidgetProvider` mutate state natively without spawning a Flutter engine.
- **Rendering & graphics**: `GlassContainer` uses monochrome gradients/borders without `BackdropFilter` over scrollable lists (only 1 `BackdropFilter` remains in the widget benchmark).
- **Database**: SQLite WAL mode (`Db.VERSION=12`) with bounded health log (500 entries) and default 90-day history pruning.
- **Release shrinking**: R8 (`isMinifyEnabled=true`, `isShrinkResources=true`) + Dart `--obfuscate --split-debug-info`.

## 3. Unavailable Physical-Device Measurements
Because no Android device was connected (`adb devices` empty), the following metrics are **not measured** and must **not** be estimated:
- Cold/warm/hot startup time on device (`am start -W`)
- P50/P95/P99 UI & raster frame times (`dumpsys gfxinfo`)
- Peak RAM (`dumpsys meminfo`), CPU (`dumpsys cpuinfo`), battery drain (`batterystats`), and thermal headroom
- Missed-call detection-to-SMS dispatch latency on cellular hardware
