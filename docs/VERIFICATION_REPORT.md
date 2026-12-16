# ReplyX — Independent Engineering Verification, Optimization & Readiness Report

Date: 2026-12-16
Branch: `main`
Scope: Full non-WhatsApp Android/Kotlin engine, Flutter UI, SQLite database, build/release pipeline, CI, and documentation (strict WhatsApp exclusion verified via SHA-256).

---

## A. Final Executive Summary

- **Initial Verification Condition**: While the prior remediation pass had implemented several architectural improvements, independent verification uncovered multiple active correctness, concurrency, security, and testing gaps:
  1. Custom `PhoneNumbers` lookup tables failed Italy (`+39 02...`) trunk preservation and mismatched legacy un-prefixed local numbers; NANP/regional validation relied on heuristic length bounds rather than standards numbering plans.
  2. `SafetyLimits` and `RuleEngine.dedupeVeto` omitted `STATUS_PARTIALLY_DELIVERED`, and `SafetyLimits` lacked a short-window SMS burst guard.
  3. `PhoneStateReceiver` could attribute a delayed prior missed call to a subsequent withheld caller (`60s` window without caller verification) and ran DB/CallLog I/O synchronously on the BroadcastReceiver thread.
  4. `SmsResultReceiver` could automatically re-transmit an entire multipart SMS even after prefix parts had already been sent/delivered, and ran DB/alarm work synchronously on the receiver thread.
  5. `AlarmScheduler.rescheduleAll` dropped per-rule delays (`dispatch_due_at`) on reboot/time-change, failed to re-arm surviving `outbox` retries, and used collision-prone 32-bit `String.hashCode()` `PendingIntent` codes.
  6. Portable configuration backups (`exportConfig`) were plaintext unencrypted JSON, and `MainActivity` did not validate `EXTRA_ROUTE` extras.
  7. Gradle `isReturnDefaultValues = true` masked unmocked framework calls, authentic v1->v5 SQLite upgrades had zero test execution, `EXPLAIN QUERY PLAN` / 10k row queries were unmeasured, and no physical device install/runtime telemetry had been recorded.
- **Verified Improvements & Final Condition**: All identified in-scope defects were remediated, Google `libphonenumber:9.0.45` was integrated (`+253 KB` on ARM64 APK), **AES-256-GCM + PBKDF2-HMAC-SHA256** (`210,000` iterations) encrypted portable backups were added, SQLite was upgraded to **v5** with keyset pagination and full index coverage, test suites expanded to **27 Kotlin/Robolectric tests** and **10 Flutter widget/layout tests** (with real JaCoCo and LCOV coverage), and the R8-minified APK installed and launched cleanly on a physical **`vivo V2403` (Android 16, SDK 36, `arm64-v8a`)**.
- **Release Classification**: **Ready for Closed Beta** (Dev-signed release candidate verified on real hardware; production release remains externally blocked on supplying `app/android/key.properties` and running authorized carrier SMS & 72h endurance testing).

---

## B. Complete Issue Resolution Matrix

