# ReplyX — Optimization Known Limitations

Date: 2026-12-23

1. **No physical Android device attached** (`adb devices -l` empty): live cold/warm/hot startup (`am start -W`), CPU, RAM (`dumpsys meminfo`), GPU/frame timing (`dumpsys gfxinfo`), battery (`batterystats`), thermal temperature, network bytes, installed `du` size, and 1h–72h stress tests are **unmeasured** and not fabricated.
2. **Unmovable native library floor**: `libgojni.so` (`wanative.aar` / Go `whatsmeow`, `19.49 MB` arm64) and `libflutter.so` (`11.58 MB` arm64) account for **84.2%** of the baseline ARM64 APK and are stored uncompressed (`extractNativeLibs="false"`) for mandatory 16 KB page-size alignment. Reducing them further would require removing on-device WhatsApp Linked Devices or abandoning Flutter.
3. **Debug symbol trade-off**: Setting `ndk { debugSymbolLevel = "NONE" }` removes `46.1 MB` of duplicated `.so.sym` metadata from the AAB upload (`BUNDLE-METADATA`). Dart split debug symbols (`app/build/app/outputs/symbols/`) and R8 `mapping.txt` are retained outside the artifact for crash symbolication; native `libflutter.so` symbolication in Play Console requires separately uploading the previous/CI-generated symbol bundle.
4. **Font subset coverage**: `Inter` TTFs are subsetted to Basic Latin, Latin-1, Latin Extended-A, Punctuation, Currency (`₹`, `€`, `£`), Arrows, Math, and Box/Check symbols. Scripts outside those ranges (e.g., Devanagari, Tamil, Arabic, CJK) fall back to Android system fonts — identical to before because Inter never covered those scripts cleanly for regional Indic UI anyway.
5. **`bundletool` not installed locally**: Play Store download size estimates are computed directly from compressed AAB entry sums rather than `bundletool get-size total`.
