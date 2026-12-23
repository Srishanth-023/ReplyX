# ReplyX — Android Background Execution & Widget Performance Report

Date: 2026-12-23

## 1. Background Execution Architecture Verified
- **Direct-boot safe receivers**: `BootReceiver`, `AutoModeReceiver`, `DailySummaryReceiver`, `MissedCallAlarmReceiver`, `ReplyXWidgetProvider`, and `ReplyXModeWidgetProvider` guard SQLite access with `UserManager.isUserUnlocked`.
- **Off-main-thread execution**: `PhoneStateReceiver`, `AutoModeReceiver`, `DailySummaryReceiver`, `MissedCallAlarmReceiver`, and `TimeChangeReceiver` use `goAsync()` + `AppExecutors.io` to avoid ANRs and main-thread stalls.
- **Event-driven foreground service**: `WatchdogService` (`foregroundServiceType="specialUse"`, `START_NOT_STICKY`) spins up only for active dispatch/retry/auto-cut jobs and shuts down cleanly (including `autoCutScheduler.shutdownNow()` in `onDestroy()`).
- **Bounded retries**: No infinite retry loops or periodic keep-alive jobs.

## 2. Home Screen Widget & Quick Access Performance
- **Zero Flutter engine overhead**: `ReplyXWidgetProvider` (compact/medium/expanded) and `ReplyXModeWidgetProvider` handle toggle and mode actions via signed `WidgetAuth` native broadcasts and `AutomationState`.
- **Single unified Quick Settings tile**: `ReplyXTileService` handles enable/disable, pause/resume, mode switching, and 1-tap Accessibility `disableSelf()` natively without polling.
- **Event-driven synchronization**: `AutomationState.notifyAllSurfaces` pushes updates only when state actually changes.
- **Accessibility Service scope**: `WhatsAppAutomationService` listens strictly to `com.whatsapp,com.whatsapp.w4b` and returns immediately when no send request is pending.
