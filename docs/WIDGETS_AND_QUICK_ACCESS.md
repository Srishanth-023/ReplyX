# ReplyX — Widgets & Quick Access Modules

Single-source technical reference for ReplyX's home-screen widgets, Quick Settings tiles, launcher shortcut, notification quick action, surface synchronization, and in-app quick-access entry points.

---

## 1. Architecture & Component Map

All home-screen widgets and Quick Settings tiles are **event-driven** (`android:updatePeriodMillis="0"`, zero polling timers or background loops) and backed by native Kotlin/SQLite (`Db.kt` + `Settings.kt`), so they operate even when the Flutter UI process is not running.

| Surface | Type | Component / File | Primary Purpose |
|---|---|---|---|
| **ReplyX Status Widget** | `AppWidgetProvider` | [`ReplyXWidgetProvider.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/ReplyXWidgetProvider.kt) | Shows active/paused status, active mode, today's missed/sent counts, and 1-tap `Pause 1h` / `Resume` toggle |
| **ReplyX Mode Widget** | `AppWidgetProvider` | [`ReplyXModeWidgetProvider.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/ReplyXModeWidgetProvider.kt) | Displays current reply mode and cycles (`‹` / `›`), resets (`Off`), or opens `/modes` |
| **Widget Action Auth** | Security helper | [`WidgetAuth.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/WidgetAuth.kt) | Signs and verifies widget broadcast `PendingIntent`s using a per-install secret |
| **ReplyX Tile** | `TileService` | [`ReplyXTileService.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/ReplyXTileService.kt) | Quick Settings tile to pause/resume auto-reply (unlocks device if locked) |
| **ReplyX Mode Tile** | `TileService` | [`ReplyXModeTileService.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/ReplyXModeTileService.kt) | Quick Settings tile to cycle `Normal -> Mode 1 -> Mode 2 -> ... -> Normal` |
| **ReplyX Access. Tile** | `TileService` | [`AccessibilityTileService.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/AccessibilityTileService.kt) | Quick Settings tile to disable `WhatsAppAutomationService` in 1 tap (or open Accessibility settings) |
| **Mode Sync Hub** | Kotlin singleton | [`ModeSwitcher.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/ModeSwitcher.kt) | Lists/cycles modes and fans out refreshes to all tiles and widgets |
| **View Log Shortcut** | Static App Shortcut | [`shortcuts.xml`](../app/android/app/src/main/res/xml/shortcuts.xml) | Long-press app icon shortcut opening `MainActivity` at `/log` |
| **Notification Action** | `Notification.Action` | [`Notifications.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/Notifications.kt) | Ongoing dispatch notification action (`Pause 1h` / `Resume`) handled by `WatchdogService` |
| **In-App Quick Access** | Flutter UI | [`home_page.dart`](../app/lib/pages/home_page.dart), [`modes_page.dart`](../app/lib/pages/modes_page.dart), [`guide_page.dart`](../app/lib/pages/guide_page.dart) | Home `Customize` shortcuts, `Modes` switcher, and `requestPinModeWidget` launcher prompt |

---

## 2. Home-Screen App Widgets

### 2.1 `ReplyXWidgetProvider` (Status & 1-Hour Pause Widget)