| Issue ID | Component | Severity | Previous Status | Verified Finding | Root Cause | Implemented Fix | Test Evidence | Final Status |
|---|---|---|---|---|---|---|---|---|
| VER-01 | `PhoneNumbers.kt` | Critical | Claimed fixed (custom tables) | Stripped leading `0` on Italian landlines (`+39 02...`), heuristic length matching, un-prefixed local comparison failed in `sameNumber` | Custom regex/table parser instead of standards numbering metadata | Replaced with `com.googlecode.libphonenumber:libphonenumber:9.0.45` + `ShortNumberInfo`, Italy `0` preservation, `00`/IDD fallback, strict `sameNumber` | `PhoneNumbersTest` (`4/4` pass) | Resolved and verified |
| VER-02 | `SafetyLimits.kt`, `RuleEngine.kt` | High | Claimed complete | `STATUS_PARTIALLY_DELIVERED` omitted from cap and dedupe SQL predicates; no burst guard | Incomplete status list in SQL `IN (...)` | Added `STATUS_PARTIALLY_DELIVERED` & `STATUS_DISPATCHING`, added 5-minute SMS burst limit (`MAX_BURST_5M = 15`), canonical `cc` matching in `RuleEngine` | `CallAndDispatchSuiteTest` (`SafetyLimits` pass), `RuleEngineLogicTest` (`3/3` pass) | Resolved and verified |
| VER-03 | `PhoneStateReceiver.kt`, `CallLogReader.kt` | High | Claimed fixed | 60s unconstrained `latestMissedEntry` could hijack prior caller on withheld call; blank `iccId` matched SIM 1; receiver blocked on main thread | Unanchored `since`, `contains(iccId ?: "")`, synchronous `onReceive` DB/CallLog I/O | Anchored `[ringStartedAt - 2s]`, matched `expectedNumber`, checked `NUMBER_PRESENTATION`, guarded `!iccId.isNullOrBlank()`, moved work into `goAsync()` | `EngineIntegrationTest` (`PhoneStateReceiver`, `CallLogReader` pass) | Implemented but hardware verification pending |
| VER-04 | `SmsResultReceiver.kt`, `Dispatcher.kt`, `SmsSender.kt` | Critical | Claimed fixed | Multipart auto-retry re-sent all parts after partial prefix transmission; `Dispatcher.retry` lacked atomic status claim | Missing `sentCount == 0 && deliveredCount == 0` guard; non-atomic `retry` update | Blocked auto-retry whenever `sentCount > 0 || deliveredCount > 0`; atomic `failed/pending -> dispatching` claim; `goAsync()` worker; failed sync `SmsManager` throw persists `FAILED` | `CallAndDispatchSuiteTest` (multipart & retry tests pass) | Resolved and verified |
| VER-05 | `AlarmScheduler.kt`, `Notifications.kt`, `Db.kt` | High | Claimed fixed | Per-rule `delaySeconds` lost on reboot; pending `outbox` retries dropped on reboot; `.hashCode()` 32-bit `PendingIntent` collision risk | Recomputed delay from global default only; string `.hashCode()` request codes | Added `dispatch_due_at` column (SQLite v5), re-armed surviving `outbox` retries in `rescheduleAll`, switched to bit-partitioned namespaces (`0x1000..0x5100`) | `CallAndDispatchSuiteTest` (request codes + recovery pass) | Resolved and verified |
| VER-06 | `NativeApi.kt`, `BackupCrypto.kt`, `settings_page.dart` | High | Unencrypted JSON known limitation | Portable configuration backups exported plaintext JSON (`numbers`, `rules`, `settings`) | No backup cryptography layer existed | Built `BackupCrypto` (PBKDF2-HMAC-SHA256 `210,000` iters + AES-256-GCM + AAD), passphrase dialog UX, strict 2 MiB & schema validation, explicit opt-in for legacy v1 JSON | `BackupCryptoTest` (`3/3` pass), `CallAndDispatchSuiteTest` (backup pass), `flutter test` (`SettingsPage` pass) | Resolved and verified |
| VER-07 | `MainActivity.kt`, `BootReceiver.kt`, `TimeChangeReceiver.kt` | Medium | Partial | `EXTRA_ROUTE` trusted unvalidated strings; receivers lacked explicit `intent.action` allowlist | Missing input sanitization | Added `MainActivity.sanitizeRoute` allowlist and action allowlists in `BootReceiver`/`TimeChangeReceiver` | `CallAndDispatchSuiteTest`, `EngineIntegrationTest` pass | Resolved and verified |
| VER-08 | `Db.kt`, `NativeApi.kt`, `log_page.dart` | Medium | Claimed `O(1)` prune | `logHealth` used `OFFSET 500` (bounded index scan, not $O(1)$); `dedupeVeto` lacked covering recipient/status/sent index; `LogPage` used `OFFSET` | Inaccurate complexity doc; missing composite index; `OFFSET` tail pagination | Updated doc accurately; added `idx_outbox_dedupe` & `idx_missed_cb_time` (v5); switched `LogPage` more-loading to keyset cursor pagination | `DbMigrationAndPlanTest` (`2/2` pass, `EXPLAIN QUERY PLAN` & 10k rows pass) | Resolved and verified |
| VER-09 | `Db.kt`, `home_page.dart` | Medium | Partial | Upgraded v1->v3 users kept inherited `default_country_code = "90"` without notice | v1 seeded `"90"` directly into `settings` | Added `legacyCountryWarning` flag when `default_country_code == "90"` on non-TR SIM/device + non-destructive Home banner | Verified on v1->v5 migration + `vivo V2403` (`in` SIM) | Resolved and verified |
| VER-10 | `ReplyXWidgetProvider.kt` | Low | Missing | No home-screen widget (Phase 10.5) | Not implemented | Added battery-free (`updatePeriodMillis=0`) home-screen widget with 1-tap toggle synced with `WatchdogService` & Quick Settings tile | Compiled + manifest/ProGuard verified (live launcher widget add pending QA) | Implemented but hardware verification pending |

