# ReplyX — Before-and-After Benchmark Comparison

Date: 2026-12-23
Version: `1.0.1` (`versionCode: 2`), Package ID: `arm.sri.cbe`

| Metric | Baseline | Optimized | Improvement | Status |
|---|---:|---:|---:|---|
| Universal APK size | `107,024,463` B (`102.07 MB`) | `106,501,530` B (`101.57 MB`) | **`-522,933` B (`-0.49%`)** | Measured |
| ARM64 APK size | `36,908,622` B (`35.20 MB`) | `36,385,691` B (`34.70 MB`) | **`-522,931` B (`-1.42%`)** | Measured |
| ARMv7 APK size | `33,901,335` B (`32.33 MB`) | `33,378,394` B (`31.83 MB`) | **`-522,941` B (`-1.54%`)** | Measured |
| x86_64 APK size | `39,308,450` B (`37.49 MB`) | `38,785,503` B (`36.99 MB`) | **`-522,947` B (`-1.33%`)** | Measured |
| AAB size (`SYMBOL_TABLE`) | `89,352,501` B (`85.21 MB`) | `88,842,040` B (`84.73 MB`) | **`-510,461` B (`-0.57%`)** | Measured |
| Est. Play download (`arm64-v8a`) | `15,136,498` B (`14.44 MB`) | `14,616,091` B (`13.94 MB`) | **`-520,407` B (`-3.44%`)** | Computed from AAB |
| Bundled `Inter` fonts (uncomp) | `1,373,860` B | `292,492` B | **`-1,081,368` B (`-78.71%`)** | Measured |
| Bundled `Inter` fonts (comp) | `671,533` B | `148,818` B | **`-522,715` B (`-77.84%`)** | Measured |
| Host widget test `startupMs` | `1263` ms | `724` ms | Host timing (variable) | Host harness only |
| Host widget test `startupCalls` | `{bootstrap: 1, takeInitialRoute: 1}` | `{bootstrap: 1, takeInitialRoute: 1}` | Preserved optimal | Measured |
| Host widget test `backdropFilters` | `1` | `1` | Preserved optimal | Measured |
| Installed size / data / cache | Unavailable | Unavailable | N/A | No device attached |
| Cold / warm / hot device startup | Unavailable | Unavailable | N/A | No device attached |
| Idle / active CPU & RAM | Unavailable | Unavailable | N/A | No device attached |
| GPU / UI frame timing & jank % | Unavailable | Unavailable | N/A | No device attached |
| Battery / thermal / network bytes | Unavailable | Unavailable | N/A | No device attached |
| Live automation / widget latency | Unavailable | Unavailable | N/A | No device attached |
