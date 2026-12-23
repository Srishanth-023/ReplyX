# ReplyX — Application Startup Performance Report

Date: 2026-12-23

## 1. Optimization Implemented
- **`MainActivity.onCreate` (`app/android/app/src/main/kotlin/arm/sri/cbe/MainActivity.kt`)**:
  - Guarded `AlarmScheduler.rescheduleAll(appContext)` behind `if (savedInstanceState == null)` so Activity recreation (configuration changes / memory pressure restores) no longer executes redundant SQLite queries and `AlarmManager` cancellations/re-registrations.
  - Removed empty `override fun onPause()`.

## 2. Verified Startup Architecture
- Native startup work (`CallState.syncFromTelephony`, `Notifications.ensureChannels`, `AlarmScheduler.rescheduleAll`, `AutoModes.sync`) already runs asynchronously on `AppExecutors.io` (never blocking UI thread or Flutter first frame).
- Zero Firebase initialization overhead on startup.
- Single initial MethodChannel bootstrap (`startupCalls={bootstrap: 1, takeInitialRoute: 1}` verified by `performance_benchmark_test.dart`).
- On-demand `WatchdogService` avoids starting a foreground service merely to render UI.

## 3. Device Startup Metrics Limitation
Live `am start -W` cold/warm/hot startup times could not be measured (`adb devices` empty).