---

## C. Complete Optimization Report

| Component | Previous Implementation | New Implementation | Technical Justification | Complexity Improvement | Measured Improvement | Verification Status |
|---|---|---|---|---|---|---|
| `LogPage` / `NativeApi.getLog` | SQL `LIMIT ? OFFSET ?` | Keyset cursor pagination (`(occurred_at < ? OR (occurred_at = ? AND id < ?))`) | Avoids skipping/scanning $O(N)$ rows on deep history pages | $O(\text{offset} + \text{limit}) \rightarrow O(\log N + \text{limit})$ | `< 250 ms` asserted; **observed pass on 10,000-row Robolectric SQLite fixture** (`idx_missed_time`) | Verified (`DbMigrationAndPlanTest`) |
| `Db.dedupeVeto` | Indexed only `(to_e164, scheduled_at)` or `(status, sent_at)` | Added composite `idx_outbox_dedupe(to_e164, status, sent_at DESC)` | Eliminates cross-recipient index scan during repeat-reply checks | $O(\text{total recent sent}) \rightarrow O(\log N)$ per recipient | Verified index path via `EXPLAIN QUERY PLAN` | Verified (`DbMigrationAndPlanTest`) |
| `PendingCallbacks` count | Filtered unindexed `(callback_done, occurred_at)` | Added `idx_missed_cb_time(callback_done, occurred_at DESC)` | Avoids full `missed_calls` table scan on dashboard load | $O(N) \rightarrow O(\log N + K)$ | `SEARCH TABLE missed_calls USING INDEX idx_missed_cb_time` | Verified (`DbMigrationAndPlanTest`) |
| `PhoneNumbers.kt` | Custom 80-country table | Google `libphonenumber:9.0.45` with lazy `PhoneNumberUtil` + `ShortNumberInfo` | Eliminates regional parsing defects & trunk bugs with modest size trade-off | Exact ITU rules vs ad-hoc heuristics | `+253 KB` on ARM64 APK (`16.74 MB -> 16.99 MB`, `16.2 MB` — still under `20 MB` target) | Verified (`build.bat` & `PhoneNumbersTest`) |
| `PhoneStateReceiver` & `SmsResultReceiver` | Synchronous receiver main thread DB/CallLog ops | `goAsync()` + single-thread background executor | Eliminates 10s broadcast ANR risk under DB contention | Unblocks main thread; sequential I/O ordering | Structural fix; verified in Robolectric tests | Verified |
| `RuleEngine.loadOrderedRules` *(retained)* | Single query for `rule_messages` + single `rules` query | Retained existing implementation | Already eliminates N+1 rule message queries | $O(R)$ retained | Unchanged efficient path | Code verified |
| `WatchdogService` *(retained)* | Intent-driven foreground service, no polling loops | Retained existing core + synced widget refreshes | Minimal wakeups & bounded wake-locks (`2m` max, `finally` release) | Event-driven retained | Running cleanly on `vivo V2403` (`PSS 138.1 MB` total app) | Runtime verified |

