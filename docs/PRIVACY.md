# Privacy Policy & Data Handling (ReplyX)

## Local-First Storage
ReplyX runs locally on your Android device without user accounts, advertising SDKs, or analytics SDKs.
- **Stored locally in `autoreply.db`**: Automation rules, templates, block/allow list numbers, settings, missed-call logs, SMS outbox status, and bounded diagnostic health events (last 500 entries). Protected on-disk by Android's File-Based Encryption (`allowBackup="false"`).
- **Encrypted Configuration Backups**: Configuration exports are passphrase-encrypted locally using AES-256-GCM + PBKDF2-HMAC-SHA256 before copying to clipboard and strip all bridge session/device credentials.
- **Retention & deletion**: History is kept according to your **Keep call history** setting (`90 days` by default, or configurable to 7, 30, 90, 365 days, or Forever). You can clear all call and SMS history at any time from **Log > Clear**.
- **Lock-screen privacy**: Enable **Settings > Privacy & Backup > Hide details on lock screen** to mask caller identities and message previews on locked devices (`VISIBILITY_PRIVATE`).

## Permissions Used
- `READ_PHONE_STATE`: Detects call ringing/off-hook/idle transitions and selects active SIM cards.
- `READ_CALL_LOG`: Confirms missed vs. rejected/answered calls, enforces presentation privacy flags, and cancels pending replies if you call back first.
- `READ_CONTACTS`: Resolves caller display names and evaluates contact/unknown-caller rules.
- `SEND_SMS`: Sends configured SMS replies silently through your carrier SIM (standard carrier SMS rates apply).
- `POST_NOTIFICATIONS`: Displays the quiet foreground watcher status, delivery failures, and optional daily summary.
- `SCHEDULE_EXACT_ALARM` / `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` / `FOREGROUND_SERVICE` / `RECEIVE_BOOT_COMPLETED`: Ensures delayed replies and reboot recovery function reliably.

## Optional Bridge Server
If WhatsApp bridge mode is configured by an operator, outbound WhatsApp payloads and pairing sessions transit the configured HTTPS bridge (`ctm.ubermensch.cc` by default). Standard SMS-only usage does not transmit call logs or messages off your device.
