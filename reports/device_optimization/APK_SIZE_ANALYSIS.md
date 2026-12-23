# ReplyX — APK & Android App Bundle Size Analysis

Date: 2026-12-23
Baseline: `releases/build-v1.0.1/` (commit `3beca45`)
Optimized: `app/build/app/outputs/` (`v1.0.1+2`)

## 1. Before-and-After Byte Comparison

| Artifact | Baseline (bytes) | Optimized (bytes) | Saved (bytes) | Change |
|---|---:|---:|---:|---:|
| Android App Bundle (`app-release.aab`, `SYMBOL_TABLE`) | `89,352,501` | `88,842,040` | `510,461` | **-0.57%** |
| Universal APK (`app-release.apk`) | `107,024,463` | `106,501,530` | `522,933` | **-0.49%** |
| ARM64 Split APK (`app-arm64-v8a-release.apk`) | `36,908,622` | `36,385,691` | `522,931` | **-1.42%** |
| ARMv7 Split APK (`app-armeabi-v7a-release.apk`) | `33,901,335` | `33,378,394` | `522,941` | **-1.54%** |
| x86_64 Split APK (`app-x86_64-release.apk`) | `39,308,450` | `38,785,503` | `522,947` | **-1.33%** |
| Est. Play Download (`arm64-v8a` compressed sum excl. `BUNDLE-METADATA`) | `15,136,498` | `14,616,091` | `520,407` | **-3.44%** |
| Bundled `Inter` fonts (uncompressed) | `1,373,860` | `292,492` | `1,081,368` | **-78.71%** |
| Bundled `Inter` fonts (compressed) | `671,533` | `148,818` | `522,715` | **-77.84%** |
| `icon_256.png` | `10,658` | `10,436` | `222` | **-2.08%** |
| `CupertinoIcons.ttf` (tree-shaken) | `17,248` (`257,628` raw) | `17,248` | `0` (`-93.3%` vs raw) | Optimal |

## 2. Why Native Libraries Dominate the Remainder
Inside the optimized `arm64-v8a` APK (`36.39 MB`):
- `libgojni.so` (`wanative.aar` / Go `whatsmeow`): `19,492,288` bytes (**53.6%**, stored uncompressed for 16 KB page-size alignment; `.gopclntab` is `6.7 MB` and required by Go runtime).
- `libflutter.so` (Flutter engine): `11,581,856` bytes (**31.8%**).
- `libapp.so` (Dart AOT): `4,260,752` bytes (**11.7%**).
- **All remaining app code, fonts, icons, `libphonenumber` metadata, and resources combined**: only **`~1.05 MB` (2.9% of APK)** — down **`-33.2%`** from `~1.57 MB`!

## 3. `debugSymbolLevel` Experiment
- Tested `ndk { debugSymbolLevel = "NONE" }`: reduced raw Gradle AAB from `89,352,501` → **`43,217,706` bytes (`41.22 MB`, `-51.6%`)** because `BUNDLE-METADATA` dropped duplicated `.so.sym` blobs (including `libgojni.so.sym`).
- However, `flutter build appbundle` exited `1` (`Release app bundle failed to strip debug symbols from native libraries.`).
- Adopted **`ndk { debugSymbolLevel = "SYMBOL_TABLE" }`** so `flutter build appbundle` passes (`exit 0`) and Play Console retains native crash symbolication. Note that Play Store never ships `BUNDLE-METADATA` to user devices, so estimated user download size is identical (`~13.94 MB`).

## 4. Packaging Decisions Preserved
- Kept `extractNativeLibs="false"` (mandatory for Android 15/16 16 KB page-size compatibility).
- Kept all three ABIs (`armeabi-v7a`, `arm64-v8a`, `x86_64`) for global low-end & modern device support.
- Kept R8 (`isMinifyEnabled=true`, `isShrinkResources=true`) and Dart `--obfuscate --split-debug-info`.