---

## D. Phone Number Safety Report

- **Parser Comparison**: Replaced custom ITU heuristics with Google `libphonenumber:9.0.45` (`PhoneNumberUtil` + `ShortNumberInfo`). Resolving `PhoneNumbersTest` against `libphonenumber` caught two concrete real-world behaviors that the custom parser mishandled: (1) Italy (`+39`) landline numbers keep leading `0` in E.164 (`+39 02 1234 5678`), and (2) unassignable drama numbers (`+44 7700 900123`, `+1 555 010 1234`) are correctly flagged invalid.
- **Safety Gates Executed Before Dispatch**:
  1. Null/blank/`WITHHELD_SENTINELS` -> `WITHHELD`
  2. Alphabetic sender IDs (`VM-HDFCBK`, `+1-800-FLOWERS`) -> `INVALID`
  3. Emergency numbers (static table + `ShortNumberInfo.isEmergencyNumber` + Android `TelephonyManager`/`PhoneNumberUtils`) -> `EMERGENCY`
  4. Short codes (`<= 6` digits without international prefix) -> `SHORT_CODE`
  5. `PhoneNumberType` classification (`PREMIUM_RATE`, `TOLL_FREE`, `SHARED_COST`, `UAN`, `VOICEMAIL`, `PAGER`, `800/808/870/881-883`) -> `PREMIUM_OR_SERVICE`
  6. Device own SIM numbers (`SubscriptionManager.getPhoneNumber`/`number`) -> blocked by `PhoneStateReceiver` & `SafetyLimits`
- **Canonical Identity & Legacy Migration**: `sameNumber(a, b, defaultCountryCode)` prevents cross-country suffix collisions (`+1` vs `+44`, `+91` vs `+90`) while canonically resolving legacy local numbers via the user's region. Devices inheriting legacy `default_country_code = "90"` from v1 while using a non-Turkish SIM (observed on live Indian device `vivo V2403`, `gsm.sim.operator.iso-country=in`) see a 1-tap switch banner on `HomePage`.
- **Platform Limitations**: Premium-rate classification relies on `libphonenumber` metadata ranges and cannot guarantee carrier billing-tier certainty for newly allocated specialty prefixes; some carrier SIMs restrict reading own MSISDN (`getPhoneNumber` returns empty).

---

## E. Android Runtime Verification Report

- **Physical Device Verified**: `vivo V2403` (`adb` serial `10BEAY0E8X00393`), **Android 16 (SDK 36)**, `arm64-v8a`, SIM operator ISO `in` (India).
- **Installation & Upgrade**: `build.bat` streamed `adb install -r` of `ReplyX.apk` (`16,990,310` bytes, R8-minified, `versionCode=2003`, `versionName=1.0.2`, `targetSdk=36`, `minSdk=26`) with `Success` and preserved existing user data & runtime permissions (`POST_NOTIFICATIONS`, `READ_CALL_LOG`, `READ_PHONE_STATE`, `SEND_SMS`, `READ_CONTACTS`).
- **Observed Android 16 Platform Findings**:
  - `SCHEDULE_EXACT_ALARM` (`appops get`) reported `Default mode: default` (Android 14+ requires explicit user grant in Alarms & reminders); `AlarmScheduler` gracefully uses `setAndAllowWhileIdle` without crashing.
  - Battery Doze exemption (`dumpsys deviceidle whitelist`) present (`user,cc.ubermensch.ctm,10364`).
  - `WatchdogService` running healthy foreground notification (`isForeground=true`, `types=0x40000000`, `actions=1`).
  - Zero crashes or exceptions in `logcat *:E` after launch.
