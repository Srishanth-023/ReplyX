# Changelog

## [Unreleased / main]
### Added
- Standards-compliant international phone number normalization, SIM/network/locale country auto-detection, and destination safety blocking (emergency numbers, short codes, premium-rate/toll-free, alphanumeric IDs, own SIM numbers).
- Call-outcome reconciliation (missed vs. rejected vs. answered), call-waiting tracking, idempotent `event_key` deduplication, and unlimited time-bounded Call Log callback checks.
- Durable multipart SMS outbox (`outbox_parts`) tracking `submitted`, `partially_sent`, `sent`, `partially_delivered`, `delivered`, and `failed`, plus bounded auto-retry for transient radio errors (`NO_SERVICE`, `RADIO_OFF`).
- Rule enhancements: day-of-week filters, quiet-hour exceptions, per-rule delay override, temporary 24h rule pause, specific caller numbers, rule conflict detection, and dry-run Rule Simulator.
- Dynamic SMS placeholders (`{name}`, `{time}`, `{date}`, `{callback_time}`, `{reason}`, `{attempt}`) with live preview and extended GSM-7/UCS-2 part calculation.
- Temporary global pause controls (Home sheet, notification action, and Android Quick Settings `ReplyXTileService`), callback follow-up tracking, searchable/paginated Log, lock-screen notification privacy, history retention, JSON config backup/restore, and PII-redacted diagnostics export.
- Multi-OEM setup guidance (Xiaomi, Samsung, Vivo/iQOO, OPPO/Realme/OnePlus), direct-boot-safe `BootReceiver`, `TimeChangeReceiver`, and reply expiration policy.
- Database migration v3 -> v4 with new indexes; automated JUnit + Flutter test suites and GitHub Actions CI workflow.

### Security & Build
- Disabled Android cloud/ADB backups (`allowBackup="false"` + `data_extraction_rules.xml`), removed unused `READ_PHONE_NUMBERS` and `USE_EXACT_ALARM` permissions, and redacted PII in release logs.
- Enforced release signing in `build.gradle.kts` (requiring `key.properties` unless `REPLYX_ALLOW_DEBUG_SIGNING=1`), added SHA-256 checksum & `apksigner` checks in `build.bat`, and removed automatic uninstall on signature mismatch.
- Enabled R8/resource shrinking, removed unused Material Icons font, bundled `Inter` font (with dialog font fix), and switched `build.bat` to per-ABI builds (~15.8 MB `arm64-v8a`).
