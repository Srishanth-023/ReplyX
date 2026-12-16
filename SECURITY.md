# Security Policy & Threat Model Summary

## 1. Local Data & Backup Protection
- `android:allowBackup="false"`, `android:fullBackupContent="false"`, and `android:dataExtractionRules="@xml/data_extraction_rules"` exclude all SQLite databases and SharedPreferences from Android cloud backups and unencrypted ADB/device-transfer extraction.
- `android:usesCleartextTraffic="false"` enforces HTTPS for all network communication.
- Configuration backups (`exportConfig`) explicitly strip `bridge_token`, `bridge_device_id`, and `bridge_session_id`.
- Diagnostics exports (`exportDiagnostics`) and release logs (`AppLog`) redact phone numbers (`***1234`) and omit message bodies and credentials.

## 2. Transport & Destination Safeguards
- Automated replies are blocked for withheld/private caller IDs, alphanumeric sender IDs, short codes (`<= 6` digits), emergency numbers (`PhoneNumberUtils` / `TelephonyManager.isEmergencyNumber` + static emergency set), known toll-free/premium/satellite prefixes, and the device's own SIM numbers.
- Configurable per-caller daily caps (`max_replies_per_number_day`) and global daily SMS caps (`max_sms_per_day`) mitigate auto-reply loops and carrier abuse.
- `PendingIntent`s use `FLAG_IMMUTABLE` with unique `data` URIs and distinct request codes.
- Internal receivers (`MissedCallAlarmReceiver`, `DailySummaryReceiver`, `SmsResultReceiver`) and `WatchdogService` are `exported="false"`. `ReplyXTileService` requires `BIND_QUICK_SETTINGS_TILE`.

## 3. Build & Release Integrity
- Production release builds fail unless `app/android/key.properties` is provided (explicit dev opt-in required via `REPLYX_ALLOW_DEBUG_SIGNING=1`).
- `build.bat` generates `.sha256` checksums and verifies APK signatures with `apksigner` when available, and refuses to auto-uninstall mismatched-signature installs to prevent accidental data loss.
- Server deployments (`deploy/ctm-bridge.service`) run unprivileged (`ctm:ctm`) with `NoNewPrivileges`, `ProtectSystem=strict`, `PrivateTmp`, and `MemoryMax=768M`.

## 4. Reporting Vulnerabilities
Report security issues privately to the maintainers rather than opening public issues with exploit details.