- **Unverified Live Carrier Paths**: Outbound carrier SMS, dual-SIM live call switching, eSIM call log `PHONE_ACCOUNT_ID` resolution, and Doze multi-hour background standby were **not exercised** to avoid unauthorized carrier SMS or altering the user's phone state.

---

## F. Database Integrity Report

- **Schema Version**: Upgraded to **Version 5** (`autoreply.db`, WAL + FK constraints enabled via `onConfigure`).
  - Additions in v4->v5: `missed_calls.dispatch_due_at`, `idx_missed_cb_time`, `idx_outbox_dedupe`, partial `idx_outbox_retry`.
- **Migration Verification (`DbMigrationAndPlanTest`)**: Constructed an authentic **v1** SQLite DB from historical commit `61003a7` containing rules, `rule_messages`, `missed_calls`, `outbox` rows (`channel="whatsapp"` & `channel="both"`), legacy `default_country_code="90"`, and `number_list` rows. Upgraded in Robolectric to **v5** with zero data loss and `PRAGMA foreign_keys=1`.
- **Query Plans (`EXPLAIN QUERY PLAN` on 10,000 rows)**:
  - Keyset log query uses index (`idx_missed_time`), completing in `< 250 ms`.
  - Deduplication check uses index (`idx_outbox_dedupe` / `idx_outbox_status_sent`).
  - Pending callback count uses covering/indexed lookup (`idx_missed_cb_time`).
- **Backup Integrity**: `NativeApi` validates encrypted envelopes via AES-GCM tag & AAD (`BackupCryptoTest`), caps import JSON size at 2 MiB, filters allowed setting keys, rejects invalid channels/filters/ranges, and executes replacement inside a single SQLite transaction.

---

## G. Security and Privacy Report

- **Threat Priorities**: Unauthorized SMS dispatch via exported components, wrong-recipient dispatch, malicious rule/config injection, and exposure of phone numbers/message bodies in backups or logs.
- **Implemented Protections**:
  - **Portable Backups**: AES-256-GCM + PBKDF2-HMAC-SHA256 (`210,000` iters, 16B `SecureRandom` salt, 12B IV, header-bound AAD, zeroed char/key arrays). Stripped `bridge_token`, `bridge_device_id`, `bridge_session_id`. Legacy plaintext imports blocked unless user confirms `UNENCRYPTED_LEGACY_BACKUP`.
  - **Device Backups**: `allowBackup="false"`, `fullBackupContent="false"`, `dataExtractionRules` excluding DB and prefs.
  - **Component & Intent Safety**: `UsesCleartextTraffic="false"`; all `PendingIntent`s `FLAG_IMMUTABLE` with `replyx://` URIs; `MainActivity.sanitizeRoute` regex allowlist; action allowlists in `BootReceiver`/`TimeChangeReceiver`; internal `WatchdogService`, `MissedCallAlarmReceiver`, `DailySummaryReceiver`, `SmsResultReceiver` all `exported="false"`.
  - **Logs & Privacy**: `AppLog` masks phone numbers (`***1234`) & disables debug logs in release; `exportDiagnostics` redacts phone-like digit runs; `Notifications` supports `VISIBILITY_PRIVATE`.
- **Residual Risks**: On-disk `autoreply.db` is plaintext inside app-private FBE storage (unreadable without root/unlocked device once `allowBackup=false`). Clipboard copy during manual backup/diagnostics exposes the clipboard buffer to OS clipboard history/apps on older Android versions (encrypted ciphertext minimizes clipboard risk on export).

---

## H. Testing and Coverage Report

All automated checks executed cleanly after the final code edit:

- **Dart Format Check**: `14/14` in-scope Dart files pass (`0` diffs; `whatsapp_link_page.dart` intentionally excluded).
- **`flutter analyze`**: `No issues found!`.
- **Flutter Tests (`flutter test --coverage`, mocked `MethodChannel`)**: **10/10 passed, 0 failed, 0 skipped**:
  - **Flutter LCOV Line Coverage**: **49.4% (`1578 / 3194` lines)** (includes `mobile_layout_test.dart` small/tablet layouts + `replyx_features_test.dart` covering `SetupPage`, `HomePage`, `LogPage` 250-row stress render, `DetailPage`, `ConfigurationPage` simulator/conflicts, `NumbersPage`, `SettingsPage` encrypted backup validation at **200% text scaling** and **RTL**).
