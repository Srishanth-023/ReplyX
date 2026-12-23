# ReplyX — Optimization Regression Verification Report

Date: 2026-12-23

## 1. Automated Verification Matrix

| Check | Command | Result |
|---|---|---|
| **Dart Formatting** | `dart format --output=none --set-exit-if-changed lib test` | **PASS** (`38` files, `0` changed) |
| **Flutter Static Analysis** | `flutter analyze` | **PASS** (`No issues found!`) |
| **Flutter Unit, Widget & Golden Tests** | `flutter test --reporter expanded` | **PASS** (`33 / 33`, incl. pixel-identical `tutorial_welcome_dark.png`) |
| **Kotlin JVM / Robolectric Tests** | `.\gradlew.bat testDebugUnitTest --offline --no-daemon` | **PASS** (`46 / 46` across `15` suites, `0` failures, `0` errors) |
| **AAB Release Build** | `flutter build appbundle --release --obfuscate --split-debug-info=...` | **PASS** (`88,842,040` bytes) |
| **Universal & Split-ABI APK Builds** | `flutter build apk --release [--split-per-abi] --obfuscate ...` | **PASS** (`106.5` / `36.4` / `33.4` / `38.8` MB) |
| **APK Signatures** | `apksigner verify --verbose` (ARM64 + Universal) | **PASS** (`Verifies`, v2 + v3) |

## 2. Regression Caught & Fixed During Optimization
- **Golden Test Regression (`tutorial_welcome_dark.png`)**: Initial `pyftsubset --no-hinting` caused a `21 px` (`0.00%`) rasterization diff. Fixed by re-subsetting with `--hinting` preserved; golden test now passes with `0 px` diff.
- **Duplicate `onDestroy()` in `WatchdogService.kt`**: Caught immediately by Kotlin compilation; merged into the existing `onDestroy()` with `synchronized(this)` guard.
- **Flutter CLI `debugSymbolLevel = "NONE"` post-check**: Caught immediately by `flutter build appbundle`; switched to `debugSymbolLevel = "SYMBOL_TABLE"` so builds pass cleanly.

## 3. Preserved Functional Boundaries
Zero regressions in missed-call detection, SMS replies, WhatsApp transports (bridge/local/on-screen), rule engine, scheduling, callback cancellation, Quick Access Settings, home screen widgets, tutorial spotlight/sandbox, privacy policy, licenses, and signing security.
