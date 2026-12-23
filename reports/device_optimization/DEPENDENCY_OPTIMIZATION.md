# ReplyX — Dependency Footprint Optimization Report

Date: 2026-12-23

## 1. Flutter / Dart Dependencies (`app/pubspec.yaml`)

| Package | Scope | Size / Role | Action |
|---|---|---|---|
| `flutter` | runtime | Core framework SDK | Kept (required). |
| `cupertino_icons: ^1.0.8` | runtime | Tree-shaken `CupertinoIcons.ttf`: `257,628` → `17,248` bytes (`-93.3%`, `10,579` comp) | Kept (optimal). |
| `flutter_test` | dev | Test harness only (not packaged) | Kept. |
| `flutter_lints: ^6.0.0` | dev | Static analysis only (not packaged) | Kept. |

Zero unnecessary third-party Dart runtime packages exist.

## 2. Native Android Dependencies (`app/android/app/build.gradle.kts`)

| Dependency | Scope | Measured Contribution | Action |
|---|---|---|---|
| `libs/wanative.aar` (`whatsmeow` Go/gomobile) | runtime | `30.0 MB` AAR → `libgojni.so` `19.49 MB` (arm64), `19.27 MB` (armv7), `20.48 MB` (x86_64) | **Kept** — required for optional on-device WhatsApp Linked Devices. ELF inspection confirmed no `.debug_*` or `.symtab` sections (`.gopclntab` is `6.7 MB`, required by Go runtime). |
| `com.googlecode.libphonenumber:libphonenumber:9.0.45` | runtime | `332 KB` uncomp / `127 KB` comp metadata across 541 files | **Kept** — required for international E.164 normalization & emergency/short-number safety. |
| `junit:junit:4.13.2` | test | Not shipped | Kept. |
| `org.robolectric:robolectric:4.18.1` | test | Not shipped | Kept. |

## 3. Firebase Dependencies
**Zero Firebase SDKs** exist in `app/pubspec.yaml`, `app/android/`, or `server/package.json`. Zero Firebase footprint.

## 4. Unused Local Assets / Repo Artifacts
- `app/assets/fonts/OFL-Roboto.txt` (`4,394` bytes, tracked leftover from removed Roboto font) — **Removed** via `git rm`.
- `app/assets/fonts/Google_Sans/` (`8.45 MB`) and `app/assets/fonts/Audiowide/` (`52 KB`) are **not** referenced in `pubspec.yaml` and **not** tracked in git (gitignored local folders), so they add **0 bytes** to APK/AAB. Left untouched on disk to preserve user's local workspace files.