- **Kotlin & Robolectric JVM Tests (`:app:testDebugUnitTest`, `isReturnDefaultValues = false`)**: **27/27 passed, 0 failed, 0 errors, 0 skipped**:
  - `PhoneNumbersTest`: `4/4` | `BackupCryptoTest`: `3/3` | `CallAndDispatchSuiteTest`: `8/8` | `DbMigrationAndPlanTest`: `2/2` | `EngineIntegrationTest`: `4/4` | `RuleEngineLogicTest`: `3/3` | `TemplateEngineTest`: `2/2` | `WhatsAppBoundaryTest`: `1/1`.
- **JaCoCo Coverage (`:app:createDebugUnitTestCoverageReport`)**:
  - **Overall JVM Suite**: `49.6%` Line (`1833/3696`), `31.2%` Branch (`650/2082`), `45.9%` Instruction (`10045/21891`).
  - **Core Domain Modules**: `Stats` `93.0%`, `SafetyLimits` `91.5%`, `Db` `90.0%`, `TemplateEngine` `85.1%`, `BackupCrypto` `83.5%`, `Notifications` `79.5%`, `SmsResultReceiver` `76.3%`, `CallState` `74.8%`, `PhoneNumbers` `71.9%`, `AlarmScheduler` `71.7%`, `RuleEngine` `65.8%`, `CallLogReader` `64.5%`, `PhoneStateReceiver` `62.8%`.
- **Server / Motion TypeScript Checks**: **Not executed** (`server/node_modules` and `motion/node_modules` are absent locally).

---

## I. Actual Performance Report

- **Release APK Sizes (`--split-per-abi --split-debug-info`, R8 enabled)**:
  - `app-armeabi-v7a-release.apk`: `14,140,790` bytes (`13.5 MB`)
  - `app-arm64-v8a-release.apk` / `ReplyX.apk`: `16,990,310` bytes (`16.2 MB`, `<= 20 MB` target)
  - `app-x86_64-release.apk`: `18,398,984` bytes (`17.5 MB`)
  - `CupertinoIcons.ttf` asset tree-shaken: `257,628 -> 8,516` bytes (`96.7%` reduction).
- **Physical Device (`vivo V2403`, Android 16) Runtime Metrics**:
  - **Cold Startup (`am start -W`, `LaunchState: COLD`)**: `TotalTime: 2047 ms`, `WaitTime: 2057 ms` (~2.05s, near 2s target).
  - **Warm Resume**: `TotalTime: 0 ms`, `WaitTime: 93 ms`.
  - **Memory (`dumpsys meminfo`)**: `TOTAL PSS: 138,117 KB`, `TOTAL RSS: 245,220 KB`, `Native Heap: 42,668 KB`, `Dalvik Heap: 5,669 KB`.
  - **GPU Render Latency (`dumpsys gfxinfo`)**: `1 ms` 50th–99th GPU percentile (`3` UI surface frames recorded after launch; Impeller renders Flutter content directly).
- **Database Benchmark (Robolectric SQLite)**: `10,000`-row tail keyset pagination passed `< 250 ms` gate using `idx_missed_time`.
- **Unavailable Measurements**: 24h/48h/72h idle battery drain (`dumpsys batterystats`), carrier SMS P95 radio latency, and live missed-call detection latency on cellular network remain unmeasured pending Closed Beta execution.

---

## J. Feature and UX Completion Matrix

