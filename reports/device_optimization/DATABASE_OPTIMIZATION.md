# ReplyX — Database & Persistence Optimization Report

Date: 2026-12-23

## 1. Optimization Implemented
- **`RuleEngine.listVeto` (`app/android/app/src/main/kotlin/arm/sri/cbe/RuleEngine.kt`)**:
  - Previously fell back to `SELECT e164 FROM number_list` (full table scan into JVM memory on every non-exact caller miss).
  - Updated to push the last-4-digit suffix filter directly into SQLite (`SELECT e164 FROM number_list WHERE e164 LIKE ?`) when `e164` has ≥4 digits, keeping identical matching semantics (`CallLogReader.mayShareSuffix` + `PhoneNumbers.sameNumber`) while drastically reducing rows read and string allocations on large block/allow lists.

## 2. Already-Optimal Patterns Verified
- **In-memory settings cache (`Db.kt`)**: `ConcurrentHashMap<String, String>` lazily loaded once with `settingsCacheLoaded` volatile double-checked lock; eliminates repeated SQLite lookups on hot paths (`PhoneStateReceiver`, `WhatsAppAutomationService`, `WatchdogService`).
- **SQLite WAL + tuned PRAGMAs (`Db.kt`)**: `synchronous=NORMAL`, `temp_store=MEMORY`, `cache_size=-4000` (4 MiB cap).
- **History pagination (`LogPage`)**: Loads `100` rows per page (`_pageSize = 100`) instead of entire history table.
- **Bounded diagnostic log**: Max `500` rows in `health_events`.
