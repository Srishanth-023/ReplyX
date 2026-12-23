# ReplyX — Google Play Policy Compliance Report

Date: 2026-12-23
Target Version: `1.0.1` (`versionCode: 2`)
Package ID: `arm.sri.cbe`

> **Notice:** Compiling a signed AAB does **not** equate to Google Play policy approval. Final eligibility decisions rest solely with Google Play review.

---

## 1. Policy Gate Matrix

| Policy Area | ReplyX Implementation | Eligibility Assessment | Required App-Side Changes | Remaining Play Console Dependency |
|---|---|---|---|---|
| **SMS & Call Log Permissions** (`SEND_SMS`, `READ_CALL_LOG`, `READ_PHONE_STATE`, `ANSWER_PHONE_CALLS`) | Core missed-call detection (`PhoneStateReceiver`, `CallLogReader`) and automatic SMS replies (`SmsSender`). Not default Dialer or SMS app. | **HIGH RISK / APPROVAL GATE (Blocker PS-B02)** | Prominent disclosure added to `SetupPage` + in-app `PrivacyPolicyPage` explaining access, local storage, and revocation. | Play Console Permissions Declaration Form + review video; high rejection risk if exception is denied. |
| **Accessibility API** (`BIND_ACCESSIBILITY_SERVICE`) | `WhatsAppAutomationService` taps Send inside `com.whatsapp` / `com.whatsapp.w4b` when optional On-screen mode is enabled. Disabled by default. Honest declaration (no `isAccessibilityTool`). | **NON-COMPLIANT FOR PLAY AS-IS (Blocker PS-B01)** | Disabled by default, scoped to WhatsApp packages, 1-tap `disableSelf()` in Settings and Quick Settings tile, clear Google Pay warning. | Must either be removed in a Play-specific build flavor or receive explicit Play exception (unlikely for non-disability automation). |
| **Foreground Services (`specialUse`)** | `WatchdogService` declares `foregroundServiceType="specialUse"` and `PROPERTY_SPECIAL_USE_FGS_SUBTYPE`. Event-driven (`START_NOT_STICKY`). | **ELIGIBLE WITH DECLARATION** | Manifest subtype property declared verbatim; quiet foreground notification shown. | Play Console FGS declaration + demonstration video (PS-B05). |
| **Battery Optimization Exemption** (`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`) | Optional user-initiated prompt on `SetupPage` to prevent OEM Doze kills of missed-call alarms. | **ELIGIBLE WITH JUSTIFICATION** | Never auto-invoked silently; user taps row to open Android system dialog. | Play Console justification (PS-B05). |
| **User Data & Privacy Policy** | Local-first `autoreply.db`, `allowBackup="false"`, AES-256-GCM backups, zero Firebase/ads/analytics. Optional WhatsApp bridge/Linked Device. | **COMPLIANT (App-Side)** | Added `PrivacyPolicyPage` (`Settings › Privacy policy`), `SetupPage` prominent disclosure, and `OpenSourceLicensesPage`. | Host `PRIVACY_POLICY_DRAFT.md` at public HTTPS URL (PS-B03) + complete Data Safety form (PS-B06). |
| **Account & Data Deletion** | No user accounts exist. History cleared via `Log › Clear`, 90-day default retention, WhatsApp unlinking removes session credentials, uninstall removes DB. | **COMPLIANT** | Documented in `PrivacyPolicyPage` and `docs/PRIVACY.md`. | Confirm "No account required" in Play Console App Content. |
| **Notifications (`POST_NOTIFICATIONS`)** | Runtime permission requested on Android 13+; quiet watcher status, delivery failures, optional daily summary. Lock-screen redaction option. | **COMPLIANT** | Implemented with `VISIBILITY_PRIVATE` toggle (`Hide details on lock screen`). | None. |
| **Third-Party Messaging Integrations** | Unofficial WhatsApp Web bridge (`Baileys`) and embedded `whatsmeow` (`wanative.aar`). Explicit consent required before linking. | **USER-DISCLOSED RISK** | Disclosed in `SetupPage`, `whatsapp_link_page.dart`, and `PrivacyPolicyPage`. | Ensure Play store listing makes no claim of official WhatsApp affiliation. |
| **Deceptive Behavior / Cloaking** | No `isAccessibilityTool` spoofing, no hiding Accessibility from banking apps, no root/Shizuku/hidden APIs. | **COMPLIANT** | Verified in `whatsapp_automation.xml` and source scan. | None. |

## 2. Target API & Technical Compliance

- `targetSdkVersion = 36` (Android 16) — meets and exceeds Play's mandatory target API requirement.
- `minSdkVersion = 26` (Android 8.0) — supports notification channels, adaptive icons, and Quick Settings tiles.
- 64-bit native libraries (`arm64-v8a`, `x86_64`) included and **16 KB page-size aligned**.
- `usesCleartextTraffic="false"` and strict `network_security_config.xml` (system CAs only in release).
- Zero Firebase, advertising, or analytics SDKs.