- **Class**: `arm.sri.cbe.ReplyXWidgetProvider` ([`ReplyXWidgetProvider.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/ReplyXWidgetProvider.kt))
- **Manifest**: Registered in [`AndroidManifest.xml`](../app/android/app/src/main/AndroidManifest.xml) with `android:exported="true"`, `android:label="@string/app_name"` (`ReplyX`), and `android.appwidget.action.APPWIDGET_UPDATE`.
- **Metadata ([`replyx_widget_info.xml`](../app/android/app/src/main/res/xml/replyx_widget_info.xml))**:
  - `minWidth`: `180dp`, `minHeight`: `56dp` (`targetCellWidth="3"`, `targetCellHeight="1"`)
  - `resizeMode="horizontal"`, `updatePeriodMillis="0"`, `widgetCategory="home_screen"`
- **Layout ([`replyx_widget.xml`](../app/android/app/src/main/res/layout/replyx_widget.xml))**:
  - `widget_root`: Tapping opens `MainActivity` (`FLAG_ACTIVITY_NEW_TASK | FLAG_ACTIVITY_CLEAR_TOP`, `REQUEST_WIDGET_OPEN = 0x5200_0002`).
  - `widget_title`: Static `"ReplyX"`.
  - `widget_status`: `"Paused"`, `"Active · <mode.name>"`, or `"Active"`.
  - `widget_summary`: `"<missed> missed · <sent> sent today"` from `Stats.today(context)`.
  - `widget_toggle`: Button showing `"Resume"` when `Settings.isEffectivelyPaused(context)` is true, otherwise `"Pause 1h"`.
- **Toggle Action (`ACTION_WIDGET_TOGGLE = "arm.sri.cbe.WIDGET_TOGGLE"`, `REQUEST_WIDGET_TOGGLE = 0x5200_0001`)**:
  1. Verifies `WidgetAuth.isTrusted(context, intent)`; ignores untrusted broadcasts.
  2. If paused: sets `Settings.MASTER_ENABLED = "1"`, `Settings.PAUSE_UNTIL = "0"`, and runs `AlarmScheduler.rescheduleAll(context)`.
  3. If active: sets `Settings.PAUSE_UNTIL` to `now + 60 * 60 * 1000L` (1 hour) and runs `AlarmScheduler.cancelPendingDispatches(context)`.
  4. Refreshes `WatchdogService.requestTileRefresh(context)`, `ModeSwitcher.requestModeTileRefresh(context)`, `ReplyXModeWidgetProvider.refreshAll(context)`, and `ReplyXWidgetProvider.refreshAll(context)`.

### 2.2 `ReplyXModeWidgetProvider` (Mode Switcher Widget)

- **Class**: `arm.sri.cbe.ReplyXModeWidgetProvider` ([`ReplyXModeWidgetProvider.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/ReplyXModeWidgetProvider.kt))
- **Manifest**: Registered in [`AndroidManifest.xml`](../app/android/app/src/main/AndroidManifest.xml) with `android:exported="true"`, `android:label="ReplyX Mode"`, and `android.appwidget.action.APPWIDGET_UPDATE`.
- **Metadata ([`replyx_mode_widget_info.xml`](../app/android/app/src/main/res/xml/replyx_mode_widget_info.xml))**:
  - `minWidth`: `220dp`, `minHeight`: `56dp` (`targetCellWidth="4"`, `targetCellHeight="1"`)
  - `resizeMode="horizontal"`, `updatePeriodMillis="0"`, `widgetCategory="home_screen"`
- **Layout ([`replyx_mode_widget.xml`](../app/android/app/src/main/res/layout/replyx_mode_widget.xml))**:
  - `mode_widget_prev` (`‹`, `ACTION_MODE_PREV`, `0x5300_0002`): Calls `ModeSwitcher.cycle(context, step = -1)`.
  - `mode_widget_next` (`›`, `ACTION_MODE_NEXT`, `0x5300_0001`): Calls `ModeSwitcher.cycle(context, step = 1)`.
  - `mode_widget_info` (`mode_widget_name` + `mode_widget_subtitle`): Shows `active?.name ?: "Normal"` and subtitle (`"Create a mode in ReplyX"`, `"Active mode"`, or `"Default reply & schedules"`). Tapping opens `MainActivity` directly to `/modes` (`replyx://nav/modes`, `REQUEST_OPEN = 0x5300_0004`).
  - `mode_widget_reset`:
    - When a mode is active (`active != null`): labeled `"Off"` and dispatches `ACTION_MODE_RESET` (`0x5300_0003`) -> `ModeSwitcher.setActiveMode(context, 0L)`.
    - When in Normal state (`active == null`): labeled `"Mode"` and opens `/modes` in `MainActivity`.
- **In-App Widget Pinning (`requestPinModeWidget`)**:
  - Native handler in [`NativeApi.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/NativeApi.kt) calls `AppWidgetManager.isRequestPinAppWidgetSupported` and `requestPinAppWidget(ComponentName(context, ReplyXModeWidgetProvider::class.java), null, null)`.
  - Dart bridge: `ReplyXBackend.requestPinModeWidget()` / `Native.requestPinModeWidget()` in [`native.dart`](../app/lib/native.dart) (stubbed to `false` in [`tutorial_sandbox.dart`](../app/lib/features/tutorial/tutorial_sandbox.dart)).
  - UI entry points: [`ModesPage`](../app/lib/pages/modes_page.dart) and [`GuidePage`](../app/lib/pages/guide_page.dart) ("Add mode widget"), falling back to a manual home-screen instructions dialog if the launcher does not support pinned widgets.

### 2.3 Broadcast Authentication (`WidgetAuth`)

Because `AppWidgetProvider` receivers must declare `android:exported="true"` so launchers can trigger `APPWIDGET_UPDATE`, any third-party app could otherwise craft broadcast intents targeting widget action strings. [`WidgetAuth.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/WidgetAuth.kt) prevents forged toggles:

