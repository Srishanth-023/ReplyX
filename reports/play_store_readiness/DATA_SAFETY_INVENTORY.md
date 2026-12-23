# ReplyX — Google Play Data Safety Inventory

Date: 2026-12-23
Target Version: `1.0.1` (`versionCode: 2`)

> **Important:** Standard SMS-only usage is 100% local-first (zero data transmitted off device). However, because users may explicitly opt into **WhatsApp Server Bridge** (`ctm.ubermensch.cc` or self-hosted HTTPS server), Play Console's Data Safety form must accurately disclose that optional off-device transfer.

| Data Type | Collected Off-Device? | Shared with Third Parties? | Purpose | Ephemeral / Optional | Encryption in Transit | Deletion Mechanism |
|---|---|---|---|---|---|---|
| **Phone numbers / Call log metadata** | Only **locally** in `autoreply.db` (SMS-only). Recipient number sent to configured HTTPS bridge **only** if user enables WhatsApp Server Bridge. | No (unless user routes through self-hosted bridge operator / WhatsApp). | Missed-call detection, reply routing, callback cancellation. | Optional off-device (SMS-only stays local). | Yes (HTTPS / TLS; cleartext blocked). | `Log › Clear`, 90-day default retention, uninstall. |
| **Contacts (display names)** | **Local only** (`READ_CONTACTS`). Never sent off-device by ReplyX. | No. | Display names and known/unknown caller rules. | Local only. | N/A. | Uninstall / revoke permission. |
| **SMS / Reply message content** | SMS stays on device / carrier network. WhatsApp reply text transits configured HTTPS bridge **only** if Server Bridge is enabled. | Only carrier (SMS) or user-selected WhatsApp bridge / WhatsApp. | Delivering configured auto-reply messages. | Optional off-device. | Yes (HTTPS / TLS). | `Log › Clear`, 90-day default retention, uninstall. |
| **Calendar event busy state** | **Local only** (`READ_CALENDAR`). | No. | Optional calendar-busy auto-mode switching. | Optional, local only. | N/A. | Uninstall / revoke permission. |
| **Diagnostics / Health events** | **Local only** (last 500 entries in `autoreply.db`). Phone numbers redacted before user manually copies clipboard text. | No automatic upload. | User-initiated troubleshooting. | Local only. | N/A. | Uninstall / `Log › Clear`. |
| **Device identifiers / Advertising ID** | **Not collected.** Zero ads, Firebase, or analytics SDKs. | No. | N/A. | N/A. | N/A. | N/A. |
| **Crash logs / Performance telemetry** | **Not collected.** | No. | N/A. | N/A. | N/A. | N/A. |
| **App settings & backups** | Local `autoreply.db` (`allowBackup="false"`). Manual clipboard export encrypted with AES-256-GCM + PBKDF2 (`210,000` iter). | No. | User-initiated backup/restore. | Local / user-controlled. | N/A (clipboard). | Uninstall. |

## Play Console Data Safety Form Summary Answers
- Does your app collect or share any required user data types? **Yes** (if optional WhatsApp Server Bridge is included in the Play build; **recipient phone number & message content** encrypted in transit, optional, user-initiated).
- Is all user data encrypted in transit? **Yes** (`usesCleartextTraffic="false"`, HTTPS enforced in `BridgeClient`).
- Do you provide a way for users to request data deletion? **Yes** (`Log › Clear`, unlinking WhatsApp removes session credentials, uninstall deletes local data; no cloud accounts exist).
