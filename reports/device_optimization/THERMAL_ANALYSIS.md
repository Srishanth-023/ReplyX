# ReplyX — Thermal & Sustained Performance Analysis

Date: 2026-12-23

## 1. Structural Thermal Safeguards Verified & Improved
- **Zero continuous background polling**: Event-driven `WatchdogService` (`START_NOT_STICKY`) stops itself immediately when idle (`stopForeground` + `stopSelfResult`).
- **Clean daemon thread teardown**: `WatchdogService.onDestroy()` shuts down `autoCutScheduler` (`shutdownNow()`) inside `synchronized(this)`, preventing lingering threads after auto-cut calls.
- **Lifecycle-aware UI polling**: `WhatsAppLinkPage` cancels its 2-second pairing poll timer whenever backgrounded.
- **Bounded retries & wake locks**: All partial wake locks use finite timeouts (`SMS_WAKELOCK_MS`, `LONG_WAKELOCK_MS`, `delayMs + 5_000L`) and release in `finally` blocks.
- **Minimal Accessibility CPU**: `WhatsAppAutomationService` returns immediately when no send request is pending, scopes events strictly to `com.whatsapp,com.whatsapp.w4b`, and eliminates per-node `.lowercase()` string allocations.
- **Non-waking calendar mode timer**: `AutoModes.schedule` uses `AlarmManager.RTC` (non-waking) `setInexactRepeating` (5 min) and cancels when disabled.

## 2. Physical Thermal Testing Limitation
Sustained thermal telemetry (battery temperature, CPU frequency scaling, 1h–72h stress runs) requires a physical Android device and could **not** be executed (`adb devices` empty).
