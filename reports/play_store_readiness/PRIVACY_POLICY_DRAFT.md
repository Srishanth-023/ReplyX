# Privacy Policy — ReplyX

**Effective Date:** December 23, 2026
**Application:** ReplyX (`arm.sri.cbe`)

ReplyX is a local-first Android application for automatic missed-call replies. ReplyX has **no user accounts**, **no advertising SDKs**, **no Firebase**, and **no analytics or crash-reporting telemetry**.

## 1. Data Stored Locally on Your Device
ReplyX stores the following inside app-private storage (`autoreply.db`):
- Automation rules, reply templates, allow/block lists, and app settings
- Missed-call timestamps, caller numbers/names, and SMS delivery status
- Up to 500 bounded diagnostic health events (phone numbers are redacted before copying)

Android cloud backup and device-to-device transfer are disabled (`allowBackup="false"`). Configuration backups exported from **Settings** are encrypted locally with AES-256-GCM and strip WhatsApp session credentials.

## 2. Permissions & How They Are Used
- **Phone state (`READ_PHONE_STATE`)**: Detects ringing, answered, and idle call states and active SIM slots.
- **Call log (`READ_CALL_LOG`)**: Confirms missed vs. answered/rejected calls, reads caller numbers, and cancels pending replies if you call back first.
- **Contacts (`READ_CONTACTS`)**: Resolves caller names and evaluates known/unknown caller rules locally.
- **Send SMS (`SEND_SMS`)**: Sends configured SMS replies via your carrier SIM (standard carrier rates apply).
- **Answer / end calls (`ANSWER_PHONE_CALLS`, optional)**: Ends incoming calls after 6 seconds only if scheduled auto-reject is enabled.
- **Notifications (`POST_NOTIFICATIONS`)**: Displays quiet watcher status, delivery alerts, and optional daily summaries. You can hide names and previews on locked screens via **Settings › Hide details on lock screen**.
- **Calendar & Bluetooth (optional)**: Used only by calendar-busy and Bluetooth-connected auto-modes when configured.
- **Accessibility Service (optional)**: Disabled by default. Used only if you opt into on-screen WhatsApp automation to tap Send in WhatsApp (`com.whatsapp`, `com.whatsapp.w4b`). Not needed for SMS or WhatsApp Server Bridge.

## 3. Data Transmission & Optional WhatsApp Transports
In standard **SMS-only mode**, your call logs, contacts, and messages never leave your device (apart from SMS messages sent through your mobile carrier).

If you explicitly link WhatsApp:
- **WhatsApp Server Bridge**: Pairing sessions and outbound WhatsApp reply payloads (recipient number and message text) transit your configured HTTPS server (`ctm.ubermensch.cc` by default).
- **On-device Linked Device**: Connects directly from your device to WhatsApp servers using your paired session.

Cleartext HTTP traffic is blocked in release builds.

## 4. Retention & Deletion
- Call and reply history is automatically pruned after **90 days by default** (configurable to 7, 30, 90, 365 days, or Forever in **Settings › Advanced › Keep call history**).
- Clear all history immediately via **Log › Clear**.
- Remove WhatsApp session credentials anytime via **Settings › Communication › Unlink**.
- Revoke any permission via **Android Settings › Apps › ReplyX › Permissions**.
- Uninstall ReplyX to permanently delete all local databases and settings.

## 5. Contact
> **Action required before publishing:** Add a valid support email address and host this document at a stable public HTTPS URL for the Google Play Console listing.

Built by Arunaw Rishe M and Srishanth PM.
