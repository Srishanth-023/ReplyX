# Security Policy & Threat Model Summary

## 1. Local Data & Encrypted Backup Protection
- `android:allowBackup="false"`, `android:fullBackupContent="false"`, and `android:dataExtractionRules="@xml/data_extraction_rules"` exclude all SQLite databases and SharedPreferences from Android cloud backups and unencrypted ADB/device-transfer extraction.
- `android:usesCleartextTraffic="false"` enforces HTTPS for all network communication.
- **Encrypted Portable Backups (`BackupCrypto`, Format v2)**: Configuration exports require a user passphrase (>= 6 chars) and encrypt the payload using **PBKDF2-HMAC-SHA256** (`210,000` iterations, 16-byte `SecureRandom` salt) + **AES-256-GCM** (`12`-byte `SecureRandom` IV, 128-bit authentication tag, header-authenticated AAD). Backups strip `bridge_token`, `bridge_device_id`, and `bridge_session_id`.
- Legacy plaintext JSON backups are rejected by default (`UNENCRYPTED_LEGACY_BACKUP`) unless explicitly acknowledged by the user in Settings, and imports validate JSON size (<= 2 MiB), allowed setting keys, channel/filter enums, attempt bounds, and array sizes.
- Diagnostics exports (`exportDiagnostics`) and release logs (`AppLog`) mask phone numbers (`***1234`), redact embedded digits, and omit message bodies and credentials.

## 2. Transport, Component & Destination Safeguards
- Automated replies are blocked via Google `libphonenumber` + Android framework checks for withheld/private caller IDs, alphanumeric sender IDs, short codes (`<= 6` digits), emergency numbers (`PhoneNumberUtils` / `TelephonyManager.isEmergencyNumber` / `ShortNumberInfo` + static emergency set), toll-free/premium/shared-cost/VOICEMAIL/PAGER/satellite destinations, and the device's own SIM numbers.
- Configurable per-caller daily caps (`max_replies_per_number_day`), global daily SMS caps (`max_sms_per_day`), and a 5-minute burst guard mitigate auto-reply loops and carrier abuse.
- `PendingIntent`s use `FLAG_IMMUTABLE` with unique `replyx://` `data` URIs and namespace-partitioned 32-bit request codes.
- Internal receivers (`MissedCallAlarmReceiver`, `DailySummaryReceiver`, `SmsResultReceiver`) and `WatchdogService` are `exported="false"`. `MainActivity.sanitizeRoute` validates deep-link extras against an explicit allowlist. `BootReceiver` and `TimeChangeReceiver` validate `intent.action` allowlists and enforce `UserManager.isUserUnlocked` before touching credential-encrypted SQLite storage.

## 3. Build & Release Integrity
- Production release builds fail unless `app/android/key.properties` is provided (explicit dev opt-in required via `REPLYX_ALLOW_DEBUG_SIGNING=1`).
- `build.bat` generates `.sha256` checksums, verifies APK signatures with `apksigner`, and refuses to auto-uninstall mismatched-signature installs to prevent accidental user data loss.
- Server deployments (`deploy/ctm-bridge.service`) run unprivileged (`ctm:ctm`) with `NoNewPrivileges`, `ProtectSystem=strict`, `PrivateTmp`, and `MemoryMax=768M`.

## 4. Reporting Vulnerabilities
Report security issues privately to the maintainers rather than opening public issues with exploit details.
