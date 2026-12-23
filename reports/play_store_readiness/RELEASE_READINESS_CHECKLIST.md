# ReplyX — Google Play Store Release Readiness Checklist

Date: 2026-12-23
Target Version: `1.0.1` (`versionCode: 2`)
Package ID: `arm.sri.cbe`

| # | Area | Check | Status | Notes |
|---|---|---|---|---|
| 1 | Identity | Consistent app name (`ReplyX`), package ID (`arm.sri.cbe`), version (`1.0.1+2`) | **PASS** | Restored `1.0.1+2` above `releases/build-v1.0.0`. |
| 2 | SDK | `minSdk=26`, `targetSdk=36`, `compileSdk=36` | **PASS** | Meets Play target API requirement. |
| 3 | 64-bit & 16 KB | `arm64-v8a` & `x86_64` `.so` aligned ≥ 16 KB inside final AAB | **PASS** | Verified with NDK `llvm-readelf.exe`. |
| 4 | Icons & Splash | Adaptive (`background`/`foreground`/`monochrome`), legacy mipmaps, notification icons, light/dark splash | **PASS** | Verified in `res/`. |
| 5 | In-App Privacy | `PrivacyPolicyPage` accessible from Settings & Setup | **PASS** | Added in `app/lib/pages/legal_page.dart`. |
| 6 | In-App Licenses | `OpenSourceLicensesPage` (`LicenseRegistry` + native/font/attribution) | **PASS** | Added in `app/lib/pages/legal_page.dart`. |
| 7 | Prominent Disclosure | `SetupPage` Data access & privacy disclosure card | **PASS** | Verified by widget test. |
| 8 | Security | `allowBackup=false`, `FLAG_SECURE`, `usesCleartextTraffic=false`, Keystore `TokenVault`, AES-256-GCM `BackupCrypto`, `WidgetAuth` | **PASS** | Verified in manifest & source. |
| 9 | Firebase | Zero Firebase SDKs or telemetry | **N/A** | Confirmed `0` references. |
| 10 | Signing | Dedicated RSA-2048 PKCS12 keystore, R8 + Dart `--obfuscate`, verified v2+v3 APK & JAR AAB | **PASS** | See `APP_BUNDLE_VALIDATION.md`. |
| 11 | Automated Tests | `dart format` (`0` changed), `flutter analyze` (`0` issues), Flutter `33/33`, Kotlin `46/46` (`15` suites) | **PASS** | See `RELEASE_TEST_REPORT.md`. |
| 12 | `bundletool` check | Local `bundletool validate` | **NOT RUN** | Not installed on host machine. |
| 13 | Play SMS/Call Log | `SEND_SMS`, `READ_CALL_LOG`, `READ_PHONE_STATE`, `ANSWER_PHONE_CALLS` exception approval | **BLOCKED (PS-B02)** | Requires Play Console declaration & review approval. |
| 14 | Accessibility API | `WhatsAppAutomationService` non-disability UI automation | **BLOCKED (PS-B01)** | Likely Play rejection unless stripped in a Play flavor. |
| 15 | FGS / Battery | Play Console `specialUse` FGS & battery exemption justification + video | **PENDING (PS-B05)** | External console task. |
| 16 | Public Privacy URL | Hosted HTTPS URL + contact email | **PENDING (PS-B03)** | Host `PRIVACY_POLICY_DRAFT.md`. |
| 17 | Data Safety Form | Play Console Data Safety questionnaire | **PENDING (PS-B06)** | Use `DATA_SAFETY_INVENTORY.md`. |
| 18 | Hardware QA | Physical SIM/dual-SIM, OEM Doze, TalkBack, Android 16 runtime | **UNVERIFIED (PS-B04)** | No device connected (`adb devices` empty). |
