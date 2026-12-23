# ReplyX — App Bundle & APK Validation Report

Date: 2026-12-23
Archive Path: `releases/1.0.1/`

## 1. Artifact Inventory & Checksums

| Artifact | Size (bytes) | Size (MB) | SHA-256 |
|---|---:|---:|---|
| `ReplyX-release.aab` | `89,352,501` | `85.2` | `74a17c6ef58f1ce4fb38b0af06e23ac80a67958f36655b5ddae8588d88ac1f71` |
| `ReplyX-release.apk` | `107,024,463` | `102.1` | `a6d27cc3fdecd5a846754e0ba17a0a3e3bd7b4bf885620939ff81d4fcf0d1eb4` |

*(Previous archive `releases/build-v1.0.0/` preserved untouched.)*

## 2. Signature Verification

### APK (`apksigner verify --verbose --print-certs`)
- **Result:** `Verifies`
- **v1 (JAR):** `false`
- **v2 (APK Signature Scheme v2):** `true`
- **v3 (APK Signature Scheme v3):** `true`
- **Signer DN:** `CN=ReplyX, O=ReplyX, C=IN`
- **Key:** RSA 2048-bit
- **SHA-256:** `7dd655186c63002cfec5d678671a64d0c858bab37407f3d5ad0de4805904d214`
- **SHA-1:** `56ae01ea8de9163b89a83d895864d71cd665f7ad`

### AAB (`jarsigner -verify`)
- **Result:** `jar verified.`
- **Structure:** `659` entries; `base/manifest/AndroidManifest.xml` present.
- **Note:** Standard AGP bundle warnings regarding self-signed certificate (no timestamp) and `JarInputStream` vs `JarFile` manifest ordering.

## 3. Native Library & 16 KB ELF Page-Size Alignment (Verified Inside `ReplyX-release.aab`)

| Library | Uncompressed (bytes) | Compressed (bytes) | `LOAD` Segment Alignment | 16 KB Result |
|---|---:|---:|---|---|
| `base/lib/arm64-v8a/libapp.so` | `4,260,752` | `1,628,670` | `0x10000` (64 KB) | **PASS** |
| `base/lib/arm64-v8a/libflutter.so` | `11,581,856` | `5,409,726` | `0x10000` (64 KB) | **PASS** |
| `base/lib/arm64-v8a/libgojni.so` | `19,492,288` | `6,735,116` | `0x4000` (16 KB) | **PASS** |
| `base/lib/x86_64/libapp.so` | `4,391,824` | `1,648,027` | `0x10000` (64 KB) | **PASS** |
| `base/lib/x86_64/libflutter.so` | `12,859,464` | `5,553,062` | `0x10000` (64 KB) | **PASS** |
| `base/lib/x86_64/libgojni.so` | `20,483,104` | `7,214,083` | `0x4000` (16 KB) | **PASS** |
| `base/lib/armeabi-v7a/libapp.so` | `4,604,492` | `1,781,142` | `0x4000` (16 KB) | **PASS** |
| `base/lib/armeabi-v7a/libflutter.so` | `8,453,804` | `4,675,116` | `0x10000` (64 KB) | **PASS** |
| `base/lib/armeabi-v7a/libgojni.so` | `19,270,268` | `7,040,143` | `0x1000` (4 KB) | 32-bit ABI (acceptable) |

## 4. Font & Shrinking Output
- `CupertinoIcons.ttf` tree-shaken: `257,628` → `17,248` bytes (`93.3%` reduction).
- R8 code shrinking, resource shrinking, and Dart `--obfuscate` enabled.
- `bundletool` is **not** installed locally; run `bundletool validate --bundle=releases/1.0.1/ReplyX-release.aab` in CI or prior to Play Console upload.
