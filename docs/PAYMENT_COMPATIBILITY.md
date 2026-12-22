# Payment & Banking App Compatibility Guide

## Why Google Pay / UPI / Banking Apps Block Active Accessibility Services

Android exposes the system list of active `AccessibilityService` components to applications (including payment and banking apps). Because accessibility services can read windows or perform UI actions, financial apps such as **Google Pay**, **PhonePe**, and mobile banking apps treat *any* enabled Accessibility Service as a potential overlay/hijack risk and may refuse to complete UPI payments—even when ReplyX's service only subscribes to WhatsApp packages (`com.whatsapp`, `com.whatsapp.w4b`).

**ReplyX never bypasses, spoofs, or conceals Android Accessibility status from financial apps.** Instead, ReplyX eliminates the dependency so Accessibility is **not required** for missed-call detection, SMS replies, or background WhatsApp replies.

---

## Independent Communication Modes

| Mode | Requires Accessibility? | Compatible with Google Pay / Banking Apps? | How It Sends | Permissions Required |
|---|---|---|---|---|
| **Native SMS** *(Default)* | No | Yes | Native Android `SmsManager` (works offline & with screen locked) | `READ_PHONE_STATE`, `READ_CALL_LOG`, `SEND_SMS`, `READ_CONTACTS` (optional names), `POST_NOTIFICATIONS` |
| **WhatsApp Server Bridge** *(Recommended for WhatsApp)* | No | Yes | Baileys WebSocket bridge server over HTTPS (works with screen/WhatsApp locked) | `INTERNET` + explicit user consent & pairing |
| **On-Device Linked Devices** *(Direct)* | No | Yes | Embedded `wanative` client via WhatsApp Linked Devices (no external server) | `INTERNET` + explicit user pairing |
| **On-Screen Automation** *(Optional)* | **Yes** | **May block transactions** | `WhatsAppAutomationService` opens WhatsApp and taps Send while unlocked | Android Accessibility Service (`com.whatsapp`, `com.whatsapp.w4b` only) |

---

## Disabling Accessibility Safely

1. Open **ReplyX › Settings › Communication**, scroll to **Accessibility service**, and tap **Turn off Accessibility** (`disableSelf()`), **OR** tap the **ReplyX** Quick Settings tile and press **Turn off** under On-screen Accessibility before making a payment.
2. Pausing automation inside ReplyX *only* stops sending replies—it does **not** disable the Android Accessibility permission. To restore Google Pay compatibility, Accessibility itself must show **Off**.
3. ReplyX never re-enables Android Accessibility automatically. If you ever choose On-Screen mode again, enable it manually in **Settings › Accessibility**.

---

## Safe Fallback & Unofficial WhatsApp Disclosures

- Both **Server Bridge** (Baileys) and **Linked Devices** (`whatsmeow`) connect using unofficial multi-device WhatsApp Web protocols. Use only accounts you own, and expect possible rate-limiting or disconnects by WhatsApp.
- Enabling **Settings › Communication › SMS fallback on WhatsApp failure** (off by default) falls back to SMS **only** on definitive pre-send unavailability (e.g., WhatsApp disabled, unlinked, or screen locked). Ambiguous network/UI timeouts never trigger fallback SMS automatically to prevent duplicate messages. Carrier SMS charges may apply.
