# ReplyX Closed Beta Test Plan (Report M)

## 1. Release Candidate Readiness Scope
- **Classification**: **Ready for Closed Beta** (Dev/QA-signed release candidate until production keystore `app/android/key.properties` is provisioned).
- **Primary Test Artifact**: Per-ABI APK (`ReplyX.apk` / `ReplyX-arm64-v8a.apk`, `versionCode=2003`, `versionName=1.0.2`), verified against matching `.sha256` checksum.

## 2. Target Device & Carrier Matrix

| Cohort | OS Version | OEM / Model Category | Telephony / SIM Profile | Focus Area |
|---|---|---|---|---|
| Stock / Pixel | Android 14–16 | Pixel / Nothing / Motorola | Single-SIM + eSIM | Exact-alarm grant UX (`SCHEDULE_EXACT_ALARM`), Doze survival |
| Aggressive Chinese OEMs | Android 13–16 | Xiaomi / Redmi / POCO (MIUI/HyperOS), Vivo / iQOO (`V2403` verified install), OPPO / Realme / OnePlus | Dual-SIM (1 active + 1 empty, and dual active) | Autostart, Recents lock, `SIM_MATCH_INCOMING` routing, CallLog `PHONE_ACCOUNT_ID` |
| Samsung One UI | Android 13–16 | Galaxy S / A series | Single-SIM / eSIM | Sleeping / Deep sleeping app exemption preservation |
| International Roaming | Android 10–16 | Mixed | Cross-country SIM ISO vs caller country | `PhoneNumbers` SIM/network country auto-detect, Italian `0` trunk, NANP/EU/IN numbers |

## 3. Beta Acceptance Test Scenarios

1. **Fresh Install & Onboarding**: Install clean APK; confirm permissions explainers, battery optimization prompt, OEM-specific steps, and setup completion gate.
2. **Existing Upgrade & Migration**: Upgrade over v1/v2/v3/v4 DB without uninstalling; confirm rules, templates, call logs, and settings survive intact (`legacyCountryWarning` banner shown if inherited `+90` on non-TR SIM).
3. **Standard & Delayed Replies**: Miss a call from an authorized test device (immediate = 0s, rule delay = 60s); confirm CallLog accuracy, rule explanation, and SMS reception on sender device.
4. **Multipart & Non-ASCII SMS**: Trigger an automated reply containing >160 GSM-7 chars or Unicode emoji/accented script; confirm per-part progress (`submitted` -> `sent` -> `delivered`) and confirm partial failure does NOT duplicate already-sent prefix parts.
5. **Cancellation Semantics**:
   - Place outgoing call back before delayed alarm fires -> confirm reply cancelled (`you called them back`).
   - Receive second answered call (`RINGING -> OFFHOOK -> IDLE`) -> cancelled.
   - Rejected call -> silent by default; replies only when `reply_on_rejected` is enabled.
   - Emergency (`911`/`112`/`100`/`108`), short code, withheld/restricted caller ID, toll-free/premium -> blocked.
6. **Concurrent & Edge Conditions**: Call waiting while on an active call; two rapid distinct callers; reboot and timezone shift with pending scheduled reply (confirm per-rule `dispatch_due_at` and expired reply cancellation).
7. **24h / 48h / 72h Endurance**: Leave Watchdog running over 72h with periodic test missed calls; inspect Android Battery stats (`adb shell dumpsys batterystats cc.ubermensch.ctm`), PSS memory stability, and zero crashes/ANRs.
8. **AES-256-GCM Encrypted Backup & Restore**: Export passphrase-encrypted backup, tamper 1 byte -> confirm rejection, restore valid backup -> confirm all rules/numbers/settings restored and `bridge_*` untouched.

## 4. Release-Blocking Defect Classifications
- **P0 Blocker**: Any auto-reply sent to wrong recipient, emergency/short-code/withheld number, duplicate SMS on single missed call, crash/ANR in `PhoneStateReceiver`/`WatchdogService`, or data loss on DB upgrade.
- **P1 Critical**: Silent missed-call drop when all permissions/battery exemptions are granted, callback cancellation failure, broken APK upgrade signature/data loss.
- **P2 Major**: Visual overflow at 200% font scale, unreadable contrast, inaccurate operational readiness status banner.

## 5. Privacy-Conscious Feedback & Bug-Report Template
Collect diagnostics ONLY via **Settings > Privacy & Backup > Copy redacted diagnostics** (never request unredacted CallLog exports, raw SMS message bodies, or backup passphrases):

```text
App Version: (e.g. 1.0.2 / 2003)
Device / OS: (from Diagnostics JSON -> manufacturer, model, android, sdkInt)
Scenario: (e.g. Dual-SIM missed call with 60s rule delay)
Operational State: (Master enabled? Paused? Exact alarms? Battery unrestricted?)
Steps to Reproduce:
1.
2.
Expected Behavior:
Actual Behavior:
Redacted Diagnostics JSON: <paste output of Copy redacted diagnostics>
```

## 6. Reproducible ADB Physical-Device Endurance Script
```powershell
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
& $adb dumpsys batterystats --reset
# Run 24h / 48h / 72h closed-beta usage on physical device, then collect:
& $adb shell dumpsys batterystats cc.ubermensch.ctm
& $adb shell dumpsys meminfo cc.ubermensch.ctm
& $adb shell dumpsys activity services cc.ubermensch.ctm
& $adb logcat -d -t 200 *:E | Select-String "ctm|Watchdog|ReplyX"
```
