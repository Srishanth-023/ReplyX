# Third-Party Notices, Licensing & Attribution

## 1. Repository & Upstream Attribution
- **Repository License**: MIT License — `Copyright (c) 2026 Srishanth-23` ([LICENSE](file:///d:/Dev/Projects/ReplyX/LICENSE)).
- **Original Upstream Project**: **Qiyas CC**, built by **Arunaw Rishe M** and **Srishanth PM** (preserved across About screen, README, website footer, and motion credits).

## 2. In-Scope Software Bill of Materials (SBOM Summary)

| Component | Version | Purpose | License | Source / Registry |
|---|---|---|---|---|
| Flutter SDK | `3.44.5` (Dart `3.12.2`) | Cross-platform UI framework & engine | BSD-3-Clause | flutter.dev |
| `cupertino_icons` | `^1.0.8` (`1.0.9` resolved) | Cupertino vector glyph font (tree-shaken 96.7%) | MIT | pub.dev |
| `com.googlecode.libphonenumber:libphonenumber` | `9.0.45` | International ITU E.164 parsing, formatting & validation | Apache-2.0 | Maven Central |
| `Inter` Font Family | Bundled TTF subset | Monochrome typography across app & Cupertino dialogs | SIL Open Font License 1.1 | `app/assets/fonts/Inter/` |
| `junit:junit` (test only) | `4.13.2` | JVM unit test runner | EPL-1.0 | Maven Central |
| `org.robolectric:robolectric` (test only) | `4.18.1` | Android framework & SQLite unit test harness | MIT | Maven Central |

## 3. Distribution & Policy Compliance Summary
- **Direct APK / GitHub Releases / Self-Hosted Website (`site/index.html`)**: Cleanly supported without Google Play Store policy interference; users verify APK integrity using published `.sha256` digests and sign certificates.
- **Google Play Store**: Not Play-eligible without Restricted Permissions approval for `SEND_SMS` / `READ_CALL_LOG` (Play generally restricts silent background SMS auto-responders to default dialer/SMS handlers). Additionally, the excluded `WhatsAppAutomationService` binds `BIND_ACCESSIBILITY_SERVICE`, which triggers Google Play Accessibility API declaration review.
- **F-Droid**: Would require audited reproducible build recipes without proprietary binaries and stripping any closed/server-dependent binary assumptions; optional WhatsApp Baileys server remains self-hosted by operators.
- *Disclaimer: This technical matrix identifies license obligations and distribution requirements observed in code/policies and does not constitute formal legal counsel.*
