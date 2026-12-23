# ReplyX — Security Verification Report

Date: 2026-12-23
Target Version: `1.0.1` (`versionCode: 2`)

## 1. Verified Controls

| Control | Implementation | Verification |
|---|---|---|
| **Component Exposure** | `MissedCallAlarmReceiver`, `DailySummaryReceiver`, `SmsResultReceiver`, `WatchdogService`, `WhatsAppAutomationService` all `exported="false"`. `MainActivity.sanitizeRoute` enforces a strict route allowlist. | Verified in merged release `AndroidManifest.xml` & source audit. |
| **Broadcast Authenticity** | `PhoneStateReceiver` validates `ACTION_PHONE_STATE_CHANGED` + `telephonyAgreesRinging`. Widget actions signed with `WidgetAuth` (`SecureRandom` 24-byte per-install key). | Verified by `ReceiverHardeningTest.kt` & `AutomationStateTest.kt`. |
| **Direct-Boot Safety** | `BootReceiver`, `AutoModeReceiver`, `DailySummaryReceiver`, `MissedCallAlarmReceiver`, `ReplyXWidgetProvider`, `ReplyXModeWidgetProvider` guard SQLite access with `UserManager.isUserUnlocked`. | Verified in source & Robolectric tests. |
| **Backup & Screen Privacy** | `allowBackup="false"`, `fullBackupContent="false"`, `dataExtractionRules="@xml/data_extraction_rules"`, `FLAG_SECURE` on `MainActivity`. | Verified in merged release `AndroidManifest.xml`. |
| **Network Security** | `usesCleartextTraffic="false"`, `network_security_config.xml` trusts `system` CAs only in release (`user` CAs restricted to `debug-overrides`). Zero non-namespace `http://` URLs found in `app/lib/` or `app/android/app/src/main/`. | Verified via XML inspection & `git grep`. |
| **Cryptography** | `TokenVault.kt`: Android Keystore `AES/GCM/NoPadding` (256-bit, non-exportable). `BackupCrypto.kt`: `PBKDF2WithHmacSHA256` (`210,000` iterations, 16-byte salt) + `AES/GCM/NoPadding` (12-byte IV, AAD header, 2 MiB max), strips session credentials. | Verified by unit tests. |
| **PendingIntents** | All `PendingIntent`s use `FLAG_IMMUTABLE` with namespace-partitioned request codes. | Verified in source audit. |
| **Logging & Redaction** | `AppLog.redactNumber` masks caller numbers (`***1234`); `LocalWhatsAppClient` routes warnings through `AppLog.w`; `proguard-rules.pro` strips `Log.v/d/i`. Zero `debugPrint` in `app/lib/`. | Verified via `git grep`. |
| **Recipient Safeguards** | Google `libphonenumber:9.0.45` + `ShortNumberInfo` blocks withheld IDs, short codes, emergency, premium/toll-free/service, and own SIM numbers; `SafetyLimits` enforces per-caller, burst, and daily caps. | Verified by Kotlin unit tests. |
| **Code Obfuscation** | Release build uses R8 (`isMinifyEnabled=true`, `isShrinkResources=true`) + Dart `--obfuscate --split-debug-info`. | Verified in `build.gradle.kts` & release build. |
| **Production Signing** | Dedicated PKCS12 keystore (`replyx-release.jks`, RSA 2048-bit, `SHA384withRSA`, valid through `2054`), gitignored alongside `key.properties`. Build fails fast without release key. | Verified via `apksigner` / `jarsigner` (see `APP_BUNDLE_VALIDATION.md`). |
| **Secrets Hygiene** | Zero hardcoded credentials, tokens, or `key.properties` / `*.jks` tracked in git. | Verified via `git status` & `.gitignore`. |

## 2. Residual Security Notes
- `server/` (Baileys `6.7.24`) was preserved unmodified per scope rules; operators self-hosting the bridge should maintain TLS termination, auth rotation, and OS patching.
- `wanative.aar` is a prebuilt Go binary (`whatsmeow`); upstream security updates require rebuilding the AAR.