| Feature | Previous Status | Implementation Changes | Verification | Final Status |
|---|---|---|---|---|
| International `libphonenumber` + auto country + `+90` notice | Custom heuristic tables | Full `libphonenumber:9.0.45` integration + legacy `+90` warning banner | `PhoneNumbersTest` (`4/4`) + live `vivo V2403` `in` SIM | Implemented and verified |
| Encrypted Portable Backups | Plaintext JSON | `BackupCrypto` AES-256-GCM + passphrase dialog + legacy opt-in warning | `BackupCryptoTest` (`3/3`) + Flutter test | Implemented and verified |
| SMS Outbox, Multipart, Burst & Retry Safety | Unprotected partial multipart retry | Guard `sentCount == 0 && deliveredCount == 0`, atomic retry claim, burst cap | `CallAndDispatchSuiteTest` (`8/8`) | Implemented and verified |
| Keyset Paginated Log & Rule Simulator | `OFFSET` pagination; invalid NANP mock number | Cursor keyset pagination; valid `+12125550100` example; overlap conflict check | `DbMigrationAndPlanTest`, `RuleEngineLogicTest` | Implemented and verified |
| Home-Screen Widget (`ReplyXWidgetProvider`) | Missing | Battery-free 1-tap toggle widget + manifest + ProGuard | Compiles & packaged into verified APK | Implemented (launcher host test pending) |
| Operational Readiness, Quick Settings Tile, Shortcuts | Implemented | Verified `WatchdogService` & tile sync cleanly on Android 16 | Live service verified on `vivo V2403` | Implemented |
| Context-Aware Profiles (Calendar/DND/BT/Wi-Fi/Geofence) | Unimplemented | Deliberately deferred to keep permission scope minimal and deterministic | — | Deferred with justification |

---

## K. Release Verification Report

