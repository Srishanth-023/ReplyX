# Changelog

## [Unreleased / main]
### Added & Hardened
- Integrated Google `libphonenumber:9.0.45` into `PhoneNumbers` with SIM/network/locale country detection, Italian leading-zero preservation, universal `00` / `011` / `0011` IDD handling, `ShortNumberInfo` + Android emergency detection, non-personal number blocking (`PREMIUM_RATE`, `TOLL_FREE`, `SHARED_COST`, `UAN`, `VOICEMAIL`, `PAGER`, satellite, alphanumeric, short codes), own-SIM guard, and canonical cross-country `sameNumber`.
- Implemented **AES-256-GCM + PBKDF2-HMAC-SHA256** (`210,000` iterations) encrypted portable backups (`BackupCrypto`, v2 envelope) with tamper-evident AAD, passphrase prompt UX, strict JSON/size/schema validation, and explicit confirmation warning before legacy plaintext imports.
- Added battery-free event-driven home-screen widget (`ReplyXWidgetProvider`) with 1-tap Pause/Resume toggle synced with `WatchdogService` and Quick Settings `ReplyXTileService`.
- Added call-outcome reconciliation, call-waiting state, `goAsync()` background offloading in `PhoneStateReceiver` and `SmsResultReceiver`, CallLog window anchoring + `NUMBER_PRESENTATION` checks, `STATUS_PARTIALLY_DELIVERED` inclusion in `SafetyLimits` and `RuleEngine.dedupeVeto`, 5-minute SMS burst guard, and atomic `Dispatcher.retry` outbox claiming.
- Prevented unsafe automatic retransmission of partially sent multipart SMS (`next_retry_at` cleared once >= 1 part succeeds), prevented `PendingIntent` hash collisions via namespace-partitioned request codes, preserved per-rule `dispatch_due_at` across reboot/time-change, and added `MainActivity.sanitizeRoute` deep-link validation.
- Upgraded SQLite schema to Version 5 (`dispatch_due_at`, `idx_missed_cb_time`, `idx_outbox_dedupe`, partial `idx_outbox_retry`) with keyset cursor pagination in `NativeApi.getLog` & `LogPage`, plus legacy `+90` migration notice banner on `HomePage`.
- Expanded automated tests to 27 Kotlin/Robolectric tests (authentic v1->v5 SQLite migration, `EXPLAIN QUERY PLAN` & 10k row benchmark, AES-GCM tamper tests, multipart outbox & fault recovery) + 10 Flutter tests (including 200% text scaling + RTL) with JaCoCo & LCOV reporting.

### Security & Build
- Disabled Android cloud/ADB backups (`allowBackup="false"` + `data_extraction_rules.xml`), removed unused `READ_PHONE_NUMBERS` and `USE_EXACT_ALARM` permissions, and redacted PII in release logs and `exportDiagnostics`.
- Enforced release signing in `build.gradle.kts` (requiring `key.properties` unless `REPLYX_ALLOW_DEBUG_SIGNING=1`), fixed stale `JAVA_HOME` detection and added `.sha256` + `apksigner` checks in `build.bat`, and removed automatic uninstall on signature mismatch.
- Enabled R8/resource shrinking, removed unused Material Icons font, bundled `Inter` font (with dialog font fix), and switched `build.bat` to split-per-ABI builds (`16.2 MB` `arm64-v8a` with `libphonenumber`).
