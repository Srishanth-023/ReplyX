# ReplyX — Release Blockers

Date: 2026-12-23
Target Version: `1.0.1` (`versionCode: 2`)
Package ID: `arm.sri.cbe`

---

## P0 — Critical Play Store Release Blockers

| ID | Blocker | Affected Component / Policy | Status | Resolution Path |
|---|---|---|---|---|
| **PS-B01** | Non-disability `AccessibilityService` (`WhatsAppAutomationService`) | `BIND_ACCESSIBILITY_SERVICE`, `res/xml/whatsapp_automation.xml` — Google Play Accessibility API Policy | **OPEN (Policy Blocker)** | Play Store prohibits Accessibility API usage solely to automate actions in third-party apps (tapping Send in WhatsApp) unless the app is a qualifying disability tool. Options: (a) ship a Play flavor without `WhatsAppAutomationService` and rely on SMS / Server Bridge / Linked Devices, or (b) distribute the on-screen automation build outside Play Store. |
| **PS-B02** | Restricted SMS & Call Log Permissions (`SEND_SMS`, `READ_CALL_LOG`, `READ_PHONE_STATE`, `ANSWER_PHONE_CALLS`) | `AndroidManifest.xml` — Google Play SMS & Call Log Permissions Policy | **OPEN (Approval Gate)** | ReplyX is not the device's default Phone/Dialer or SMS handler. Submitting requires Play Console Permissions Declaration approval for a core-functionality exception (missed-call auto-reply). Approval is **not guaranteed** and cannot be assumed from build success. |

## P1 — High-Priority Release Blockers / Console Prerequisites

| ID | Blocker | Affected Area | Status | Resolution Path |
|---|---|---|---|---|
| **PS-B03** | Publicly hosted HTTPS Privacy Policy URL | Google Play Console Store Listing & Data Safety | **OPEN (External)** | Host `reports/play_store_readiness/PRIVACY_POLICY_DRAFT.md` at a stable HTTPS URL and register it in Play Console. (In-app screen `PrivacyPolicyPage` is implemented.) |
| **PS-B04** | Physical-device end-to-end verification | Real SIM / dual-SIM missed call, carrier SMS, Doze/OEM kill, TalkBack, 16 KB page-size runtime | **OPEN (Hardware Unavailable)** | Run QA checklist on at least one physical Android 12–16 device (ideally dual-SIM + OEM aggressive battery manager) before public rollout. |
| **PS-B05** | Play Console `FOREGROUND_SERVICE_SPECIAL_USE` & `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` declarations | `WatchdogService` (`specialUse`), battery exemption prompt | **OPEN (External)** | Submit written justification and short demo video in Play Console showing why `specialUse` and battery exemption are required for reliable missed-call auto-replies. |
| **PS-B06** | Google Play Data Safety Form & App Content declarations | Play Console | **OPEN (External)** | Complete Data Safety form matching `DATA_SAFETY_INVENTORY.md` (disclosing optional WhatsApp bridge transmission when user opts in). |
| **PS-B07** | Play App Signing enrollment & keystore backup | Release keystore `app/android/replyx-release.jks` | **OPEN (External)** | Enroll in Play App Signing during Play Console upload and store an offline encrypted backup of `replyx-release.jks` and `key.properties` credentials. |

## P2 — Non-Critical Improvements

| ID | Item | Notes |
|---|---|---|
| **PS-N01** | `bundletool` local validation unavailable | `bundletool` JAR is not installed on this build host. AAB validated via `jarsigner`, ZIP/manifest inspection, and NDK `llvm-readelf` ELF checks; run `bundletool validate` in CI or before Play upload. |
| **PS-N02** | `armeabi-v7a` `libgojni.so` 4 KB segment alignment | 32-bit ARM (`armeabi-v7a`) uses `0x1000` (4 KB). Google Play's 16 KB page-size requirement targets 64-bit ABIs (`arm64-v8a` and `x86_64`), both of which pass (`0x4000` / `0x10000`). |
| **PS-N03** | Unofficial WhatsApp protocol risk | `BridgeClient` (Baileys `6.7.24`) and `wanative.aar` (whatsmeow) use unofficial WhatsApp Web protocols; accounts may face throttling or bans. Disclosed in-app and in Play documentation. |

## P3 — Future Enhancements

- Separate Gradle product flavor (`play` vs `direct`) stripping `WhatsAppAutomationService` and `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` if needed for Play approval.
- Add `android:localeConfig` for multi-language Play listings once localized strings are translated.
- Replace bundled `wanative.aar` (~19.5 MB uncompressed per ABI) with dynamic feature or optional build flavor if smaller install size is prioritized.
