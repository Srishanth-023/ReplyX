# ReplyX — Asset, Image & Font Optimization Report

Date: 2026-12-23

## 1. Custom Font Subsetting (`Inter_18pt-*.ttf`)
Used `pyftsubset.exe` preserving kerning, ligatures, tabular numbers, optical metrics, and layout features (`kern,liga,calt,tnum,lnum,ccmp,locl,mark,mkmk`). Unicode ranges retained:
- Basic Latin (`U+0020–007E`), Latin-1 Supplement (`U+00A0–00FF`), Latin Extended-A (`U+0100–017F`)
- General Punctuation (`U+2000–206F`), Currency (`U+20A0–20CF`, incl. `₹`, `€`, `£`), Letterlike (`U+2100–214F`)
- Arrows (`U+2190–21FF`), Math (`U+2200–22FF`), Box Drawing (`U+2500–257F`), Geometric (`U+25A0–25FF`), Checkmarks (`U+2713–2714`), Bullet (`U+2022`), Ellipsis (`U+2026`)

| Font File | Baseline (bytes) | Optimized (bytes) | Reduction |
|---|---:|---:|---:|
| `Inter_18pt-Regular.ttf` | `342,680` | `73,028` | **-78.7%** |
| `Inter_18pt-Medium.ttf` | `343,200` | `73,036` | **-78.7%** |
| `Inter_18pt-SemiBold.ttf` | `343,828` | `73,180` | **-78.7%** |
| `Inter_18pt-Bold.ttf` | `344,152` | `73,248` | **-78.7%** |
| **Total (uncompressed)** | **`1,373,860`** | **`292,492`** | **-78.7% (`-1,081,368` B)** |

Preserved TrueType hinting (`--hinting`) after golden visual regression test caught a 21 px difference with `--no-hinting`; re-verified pixel-identical golden pass (`tutorial_welcome_dark.png`).

## 2. Image & Icon Optimization
| Asset | Baseline (bytes) | Optimized (bytes) | Method |
|---|---:|---:|---|
| `app/assets/brand/icon_256.png` | `10,658` | `10,436` | Lossless Pillow (`optimize=True, compress_level=9`), verified pixel-identical (`ImageChops.difference == None`). |
| `CupertinoIcons.ttf` | `257,628` | `17,248` | Flutter icon tree-shaking (`-93.3%`). |
| `app/assets/fonts/OFL-Roboto.txt` | `4,394` | `0` (removed) | Unused tracked leftover license file deleted via `git rm`. |

## 3. Unpackaged Local Assets (0 Bytes in APK/AAB)
- `app/assets/fonts/Google_Sans/` (`8.45 MB`), `app/assets/fonts/Audiowide/` (`52 KB`), `icon_512.png` (`21 KB`), and `icon_1024.png` (`46 KB`) are excluded from `pubspec.yaml` and do not enter production builds.
- Android `res/` icons (`ic_launcher*.png`, `ic_stat_autoreply.png`) total `< 56 KB` compressed across all densities (`mdpi`–`xxxhdpi`).
