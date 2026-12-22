# ReplyX — Security & Privacy Audit (MASVS-Aligned)

## 1. Component Exposure & Intent Validation
- **Exported Components**:
  - `MainActivity`: `sanitizeRoute` enforces a strict allowlist (`/log`, `/log?callbacks=1`, `/log?day=<digits>`, `/log/outbox/<digits>`, `/modes`, `/guide`, `/permissions`, `/whatsapp`).
  - `PhoneStateReceiver`: Validates `ACTION_PHONE_STATE_CHANGED` and checks `telephonyAgreesRinging` before accepting `EXTRA_STATE_RINGING`, preventing spoofed third-party broadcasts.
  - `BootReceiver`, `TimeChangeReceiver`, `AutoModeReceiver`: Validate explicit `intent.action` allowlists and check `UserManager.isUserUnlocked` before accessing credential-encrypted SQLite storage.
  - `ReplyXWidgetProvider`, `ReplyXModeWidgetProvider`: Sign and verify all action broadcasts with `WidgetAuth` (24-byte `SecureRandom` per-install secret in `MODE_PRIVATE` `SharedPreferences`).
  - `ReplyXTileService`: Single exported `QS_TILE` gated by `BIND_QUICK_SETTINGS_TILE` and `isLocked -> unlockAndRun`.
  - Internal receivers (`MissedCallAlarmReceiver`, `DailySummaryReceiver`, `SmsResultReceiver`) and `WatchdogService` are `exported="false"`.
- **PendingIntents**: All `PendingIntent`s use `FLAG_IMMUTABLE` and namespace-partitioned 32-bit request codes.

## 2. Data Storage, Cryptography & Network
- **Backup Exclusion**: `android:allowBackup="false"`, `android:fullBackupContent="false"`, `android:dataExtractionRules="@xml/data_extraction_rules"`.
- **Screen Privacy**: `FLAG_SECURE` enabled on `MainActivity` to prevent recents thumbnails and unauthorized screen capture of call logs/contacts.
- **Cleartext Traffic**: `android:usesCleartextTraffic="false"` + `network_security_config.xml`; `BridgeClient` rejects non-`https://` URLs.
- **Token Sealing (`TokenVault.kt`)**: Bridge bearer tokens are sealed with non-exportable Android Keystore `AES/GCM/NoPadding` (256-bit).
- **Portable Backups (`BackupCrypto.kt`)**: `PBKDF2WithHmacSHA256` (`210,000` iterations, 16-byte `SecureRandom` salt) + `AES/GCM/NoPadding` (12-byte IV, AAD-authenticated header, 2 MiB size limit). Strips `bridge_token`, `bridge_device_id`, `bridge_session_id`.
- **Logging (`AppLog.kt` & ProGuard)**: `AppLog.redactNumber` masks phone numbers (`***1234`), `LocalWhatsAppClient` uses `AppLog.w`, and release `proguard-rules.pro` strips `Log.v/d/i`.

## 3. Destination & Accessibility Safeguards
- **Recipient Safety**: `PhoneNumbers.classify` (Google `libphonenumber:9.0.45` + `ShortNumberInfo`) blocks withheld IDs, short codes, emergency numbers, premium/toll-free/service numbers, and own SIM numbers. `SafetyLimits` enforces per-caller daily caps, 5-minute burst caps (`15`), and global daily caps.
- **Accessibility Isolation**: `WhatsAppAutomationService` is optional, disabled by default, scoped to `com.whatsapp` and `com.whatsapp.w4b`, and exposes 1-tap `disableSelf()` from Settings and the unified `ReplyX` Quick Settings tile without bypassing any banking/payment app checks.
