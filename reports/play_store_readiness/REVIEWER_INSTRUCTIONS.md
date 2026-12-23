# ReplyX — Play Reviewer Instructions

Date: 2026-12-23
Package ID: `arm.sri.cbe` · Version: `1.0.1` (`versionCode: 2`)

## 1. Test Account / Login
- **No account or login is required.** ReplyX operates completely locally on the device.

## 2. Testing Core Missed-Call SMS Flow
1. Launch ReplyX.
2. Keep the default **Reply channel** set to **SMS only** (no WhatsApp linking or Accessibility permission required).
3. Review the **Permissions** and **Data access & privacy** sections, then tap each permission circle to grant:
   - Phone state (`READ_PHONE_STATE`)
   - Call log (`READ_CALL_LOG`)
   - Contacts (`READ_CONTACTS`)
   - Send SMS (`SEND_SMS`)
   - Notifications (`POST_NOTIFICATIONS`)
4. Tap **Get started**.
5. To explore safely without placing a real call or sending an SMS, tap **Try interactive walkthrough** (runs inside an isolated sandbox — never accesses telephony or sends real messages).
6. For live SMS testing on a cellular device with an active SIM: ensure **Auto-reply** is enabled on Home, place an incoming call from a secondary number and let it ring out as a missed call, wait for the configured delay, and verify the SMS reply arrives and appears under **Log**.

## 3. Optional Features to Be Aware Of
- **Foreground Service (`specialUse`)**: `WatchdogService` displays a quiet status notification only when monitoring active call/dispatch work.
- **Home Screen Widgets & Quick Settings Tile**: Both **ReplyX** and **ReplyX Mode** widgets and the single **ReplyX** Quick Settings tile allow toggling automation, pausing, and switching modes without opening the app.
- **Accessibility Service (`WhatsAppAutomationService`)**: Disabled by default. Only shown if the user switches **Reply channel** to **On-screen**. Not required for SMS or WhatsApp Server Bridge.
- **Privacy Policy & Licenses**: Accessible anytime from **Settings › Privacy policy** and **Settings › Open-source licenses**.