- Lazily generates a 24-byte `SecureRandom` token encoded with `Base64.getUrlEncoder().withoutPadding()` and stores it in `MODE_PRIVATE` `SharedPreferences` (`"widget_auth"`, key `"secret"`).
- `WidgetAuth.sign(context, intent)` attaches the token under extra `"arm.sri.cbe.WIDGET_AUTH"`.
- Both `ReplyXWidgetProvider` and `ReplyXModeWidgetProvider` call `WidgetAuth.isTrusted(context, intent)` before processing any toggle or mode-change broadcast.

---

## 3. Quick Settings Tiles (`TileService`)

All three Quick Settings tiles require `android.permission.BIND_QUICK_SETTINGS_TILE` and declare `android.service.quicksettings.action.QS_TILE` in [`AndroidManifest.xml`](../app/android/app/src/main/AndroidManifest.xml).

| Tile Class | Label | Subtitle (API 29+) | Click Behavior | Lockscreen Handling |
|---|---|---|---|---|
| [`ReplyXTileService`](../app/android/app/src/main/kotlin/arm/sri/cbe/ReplyXTileService.kt) | `ReplyX` (`@string/app_name`) | `Paused` / `<mode.name>` / `Active` | Toggles `MASTER_ENABLED` (`"1"`/`"0"`), clears `PAUSE_UNTIL`, calls `AlarmScheduler.rescheduleAll` or `AlarmScheduler.cancelPendingWork` + `WatchdogService.stop`, and refreshes mode tile & widgets | `if (isLocked) unlockAndRun { toggle() }` (credential-encrypted DB protection) |
| [`ReplyXModeTileService`](../app/android/app/src/main/kotlin/arm/sri/cbe/ReplyXModeTileService.kt) | `<active.name>` or `ReplyX Mode` | `Active` / `Normal (tap)` / `No modes yet` | Calls `ModeSwitcher.cycle(this, step = 1)` and re-syncs tile state | `if (isLocked) unlockAndRun { cycle() }` |
| [`AccessibilityTileService`](../app/android/app/src/main/kotlin/arm/sri/cbe/AccessibilityTileService.kt) | `ReplyX Access.` (`@string/qs_accessibility_tile`) | `On (tap to turn off)` / `Off (Pay safe)` | If enabled, calls `WhatsAppAutomationService.disableAccessibility(this)` (`disableSelf()`); falls back to Accessibility Settings if needed. If off, opens Accessibility Settings | Opens Android Accessibility settings via `startActivityAndCollapse(...)` when user interaction is required |

---

## 4. Launcher App Shortcut, Deep Links & Notification Quick Actions

### 4.1 Static App Launcher Shortcut ([`shortcuts.xml`](../app/android/app/src/main/res/xml/shortcuts.xml))

- Referenced on `.MainActivity` via `<meta-data android:name="android.app.shortcuts" android:resource="@xml/shortcuts"/>`.
- Defines one static shortcut (`shortcutId="view_log"`, label `@string/shortcut_log` = `"View Log"`, icon `@drawable/ic_stat_autoreply`), launching `MainActivity` with `extra name="route" value="/log"`.

### 4.2 Allowed Deep-Link Routes ([`MainActivity.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/MainActivity.kt) & [`main.dart`](../app/lib/main.dart))

`MainActivity.sanitizeRoute` validates incoming routes before forwarding them to Flutter (`takeInitialRoute` / `navigate`):
- `/log` -> switches to **Log** tab.
- `/log?callbacks=1` -> switches to **Log** tab.
- `/log?day=<digits>` -> switches to **Log** tab filtered to that day.
- `/log/outbox/<digits>` -> switches to **Log** tab and pushes `DetailPage` via `Native.entryForOutbox(outboxId)`.
- `/modes` -> switches to **Home** tab and pushes `ModesPage` (used by `ReplyXModeWidgetProvider`).
- `/guide` -> switches to **Home** tab and pushes `GuidePage`.

### 4.3 Ongoing Notification Quick Action ([`Notifications.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/Notifications.kt) & [`WatchdogService.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/WatchdogService.kt))

