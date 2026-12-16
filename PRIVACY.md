# Privacy Policy & Data Handling (ReplyX)

## Local-First Storage
ReplyX runs locally on your Android device without user accounts, advertising SDKs, or analytics SDKs.
- **Stored locally in `autoreply.db`**: Automation rules, templates, block/allow list numbers, settings, missed-call logs, SMS outbox status, and bounded diagnostic health events (last 500 entries).
- **Retention & deletion**: History is kept according to your **Keep call history** setting (`Forever` by default, or auto-pruned after 7, 30, 90, or 365 days). You can clear all call and SMS history at any time from **Log > Clear**.
- **Lock-screen privacy**: Enable **Settings > Privacy & Backup > Hide details on lock screen** to mask caller identities and message previews on locked devices (`VISIBILITY_PRIVATE`).

## Permissions Used
- `READ_PHONE_STATE`: Detects call ringing/off-hook/idle transitions and selects active SIM cards.
- `READ_CALL_LOG`: Confirms missed vs. rejected/answered calls and cancels pending replies if you call back first.
- `READ_CONTACTS`: Resolves caller display names and evaluates contact/unknown-caller rules.
- `SEND_SMS`: Sends configured SMS replies silently through your carrier SIM (standard carrier SMS rates apply).
- `POST_NOTIFICATIONS`: Displays the quiet foreground watcher status, delivery failures, and optional daily summary.
- `SCHEDULE_EXACT_ALARM` / `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` / `FOREGROUND_SERVICE` / `RECEIVE_BOOT_COMPLETED`: Ensures delayed replies and reboot recovery function reliably.

## Optional Bridge Server
If WhatsApp bridge mode is configured by an operator, outbound WhatsApp payloads and pairing sessions transit the configured HTTPS bridge (`ctm.ubermensch.cc` by default). Standard SMS-only usage does not transmit call logs or messages off your device.
