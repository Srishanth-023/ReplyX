# ReplyX — Open-Source License Notices & Attributions

Date: 2026-12-23
In-App Location: **Settings › Open-source licenses** (`app/lib/pages/legal_page.dart`)

## Runtime Native, Font & Brand Components

| Component | Version | License | Usage |
|---|---|---|---|
| **Flutter SDK** | `3.44.5` | BSD-3-Clause | UI framework & Android embedding |
| **cupertino_icons** | `^1.0.8` | MIT | Monochromatic icon glyphs |
| **com.googlecode.libphonenumber** | `9.0.45` | Apache License 2.0 | International E.164 phone parsing & `ShortNumberInfo` safety checks |
| **whatsmeow / `wanative.aar`** | Bundled | Mozilla Public License 2.0 | Optional on-device WhatsApp Linked Device protocol library |
| **Inter Typeface** | 18pt static (400/500/600/700) | SIL Open Font License 1.1 | Bundled UI typography |
| **Qiyas CC** | Upstream reference | Attribution | Heritage design credit |

## Development & Test Dependencies (Not Shipped in Release APK/AAB)
- `flutter_lints` `^6.0.0` (BSD-3-Clause)
- `flutter_test` (BSD-3-Clause)
- `junit:junit` `4.13.2` (EPL-1.0)
- `org.robolectric:robolectric` `4.18.1` (MIT)

## Optional External Bridge Server (`server/`, Separate Deployment)
- `fastify` `^4.28.1` (MIT)
- `baileys` `6.7.24` (MIT)
- `better-sqlite3` `^11.10.0` (MIT)
- `@fastify/static` `^7.0.4` (MIT)
- `@hapi/boom` `^10.0.1` (BSD-3-Clause)
- `pino` `^9.6.0` (MIT)
- `qrcode` `^1.5.4` (MIT)

Full Dart/Flutter transitive package license texts are loaded dynamically at runtime via `LicenseRegistry.licenses` in **Settings › Open-source licenses**.