- When `WatchdogService` displays the active-dispatch ongoing notification (`ID_WATCHDOG`), `Notifications.watchdog` attaches an action button (`"Resume"` if paused, `"Pause 1h"` if active) targeting `WatchdogService.ACTION_TOGGLE_PAUSE` (`"arm.sri.cbe.TOGGLE_PAUSE"`).
- Handling `ACTION_TOGGLE_PAUSE` updates `MASTER_ENABLED`/`PAUSE_UNTIL`, cancels pending dispatches when pausing, refreshes notification text, and calls `requestTileRefresh`, `ModeSwitcher.requestModeTileRefresh`, `ReplyXWidgetProvider.refreshAll`, and `ReplyXModeWidgetProvider.refreshAll` before stopping cleanly (`stopIfIdle`).

---

## 5. Cross-Surface Synchronization (`ModeSwitcher` & Refresh Triggers)

[`ModeSwitcher.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/ModeSwitcher.kt) is the shared coordinator for mode state:
- `listModes(context)`: Queries `modes` sorted by `name COLLATE NOCASE ASC, id ASC`.
- `activeMode(context)`: Resolves `Settings.ACTIVE_MODE_ID`.
- `cycle(context, step)`: Walks `[null (Normal)] + listModes(context)` with wrap-around for forward (`+1`) and backward (`-1`) stepping.
- `setActiveMode(context, modeId)`: Persists `Settings.ACTIVE_MODE_ID` and calls `notifyAllSurfaces(context)`, which runs:
  1. `WatchdogService.ensureRunning(context)` *(no-op while idle unless `MASTER_ENABLED` is off, preserving event-driven battery residency)*
  2. `WatchdogService.requestTileRefresh(context)` (`ReplyXTileService`)
  3. `ModeSwitcher.requestModeTileRefresh(context)` (`ReplyXModeTileService`)
  4. `ReplyXWidgetProvider.refreshAll(context)`
  5. `ReplyXModeWidgetProvider.refreshAll(context)`

Other callers triggering widget/tile sync:
- [`BootReceiver.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/BootReceiver.kt): On boot/unlock/package-replace (via `goAsync()` + `AppExecutors.io`), runs `AutoModes.sync` and refreshes both widgets.
- [`AutoModes.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/AutoModes.kt): Calls `ModeSwitcher.setActiveMode` when calendar events or car Bluetooth state changes.
- [`NativeApi.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/NativeApi.kt): Refreshes tiles and widgets on `setPause`, `applySetting` (`MASTER_ENABLED`, `PAUSE_UNTIL`, auto-mode keys), `saveMode`, `deleteMode`, `setActiveMode`, `completeSetup`, and `importConfig`.
- [`WhatsAppAutomationService.kt`](../app/android/app/src/main/kotlin/arm/sri/cbe/WhatsAppAutomationService.kt): Calls `AccessibilityTileService.requestRefresh` on service connect, destroy, interrupt, and `disableAccessibility`.

---

## 6. In-App Quick Access Surfaces

- **Home — `Overview` & `Customize` ([`home_page.dart`](../app/lib/pages/home_page.dart))**:
  - Top-right `?` navigation action -> opens `GuidePage`.
  - `Overview` section: master `Auto-reply` switch, `Pause temporarily` / `Resume now` sheet, and `Today's activity` shortcut to the Log tab.
  - `Customize` (`_shortcuts`) section: direct rows for **Modes**, **Schedules** (showing live schedule window if active), **Favorites**, **Stats**, and **More settings**.
- **Guide & Help ([`guide_page.dart`](../app/lib/pages/guide_page.dart))**:
  - `Shortcuts` section with **Add mode widget** (`Native.requestPinModeWidget()`) and **Check permissions** (`SetupPage(reviewMode: true)`).
- **Modes ([`modes_page.dart`](../app/lib/pages/modes_page.dart))**:
  - Displays active mode selection, `AutoModesPage` entry, and a home-screen widget pinning control (`_pinModeWidget`).

---

## 7. Automated Tests Covering These Modules

- [`ModeSwitcherTest.kt`](../app/android/app/src/test/kotlin/arm/sri/cbe/ModeSwitcherTest.kt): Robolectric test verifying alphabetical mode ordering and wrap-around back to `null` (Normal) in `ModeSwitcher.cycle`.
- [`AutoModesTest.kt`](../app/android/app/src/test/kotlin/arm/sri/cbe/AutoModesTest.kt): Robolectric tests verifying automatic mode activation/reversion via `ModeSwitcher`.

