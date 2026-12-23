# ReplyX — Known Limitations & Unverified Items

Date: 2026-12-23
Version: `1.0.1` (`versionCode: 2`)

## 1. Hardware & Live-Network Testing Gaps
No physical Android device or active SIM was attached during this audit (`adb devices` returned empty):
- Real carrier missed-call detection (`PhoneStateReceiver` + `CallLogReader`) under OEM ROMs (MIUI/HyperOS, ColorOS, FuntouchOS, OneUI) is **unverified on hardware**.
- Real carrier `SmsManager` transmission and multipart delivery tracking are **unverified on hardware**.
- Dual-SIM default/incoming SIM slot selection is **unverified on hardware**.
- Physical-device cold startup, RAM, CPU, battery drain, frame timing, and thermal measurements are **unavailable**.
- Real Android 16 (API 36) / 16 KB page-size kernel runtime execution is **unverified on hardware** (static ELF alignment verified).
- Real SQLite schema upgrade path from older installed builds (`v1`–`v11` → `v12`) is covered by unit tests only, not an in-place Play upgrade test.
- TalkBack screen-reader pass on physical hardware is **unverified**.

## 2. Tooling & External Limitations
- `bundletool` is not installed locally; AAB validation used `jarsigner`, ZIP/manifest checks, and NDK `llvm-readelf`.
- Hosted public HTTPS Privacy Policy URL and support contact email are external deliverables not created by this repository update.
- Play Console declarations (SMS/Call Log, Accessibility API, Foreground Service `specialUse`, Battery Optimization, Data Safety, Play App Signing) require manual submission.

## 3. Product & Protocol Limitations
- `BridgeClient` (Baileys) and `wanative.aar` (whatsmeow) use unofficial WhatsApp Web protocols and may be disrupted or restricted by WhatsApp.
- `armeabi-v7a` `libgojni.so` uses `0x1000` (4 KB) LOAD segment alignment (acceptable for 32-bit; 64-bit `arm64-v8a` and `x86_64` both pass 16 KB alignment).
- `wanative.aar` adds ~19.5 MB uncompressed (~6.7–7.2 MB compressed) per ABI inside the AAB.
- UI strings are currently English-only (`en`).