- **Version**: `1.0.2` (`versionCode=2003` for `arm64-v8a` split ABI).
- **Artifacts** (`d:\Dev\Projects\ReplyX\app\build\app\outputs\flutter-apk\`):
  - `ReplyX.apk` / `app-arm64-v8a-release.apk`: `16,990,310` bytes (`SHA-256: 4a8ed1ec88d579ec1eae0539d876ad0a63464e865c0719e1ed510745b42f7362`)
  - `app-armeabi-v7a-release.apk`: `14,140,790` bytes
  - `app-x86_64-release.apk`: `18,398,984` bytes
- **Signing Status**: Release builds **fail fast** without `app/android/key.properties`. Local verification artifacts used explicit `REPLYX_ALLOW_DEBUG_SIGNING=1` (`CN=Android Debug`, APK Signature Scheme v2, `apksigner` `Signature verified.`).
- **Physical Install Upgrade Result**: `adb install -r` onto `10BEAY0E8X00393` (`vivo V2403`) succeeded cleanly preserving existing user data and permissions.

---

## L. WhatsApp Exclusion Report

SHA-256 digests were recorded at baseline and re-verified identically at final sign-off — **zero bytes modified**:
- `app\android\app\src\main\kotlin\cc\ubermensch\ctm\BridgeClient.kt`: `BE13B98613173A4D7C40A87BE7488799C0E6C3C5749C3FFBCCB57EB0DAB51507`
- `app\android\app\src\main\kotlin\cc\ubermensch\ctm\WhatsAppAutomationService.kt`: `EFAFCF9BC43FC03E286211AB5934DCAA62941BAF528C0ABC65DC354B707560C1`
- `app\android\app\src\main\res\xml\whatsapp_automation.xml`: `2CC87C3A69233B40272EC5B847F9773D11193BDD31A4A43283166BE092B6EDAC`
- `app\lib\pages\whatsapp_link_page.dart`: `D39F59A0480F267843F30CAA3F220A80207F7EAEF8CCC37A4C4BAD6EA46639AA`
- All 17 files under `server/` (matching baseline hashes verbatim).
- **Shared Compatibility**: Preserved `Db.CHANNEL_WHATSAPP`, `Db.CHANNEL_BOTH`, `Dispatcher` WhatsApp dispatch & retry branches (`WhatsAppBoundaryTest` passes), `NativeApi` bridge handlers, and local preservation of `bridge_*` keys during `importConfig`.

---

## M–N. Closed Beta Plan & Remaining External Blockers

- Full Closed Beta device/carrier matrix and privacy-conscious bug report template: [CLOSED_BETA_TEST_PLAN.md](file:///d:/Dev/Projects/ReplyX/docs/CLOSED_BETA_TEST_PLAN.md).
- Third-party SBOM and distribution policies: [THIRD_PARTY_NOTICES.md](file:///d:/Dev/Projects/ReplyX/docs/THIRD_PARTY_NOTICES.md).
- **Genuine Remaining External Blockers**:
  1. **Missing production signing keystore** (`app/android/key.properties`) — local R8 builds are debug-signed dev/QA artifacts until signing credentials are supplied.
  2. **Unauthorized live carrier SMS / call testing** — live SIM cellular reception, dual-SIM carrier callbacks, and multipart delivery reports require authorized physical test phones/recipients during Closed Beta.
  3. **24h / 48h / 72h hardware endurance & OEM fleet availability** — long-duration battery & OEM background survival testing requires multi-day physical device runs.
  4. **Missing Node dependencies in `server/` and `motion/`** — `tsc --noEmit` and re-rendering `site/explainer.mp4` remain unexecuted locally until `npm ci` runs.
  5. **Google Play Store policy eligibility** — `SEND_SMS`, `READ_CALL_LOG`, and excluded `BIND_ACCESSIBILITY_SERVICE` require Google Play Restricted Permissions declarations; direct APK / GitHub Releases remain unaffected.

---

## O. File Modification Summary

- **Added**:
  - `app/android/app/src/main/kotlin/cc/ubermensch/ctm/BackupCrypto.kt` — Versioned PBKDF2-HMAC-SHA256 + AES-256-GCM backup encryption.
  - `app/android/app/src/main/kotlin/cc/ubermensch/ctm/ReplyXWidgetProvider.kt`, `app/android/app/src/main/res/layout/replyx_widget.xml`, `app/android/app/src/main/res/xml/replyx_widget_info.xml` — Battery-free Pause/Resume home-screen widget.
  - `app/android/app/src/test/kotlin/cc/ubermensch/ctm/BackupCryptoTest.kt`, `CallAndDispatchSuiteTest.kt`, `DbMigrationAndPlanTest.kt`, `EngineIntegrationTest.kt` — Crypto, Robolectric SQLite v1->v5 migration, `EXPLAIN QUERY PLAN`, 10k benchmark, concurrency, and receiver integration tests.
  - `docs/VERIFICATION_REPORT.md`, `docs/CLOSED_BETA_TEST_PLAN.md`, `docs/THIRD_PARTY_NOTICES.md` — Verification report, Closed Beta plan, and SBOM/licensing documentation.
- **Modified (Core In-Scope)**:
  - `app/android/app/build.gradle.kts`, `proguard-rules.pro`, `AndroidManifest.xml` — `libphonenumber:9.0.45`, `robolectric:4.18.1`, `jacoco`, `allowBackup="false"`, removed unused permissions, registered widget receiver.
  - `PhoneNumbers.kt`, `SafetyLimits.kt`, `RuleEngine.kt`, `CallLogReader.kt`, `PhoneStateReceiver.kt`, `AlarmScheduler.kt`, `TimeChangeReceiver.kt`, `BootReceiver.kt`, `SmsSender.kt`, `SmsResultReceiver.kt`, `Dispatcher.kt`, `Notifications.kt`, `Contacts.kt`, `MainActivity.kt`, `WatchdogService.kt`, `ReplyXTileService.kt`, `Db.kt` (v5), `NativeApi.kt`.
  - `app/lib/native.dart`, `home_page.dart`, `log_page.dart`, `settings_page.dart`, `configuration_page.dart`, `app/test/replyx_features_test.dart`, `.github/workflows/ci.yml`, `ARCHITECTURE.md`, `SECURITY.md`, `PRIVACY.md`, `CHANGELOG.md`.
