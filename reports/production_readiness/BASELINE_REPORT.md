# ReplyX — Engineering & Performance Baseline Report

Date: 2026-12-22
Branch: `main`
Baseline Commit: `6e1f2ff` (`feat(tiles): consolidate all Quick Settings controls into unified ReplyX tile`)

---

## 1. Environment & Toolchain Inventory

- **Flutter / Dart**: Flutter `3.44.5` (`stable`), Dart `3.12.2`, DevTools `2.57.0`
- **Android Build**: `minSdk = 26`, `compileSdk`/`targetSdk` from Flutter toolchain, AGP `9.1.0`, Kotlin `2.4.0`, Gradle `9.3.1`, JDK 21 (`jdk-21.0.13.1+2`)
- **Dependencies (`app/pubspec.yaml`)**:
  - Runtime: `flutter` SDK, `cupertino_icons: ^1.0.8` (zero third-party runtime packages; zero Firebase SDKs)
  - Dev: `flutter_test`, `flutter_lints: ^6.0.0`
- **Android Native Dependencies (`app/android/app/build.gradle.kts`)**:
  - `libs/wanative.aar` (embedded Go/whatsmeow Linked Devices client)
  - `com.googlecode.libphonenumber:libphonenumber:9.0.45`
  - Test: `junit:junit:4.13.2`, `org.robolectric:robolectric:4.18.1`
- **Server (`server/package.json`)**: Node `>=20`, Fastify `4.28.1`, Baileys `6.7.24`, `better-sqlite3` `11.10.0` (not modified per WhatsApp scope preservation)
- **Hardware Attached**: None (`adb devices` -> empty list)

---

## 2. Architecture Summary

- **Presentation (`app/lib/`)**: Cupertino Flutter UI (`31` Dart files), `ReplyXBackend` interface (`MethodChannelReplyXBackend` over `arm.sri.cbe/native` vs `TutorialSandbox`), `AppController` (`ChangeNotifier`), `TutorialController` (`replyx/tutorial`).
- **Native Engine (`app/android/app/src/main/kotlin/arm/sri/cbe/`)**: `40` Kotlin files owning `autoreply.db` (SQLite v12 WAL), `PhoneStateReceiver`, `CallState`, `CallLogReader`, `AlarmScheduler`, `Dispatcher`, `SmsSender`, `SmsResultReceiver`, `WatchdogService` (`START_NOT_STICKY`), `AutomationState`, `ReplyXTileService`, `ReplyXWidgetProvider`, `ReplyXModeWidgetProvider`, `BackupCrypto`, `TokenVault`, `BridgeClient`, `LocalWhatsAppClient`, `WhatsAppAutomationService`.
- **Firebase Usage**: **None** — zero Firebase dependencies, `google-services.json`, or cloud telemetry endpoints exist in `app/` or `server/`.

---

## 3. Measured Baseline Metrics

| Metric | Baseline Measurement | Measurement Method / Limitation |
|---|---|---|
| `dart format` (`lib/`, `test/`) | **Failed** (`9` files unformatted out of `37`) | `dart format --output=none --set-exit-if-changed lib test` |
| `flutter analyze` | **0 issues** (`2.2s`) | Static analysis on `app/` |
| `flutter test --coverage` | **31 / 31 passed**, `4629 / 7436` lines (`62.25%` LCOV) | Flutter widget & unit test harness |
| Flutter benchmark (`performance_benchmark_test.dart`) | `startupMs=662`, `startupCalls={bootstrap: 1, takeInitialRoute: 1}`, `toggleCalls={setPause: 1}`, `logScrollMs=931`, `typingMs=90`, `describeCallsPlain=0`, `backdropFilters=1` | Widget test benchmark (host JVM/Flutter test runner) |
| Kotlin unit tests (`testDebugUnitTest`) | Executing / baseline `44` tests across `14` suites | Robolectric SDK 34 offline |
| Physical-device startup, CPU, RAM, battery, thermal | **Unavailable** (`adb devices`: 0 devices attached) | Requires physical Android device |
| Release APK / AAB sizes | Pending release build check (`build.bat` / `flutter build`) | Measured in Phase 2/11 |

---

## 4. Initial Audit Findings Summary

- **P0 (Critical)**: None identified in core missed-call/SMS/security paths at baseline.
- **P1 (High)**:
  - `PR-01`: `AutoModeReceiver.onReceive()` executes `AutoModes.sync(context)` (Calendar `ContentResolver.query` + SQLite read/write + `AlarmManager` + widget refreshes) synchronously on the BroadcastReceiver main thread without `goAsync()`, `AppExecutors.io`, or `UserManager.isUserUnlocked` direct-boot guard.
- **P2 (Medium)**:
  - `PR-02`: `DailySummaryReceiver.onReceive()` performs `AlarmScheduler.scheduleDailySummary`, SQLite `Stats.today`, and notification posting synchronously on the BroadcastReceiver main thread without `goAsync()` or `UserManager.isUserUnlocked` guard.
  - `PR-03`: `MissedCallAlarmReceiver.onReceive()` executes `Settings.isEffectivelyPaused` and `Db.logHealth` synchronously on the main thread before delegating to `WatchdogService`.
  - `PR-04`: `ReplyXWidgetProvider` and `ReplyXModeWidgetProvider` `onUpdate`/`refreshAll` lack `UserManager.isUserUnlocked` guard if triggered pre-unlock.
  - `PR-05`: `AutomationState.evaluate()` / `PhoneStateReceiver` / `Dispatcher` / `NativeApi` — verify exception handling, `LocalWhatsAppClient` `Log.w` usage vs `AppLog`, and `AppLifecycle` / `Stream` / `Controller` disposal across Flutter pages.
- **P3 (Low)**:
  - `PR-06`: `9` Dart files fail `dart format --output=none --set-exit-if-changed lib test`.
  - `PR-07`: Missing `reports/production_readiness/` audit artifacts and `SBOM.json`.
