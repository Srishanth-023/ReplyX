# ReplyX — RAM & Memory Optimization Report

Date: 2026-12-23

## 1. Memory Leak & Allocation Fixes Implemented
1. **`WatchdogService.kt` (`app/android/app/src/main/kotlin/arm/sri/cbe/WatchdogService.kt`)**:
   - Wrapped existing `autoCutScheduler?.shutdownNow(); autoCutScheduler = null` in `synchronized(this)` inside `onDestroy()` to match `scheduler()`.
   - Cleared `lastStatusLine` when stopping idle foreground notification.
2. **`WhatsAppLinkPage` (`app/lib/pages/whatsapp_link_page.dart`)**:
   - Properly unregisters `WidgetsBindingObserver`, cancels and nulls `_poll` on backgrounding and `dispose()`.
3. **`WhatsAppAutomationService.findByDescription`**:
   - Avoids allocating lowercase temporary strings for every accessibility node with empty or disabled state.
4. **`RuleEngine.listVeto`**:
   - Avoids loading entire `number_list` table rows into JVM memory on non-exact matches.
5. **Font asset memory footprint**:
   - Subsetting `Inter_18pt-*.ttf` cuts `1.08 MB` from memory-mapped font tables loaded by Flutter's Skia/Impeller text engine.

## 2. Lifecycle Audit Summary
- All `TextEditingController`s, `AnimationController`s, and `Timer`s inspected across `app/lib/`; `MainActivity.onDestroy()` cleanly tears down `AutomationState.removeListener`, `mainHandler.removeCallbacksAndMessages(null)`, `tutorialChannel`, `channel`, and `api.shutdown()`.
- `Db.kt` caps SQLite page cache at `4 MiB` (`PRAGMA cache_size = -4000`).
- Live `dumpsys meminfo` / DevTools heap snapshots require a connected Android device (unavailable in this environment).
