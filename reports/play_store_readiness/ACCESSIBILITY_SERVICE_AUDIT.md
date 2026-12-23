# ReplyX — Accessibility Service Production Audit

Date: 2026-12-23
Component: `arm.sri.cbe.WhatsAppAutomationService`
Config: `app/android/app/src/main/res/xml/whatsapp_automation.xml`

---

## 1. Configuration Verification

| Attribute | Actual Value | Compliance Assessment |
|---|---|---|
| `android:exported` | `false` | Correct (system-bound via `BIND_ACCESSIBILITY_SERVICE`). |
| `android:permission` | `android.permission.BIND_ACCESSIBILITY_SERVICE` | Correct. |
| `android:packageNames` | `com.whatsapp,com.whatsapp.w4b` | Tightly scoped — does **not** observe banking, payment, or system apps. |
| `android:accessibilityEventTypes` | `typeWindowStateChanged|typeWindowContentChanged` | Minimal required event set. |
| `android:accessibilityFlags` | `flagDefault|flagReportViewIds` | No key-event capture or touch exploration flags. |
| `android:canRetrieveWindowContent` | `true` | Required to locate WhatsApp Send button. |
| `android:isAccessibilityTool` | **Not declared** | **Honest** — ReplyX does not spoof disability-tool status. |
| `android:notificationTimeout` | `100` ms | Bounded event throttling. |
| `android:description` | `@string/whatsapp_automation_description` | Explicitly discloses optional on-screen automation and warns about Google Pay / banking app restrictions. |

## 2. Independence & Safety Guarantees

- **Default state**: Disabled by default for all new installations (`whatsapp_mode = "sms"`).
- **SMS & Server Bridge independence**: Disabling Accessibility never blocks onboarding, SMS detection, SMS auto-reply, WhatsApp Server Bridge, rules, scheduling, history, or widgets.
- **1-tap disable**: Users can invoke `disableSelf()` immediately from **Settings › Communication** or the unified **ReplyX** Quick Settings tile.
- **Financial app safety**: No bypassing, hiding, spoofing, or probing of Google Pay, UPI, or banking apps. Clear user warning shown whenever On-screen mode is selected.

## 3. Google Play Policy Verdict

**BLOCKER (PS-B01) for direct Play Store submission.**

Under Google Play's Accessibility API Policy, using `AccessibilityService` to automate UI taps inside a third-party messaging app (WhatsApp) is **not** a qualifying disability-support use case. Keeping `WhatsAppAutomationService` enabled in the Play Store APK/AAB carries high rejection or enforcement risk even when optional and clearly disclosed.

### Recommended Remediation for Play Submission
1. Add a Gradle flavor (e.g., `play`) that removes the `WhatsAppAutomationService` declaration and `whatsapp_automation.xml` from the Play Store manifest, while preserving Native SMS and WhatsApp Server Bridge / Linked Devices.
2. Keep the full build (including optional On-screen automation) for direct GitHub / sideload distribution if desired.
