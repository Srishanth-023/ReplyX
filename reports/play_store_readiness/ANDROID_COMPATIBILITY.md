# ReplyX — Android SDK & Platform Compatibility Report

Date: 2026-12-23
Package ID: `arm.sri.cbe` · Version: `1.0.1` (`versionCode: 2`)

## 1. SDK & Build Toolchain

| Setting | Value | Compliance |
|---|---|---|
| `minSdkVersion` | `26` (Android 8.0) | Cleanly supports notification channels, adaptive icons, and Quick Settings tiles. |
| `targetSdkVersion` | `36` (Android 16) | Meets current Google Play target API requirements. |
| `compileSdkVersion` | `36` | Matches Flutter `3.44.5` toolchain. |
| `Flutter` / `Dart` | `3.44.5` (`stable`) / `3.12.2` | Up-to-date stable release. |
| `Gradle` | `9.3.1` | Current Gradle wrapper. |
| `AGP` | `9.1.0` | Compatible with SDK 36 & JDK 21 (`android.newDsl=false`, `android.builtInKotlin=false`). |
| `Kotlin` | `2.4.0` (`jvmTarget=17`) | Modern Kotlin toolchain. |
| `JDK` | `21.0.13.1+2` | Required for AGP 9 / Gradle 9. |
| `extractNativeLibs` | `false` | Required for uncompressed 16 KB aligned `.so` loading. |
| `enableOnBackInvokedCallback` | `true` | Predictive back gesture support (Android 13–16). |

## 2. ABI Coverage & 16 KB ELF Page-Size Alignment

Inspected directly inside `app-release.aab` using Android NDK `llvm-readelf.exe`:

| ABI | `libapp.so` | `libflutter.so` | `libgojni.so` | Status |
|---|---|---|---|---|
| `arm64-v8a` (64-bit) | `0x10000` (64 KB) | `0x10000` (64 KB) | `0x4000` (16 KB) | **PASS** |
| `x86_64` (64-bit) | `0x10000` (64 KB) | `0x10000` (64 KB) | `0x4000` (16 KB) | **PASS** |
| `armeabi-v7a` (32-bit) | `0x4000` (16 KB) | `0x10000` (64 KB) | `0x1000` (4 KB) | Acceptable (32-bit ABI) |

*(Final rebuilt AAB alignment re-verified in `APP_BUNDLE_VALIDATION.md`.)*

## 3. Adaptive Icon, Splash & Android System Surface Readiness
- **Adaptive Launcher Icon**: `mipmap-anydpi-v26/ic_launcher.xml` includes `<background>`, `<foreground>`, and `<monochrome>` layers.
- **Legacy Icons**: Density mipmaps present across `mdpi`–`xxxhdpi`.
- **Notification Icons**: Monochrome `ic_stat_autoreply.png` present across `mdpi`–`xxxhdpi`.
- **Launch / Splash Theme**: Light (`#FFF2F2F2` in `values/styles.xml`) and dark (black in `values-night/styles.xml`).
- **Home Screen Widgets**: `ReplyXWidgetProvider` (adaptive compact/medium/expanded) and `ReplyXModeWidgetProvider`.
- **Quick Settings Tile**: Unified `ReplyXTileService` (`BIND_QUICK_SETTINGS_TILE`).
- **Hardware Feature**: `android.hardware.telephony` marked `required="false"`.
