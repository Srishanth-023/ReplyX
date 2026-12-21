# ReplyX

Answers the calls you miss, so you don't have to.

When a call comes in on Android and goes unanswered, ReplyX correlates call-state transitions with the system Call Log, checks safety and cancellation conditions (callback detection, quiet hours, number lists, daily caps), evaluates deterministic priority rules, and sends your configured reply over SMS (with optional WhatsApp bridge support preserved for existing configurations).

Built by **Arunaw Rishe M**, **Srishanth PM**, and **Qiyas CC**. Distributed under the [MIT License](LICENSE).

---

## Architecture Overview

```text
┌─ Android App (arm.sri.cbe / "ReplyX", minSdk 26) ──────────────────┐
│  Flutter UI (Cupertino, Inter font, Dark/Light/System)                │
│      ↕ MethodChannel ("arm.sri.cbe/native", JSON)                   │
│  Kotlin Background Engine (owns autoreply.db v4, runs without UI)     │
│    · PhoneStateReceiver   RINGING/OFFHOOK/IDLE + CallLog correlation  │
│    · AlarmScheduler       Exact alarms (SCHEDULE_EXACT_ALARM) + expiry│
│    · Dispatcher           Atomic claim -> SafetyLimits -> Rules -> Tx │
│    · SmsSender / ResultRx Multipart SMS tracking (outbox_parts) & SIM │
│    · WatchdogService      Foreground service + pause/resume action    │
│    · ReplyXTileService    Quick Settings tile                         │
│    · Boot / TimeChangeRx  Direct-boot safe & clock/timezone recovery  │
│    · BridgeClient / WA    Preserved WhatsApp bridge & accessibility   │
└───────────────────────────────────────────────────────────────────────┘
                                  │ HTTPS (Bearer token, optional WA)
                                  ▼
┌─ Bridge Server (server/, Node >=20, Fastify, better-sqlite3) ─────────┐
│  https://ctm.ubermensch.cc (systemd: ctm-bridge.service behind nginx) │
└───────────────────────────────────────────────────────────────────────┘
```

For full component details, schema diagrams, and threading rules, see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/WIDGETS_AND_QUICK_ACCESS.md](docs/WIDGETS_AND_QUICK_ACCESS.md), and [docs/TUTORIAL_ARCHITECTURE.md](docs/TUTORIAL_ARCHITECTURE.md).

---

## Key Capabilities

- **International Phone Number Intelligence**: Auto-detects country calling codes from SIM ISO, network ISO, or device locale (with manual country override in Settings). Normalizes E.164 numbers, strips international/national prefixes accurately, blocks emergency numbers, short codes, premium-rate/toll-free destinations, and prevents cross-country suffix collisions.
- **Accurate Call Classification**: Distinguishes genuinely missed calls from intentionally rejected calls (`reply_on_rejected` off by default), answered calls, and call-waiting events using persistent `commit()` state and Call Log reconciliation.
- **Durable Multipart SMS Outbox**: Persists dispatch intent before transmission (`dispatch_uid`, `outbox_parts`), tracks per-part sent/delivered/failed states (`submitted`, `partially_sent`, `sent`, `partially_delivered`, `delivered`, `failed`), supports dual-SIM routing (including "Match incoming SIM"), and runs bounded retries only on safe transient radio errors (`NO_SERVICE`, `RADIO_OFF`).
- **Rule Engine & Simulator**: Supports Nth/range rules, day-of-week filters, overnight time windows, quiet-hour exceptions, specific caller numbers, per-rule delays, temporary pauses, dynamic placeholders (`{name}`, `{time}`, `{date}`, `{callback_time}`, `{reason}`, `{attempt}`), conflict detection, and a dry-run Rule Simulator.
- **Safety & Privacy Controls**: Daily per-caller and global SMS caps, callback follow-up tracking, lock-screen notification privacy, configurable history retention, JSON config backup/restore (excluding credentials), and PII-redacted diagnostics export.
- **Accessibility-Free Core & Payment App Compatibility**: Missed-call detection, native SMS, WhatsApp Server Bridge (Recommended), and Direct Linked Devices all operate without Android AccessibilityService—keeping Google Pay and UPI apps unrestricted. On-screen Accessibility automation is strictly optional and includes one-tap `disableSelf()` and Quick Settings tile controls; see [docs/PAYMENT_COMPATIBILITY.md](docs/PAYMENT_COMPATIBILITY.md).

---

## Building & Running

### Prerequisites
- Flutter `3.44.5` (Dart `3.12+`)
- Android SDK (compileSdk/targetSdk from Flutter toolchain, `minSdk 26`)
- JDK 21 (or JDK 17+)
- Node.js `>=20` (for `server/`)

### Tests & Static Analysis
```bash
cd app
flutter analyze
flutter test
cd android
./gradlew testDebugUnitTest
```

### Release Builds & Signing
Release builds require `app/android/key.properties` and a production keystore. **Production releases never silently fall back to debug signing.**

For local developer testing without a keystore, set `REPLYX_ALLOW_DEBUG_SIGNING=1` (handled automatically with a warning by `build.bat`):

```bash
cd app
# Production (with android/key.properties present):
flutter build apk --release --split-per-abi --split-debug-info=build/app/outputs/symbols

# Windows dev build + ABI-matched ADB install + SHA-256 verification:
..\build.bat
```

Output artifacts in `app/build/app/outputs/flutter-apk/`:
- `app-arm64-v8a-release.apk` (~15.8 MB, recommended for modern phones)
- `app-armeabi-v7a-release.apk` (~13.1 MB)
- `app-x86_64-release.apk` (~17.1 MB)
- `ReplyX.apk` + `ReplyX.apk.sha256` (generated by `build.bat`)

### Regenerating Icons
```bash
cd app && python3 tool/make_icons.py
```

---

## OEM Background Reliability

Android OEMs frequently restrict background receivers and alarms even when standard permissions are granted. ReplyX provides guided setup in **Settings > Phone > Permissions & background access** for:
- **Xiaomi / Redmi / POCO**: Autostart, Battery Saver (`No restrictions`), and locking in Recents.
- **Vivo / iQOO**: High background power usage, Autostart, and locking in Recents.
- **Samsung**: Unrestricted battery & exclusion from Sleeping / Deep sleeping apps.
- **OPPO / Realme / OnePlus**: Auto-launch & Allow background activity.

---

## Distribution & Known Limits

- **Android only**: iOS does not permit background missed-call detection or automated SMS sending.
- **Google Play Store**: Because ReplyX uses `SEND_SMS`, `READ_CALL_LOG`, and `READ_PHONE_STATE` without acting as the device's default SMS or dialer app, Play Store distribution is subject to Google Play restricted-permissions approval; primary distribution is direct APK sideloading with SHA-256 verification.
- **Carrier SMS charges**: SMS replies are sent through the device's SIM card and incur standard carrier messaging rates.
- **WhatsApp bridge**: Existing WhatsApp bridge (`server/`) and Accessibility automation (`WhatsAppAutomationService.kt`) remain preserved for compatibility; see [docs/SECURITY.md](docs/SECURITY.md) and [docs/PRIVACY.md](docs/PRIVACY.md) for data boundaries.
