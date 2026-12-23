# ReplyX — Installed Storage & On-Device Footprint Optimization

Date: 2026-12-23

## 1. Bounded Storage Mechanisms Verified in Source
- **Call & reply history retention**: `Db.kt` defaults `HISTORY_RETENTION_DAYS` to `90` days (user-configurable: 7, 30, 90, 365, or Forever). `AlarmScheduler` prunes expired rows during daily maintenance.
- **Diagnostic health log cap**: `Db.logHealth` enforces a bounded ring of the latest `500` entries, preventing unbounded database growth during prolonged operation.
- **SQLite WAL & cache tuning (`Db.kt`)**:
  - `enableWriteAheadLogging()` + `PRAGMA synchronous = NORMAL`
  - `PRAGMA temp_store = MEMORY`
  - `PRAGMA cache_size = -4000` (caps SQLite page cache at ~`4 MiB`)
  - `PRAGMA wal_checkpoint(TRUNCATE)` & `PRAGMA optimize` available during maintenance.
- **Cloud backup & transfer disabled**: `allowBackup="false"`, `fullBackupContent="false"`, `dataExtractionRules="@xml/data_extraction_rules"`.
- **Zero Firebase offline cache**: No Firebase SDKs installed.
- **Static font reduction**: Subsetting `Inter_18pt-*.ttf` cuts **`1.03 MB` (`1,081,368` bytes)** from extracted/installed asset storage on every device.

## 2. Trade-Offs & Unverified Runtime Metrics
- Live on-device `du -sh` / Storage Settings installed size and 24h–72h database growth could not be measured because no physical Android device was connected.
