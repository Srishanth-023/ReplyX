# ReplyX — Low-End Device Optimization Verification

Date: 2026-12-23

## 1. Resource Caps & Low-RAM Design Verified
- **Memory-bounded SQLite**: Page cache capped at ~`4 MiB` (`PRAGMA cache_size = -4000`).
- **Shared idle-expiring thread pools (`AppExecutors.kt`)**: Core pool size `0`, `allowCoreThreadTimeOut(true)`, `15s` idle expiry (`io` max 3 threads, `ui` max 2 threads) — **0 idle resident worker threads** when inactive.
- **Serialized dispatch without permanent threads**: `SerialExecutor` reuses `AppExecutors.io`.
- **No permanent Flutter engine in background**: Widgets (`ReplyXWidgetProvider`, `ReplyXModeWidgetProvider`), Quick Settings tile (`ReplyXTileService`), and receivers run natively in Kotlin without booting Dart.
- **Lightweight rendering**: `GlassContainer` avoids `BackdropFilter` over scrollable lists; `LogPage` paginates at `100` entries.
- **Smaller font & asset footprint**: Subsetted `Inter` (`292 KB` vs `1.37 MB` uncompressed) lowers asset decode memory and I/O on entry-level flash storage.
- **Architecture support**: Keeps `armeabi-v7a`, `arm64-v8a`, and `x86_64` — supports both 32-bit entry-level phones and modern 64-bit devices.

## 2. Physical Device Matrix Status
No physical devices across 2–3 GB, 4 GB, 6–8 GB, or 12+ GB RAM tiers were attached during this session (`adb devices` empty); physical low-RAM testing remains unverified.
