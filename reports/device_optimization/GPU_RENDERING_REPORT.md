# ReplyX — GPU, UI Rendering & Animation Optimization Report

Date: 2026-12-23

## 1. Rendering Architecture Verified
- **`GlassContainer` (`app/lib/widgets.dart`)**: Uses subtle monochrome linear gradient + border with **zero** `BackdropFilter` blur layers over scrollable content.
- **`TutorialSpotlightPainter` (`app/lib/features/tutorial/tutorial_spotlight_painter.dart`)**: Single `PathFillType.evenOdd` pass with zero `saveLayer` and zero offscreen blur overhead; preserves synchronized spotlight and explanation card transitions.
- **`LogPage` (`app/lib/pages/log_page.dart`)**: Paginated lazy loading (`_pageSize = 100`) with `180 ms` search debounce.
- **`performance_benchmark_test.dart`**: Confirms `backdropFilters=1` across the tested app tree and `describeCallsPlain=0`.
- **No continuous background animations**: Animations run only during interactive transitions and active tutorial steps.
- **No `Opacity(` or `IntrinsicHeight`/`IntrinsicWidth` hotspots** found in `app/lib/` scan.

## 2. Font Rasterization Efficiency
- Subsetting `Inter_18pt-*.ttf` (`1.37 MB` → `292 KB`) lowers glyph atlas / font table memory while keeping full kerning, ligatures, and tabular numerals (`tnum`).

## 3. Device Frame-Timing Limitation
Live 60 Hz / 90 Hz / 120 Hz `dumpsys gfxinfo` frame-time percentiles and GPU utilization require physical hardware (`adb devices` empty).
