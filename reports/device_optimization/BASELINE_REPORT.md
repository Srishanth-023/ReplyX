# ReplyX — Device Performance & Size Baseline Report

Date: 2026-12-23
Baseline Commit: `3beca45` (`docs: add Play Store readiness reports and SBOM`)
Target Version: `1.0.1` (`versionCode: 2`), Package ID: `arm.sri.cbe`

---

## 1. Environment & Testing Limitations
- **Physical Android device**: **None connected** (`adb devices -l` returned empty list).
- **Host toolchain**: Flutter `3.44.5` (`stable`), Dart `3.12.2`, Gradle `9.3.1`, AGP `9.1.0`, Kotlin `2.4.0`, JDK `21.0.13.1+2`, NDK `llvm-readelf.exe`.
- **Build configuration**: Release mode with R8 (`isMinifyEnabled=true`, `isShrinkResources=true`), Dart `--obfuscate --split-debug-info`, `minSdk=26`, `targetSdk=36`, `extractNativeLibs=false`.

---

## 2. Baseline Artifact Sizes (Measured Byte-for-Byte from `releases/build-v1.0.1/`)

| Artifact | Baseline Size (bytes) | Size (MB) | Measurement Method |
|---|---:|---:|---|
| Universal APK (`ReplyX-v1.0.1.apk`) | `107,024,463` | `102.07` | File size & Python `zipfile` |
| ARM64 APK (`ReplyX-v1.0.1-arm64-v8a.apk`) | `36,908,622` | `35.20` | File size & Python `zipfile` |
| ARMv7 APK (`ReplyX-v1.0.1-armeabi-v7a.apk`) | `33,901,335` | `32.33` | File size & Python `zipfile` |
| x86_64 APK (`ReplyX-v1.0.1-x86_64.apk`) | `39,308,450` | `37.49` | File size & Python `zipfile` |
| Android App Bundle (`ReplyX-v1.0.1.aab`) | `89,352,501` | `85.21` | File size & Python `zipfile` |
| Estimated Play Download (`arm64-v8a`, compressed sum excl. `BUNDLE-METADATA`) | `~15,071,528` | `~14.37` | Sum of compressed AAB base entries for `arm64-v8a` |

### Baseline AAB Breakdown (`89,352,501` bytes)
| Bucket | Files | Uncompressed (bytes) | Compressed (bytes) | Share of AAB |
|---|---:|---:|---:|---:|
| `BUNDLE-METADATA` (`.so.sym`, mappings, metadata) | 15 | `129,880,886` | `46,109,740` | **51.6%** |
| `lib/x86_64` | 3 | `37,734,392` | `14,415,172` | 16.1% |
| `lib/arm64-v8a` | 3 | `35,334,896` | `13,773,512` | 15.4% |
| `lib/armeabi-v7a` | 3 | `32,328,564` | `13,496,401` | 15.1% |
| `flutter_assets/fonts` (`Inter` 4 static TTFs) | 4 | `1,373,860` | `671,533` | 0.8% |
| `dex` (`classes.dex`) | 1 | `754,544` | `352,259` | 0.4% |
| `libphonenumber_metadata` | 541 | `332,039` | `126,895` | 0.1% |
| `flutter_assets/other` (`NOTICES.Z`, manifests) | 6 | `144,065` | `111,157` | 0.1% |
| `other` | 46 | `262,338` | `73,206` | <0.1% |
| `res/` | 31 | `87,751` | `55,851` | <0.1% |
| `flutter_assets/assets` (`icon_256.png`) | 1 | `10,658` | `10,616` | <0.1% |
| `flutter_assets/packages` (`CupertinoIcons.ttf`) | 1 | `17,248` | `10,579` | <0.1% |
| `resources/pb` | 4 | `34,132` | `6,140` | <0.1% |

### Baseline ARM64 APK Breakdown (`36,908,622` bytes)
- `lib/arm64-v8a/libgojni.so`: `19,492,288` bytes (**52.8%**, stored uncompressed for 16 KB alignment)
- `lib/arm64-v8a/libflutter.so`: `11,581,856` bytes (**31.4%**)
- `lib/arm64-v8a/libapp.so`: `4,260,752` bytes (**11.5%**)
- `assets/flutter_assets/assets/fonts/Inter/*.ttf`: `1,373,860` uncomp / `671,533` comp (**50.9%** of all non-native APK bytes!)
- `classes.dex`: `754,544` uncomp / `352,259` comp
- `libphonenumber` metadata (541 files): `332,039` uncomp / `126,895` comp

---

## 3. Baseline Host Benchmark (`performance_benchmark_test.dart`)
- `startupMs=1263`, `startupCalls={bootstrap: 1, takeInitialRoute: 1}`
- `toggleCalls={setPause: 1}`
- `logScrollMs=1465`, `typingMs=104`
- `describeCallsPlain=0`, `backdropFilters=1`

## 4. Unmeasured Physical-Device Baselines
Because no Android device was connected (`adb devices` empty):
- Installed app size, app data/cache size, cold/warm/hot startup (`am start -W`), idle/active CPU, RAM, GPU utilization, frame jank percentage, battery consumption, thermal behavior, network bandwidth, live automation latency, and widget tap latency are **unavailable** and not estimated.
