# ReplyX — Merged Manifest Permission Justification

Source: `app/build/app/intermediates/merged_manifests/release/processReleaseManifest/AndroidManifest.xml`
Package: `arm.sri.cbe` · `minSdk=26` · `targetSdk=36`

| Permission | Classification | Dependent Feature | Request Timing | Denial / Revocation Handling | Play Policy Notes |
|---|---|---|---|---|---|
| `android.permission.READ_PHONE_STATE` | Dangerous (Runtime) | Detects ringing / off-hook / idle call transitions & active SIM slot (`PhoneStateReceiver`, `CallState`). | Explicit onboarding (`SetupPage`) or `Permissions` review screen. | ReplyX stays open; setup gates activation and shows missing-permission badge without crashing. | Restricted declaration required with Call Log / SMS review. |
| `android.permission.READ_CALL_LOG` | Dangerous (Restricted) | Confirms missed vs. answered/rejected call, reads caller number, cancels pending reply on callback (`CallLogReader`). | Explicit onboarding (`SetupPage`). | Automation pauses safely; Quick Access warns `Permissions required`. | High-scrutiny Play SMS/Call Log declaration required (PS-B02). |
| `android.permission.READ_CONTACTS` | Dangerous (Runtime) | Resolves caller display names and evaluates known/unknown contact rules. | Explicit onboarding (`SetupPage`). | Falls back gracefully to formatted phone number; known/unknown rules degrade safely. | Standard runtime permission. |
| `android.permission.ANSWER_PHONE_CALLS` | Dangerous (Runtime) | Optional scheduled auto-reject after 6 s when user configures call rejection mode. | Explicit onboarding (`SetupPage`). | Optional; if denied, scheduled auto-reject does not run while missed-call replies remain intact. | Review justification in Play Console if retained. |
| `android.permission.SEND_SMS` | Dangerous (Restricted) | Sends configured SMS auto-replies silently via `SmsManager` (`SmsSender`). | Explicit onboarding (`SetupPage`). | SMS dispatch aborts cleanly and reports failure; app remains usable for config/history. | High-scrutiny Play SMS/Call Log declaration required (PS-B02). |
| `android.permission.POST_NOTIFICATIONS` | Dangerous (Runtime, API 33+) | Quiet foreground watcher notification, failure alerts, optional daily summary. | Explicit onboarding (`SetupPage`). | System suppresses notifications; core automation continues. | Standard runtime permission. |
| `android.permission.READ_CALENDAR` | Dangerous (Runtime, Optional) | Calendar-busy automatic mode switching (`AutoModes`). | Only when user configures calendar auto-mode. | Calendar auto-mode skipped; manual/scheduled modes unaffected. | Optional; clear rationale. |
| `android.permission.BLUETOOTH_CONNECT` | Dangerous (Runtime, API 31+, Optional) | Car/headset Bluetooth auto-mode trigger (`AutoModeReceiver`). | Only when user configures Bluetooth auto-mode. | Bluetooth trigger ignored safely; manual/scheduled modes unaffected. | Optional; clear rationale. |
| `android.permission.INTERNET` | Normal | Optional WhatsApp Server Bridge (`BridgeClient`, HTTPS) & optional Linked Device (`LocalWhatsAppClient`). | Install-time. | Not used in SMS-only mode; zero telemetry/analytics calls. | Disclose optional WhatsApp transmission in Data Safety. |
| `android.permission.ACCESS_NETWORK_STATE` | Normal | Checks connectivity before retrying optional WhatsApp bridge payloads. | Install-time. | Retries gracefully when offline. | Normal permission. |
| `android.permission.RECEIVE_BOOT_COMPLETED` | Normal | Restores pending alarms & state after reboot (`BootReceiver`, `directBootAware`). | Install-time. | N/A. | Guards SQLite behind `UserManager.isUserUnlocked`. |
| `android.permission.SCHEDULE_EXACT_ALARM` | Special App Access (API 31+) | Fires delayed missed-call replies and daily summaries on time (`AlarmScheduler`). | Optional link on `SetupPage` (`exact_alarms`). | Falls back gracefully to inexact alarm scheduling when revoked. | Justified for timely delayed replies. |
| `android.permission.WAKE_LOCK` | Normal | Brief CPU wake while finalizing alarm/broadcast dispatch inside `goAsync()`/`WatchdogService`. | Install-time. | N/A. | Standard power-management permission. |
| `android.permission.FOREGROUND_SERVICE` | Normal | Supports `WatchdogService` during active missed-call dispatch/monitoring. | Install-time. | N/A. | Paired with `FOREGROUND_SERVICE_SPECIAL_USE`. |
| `android.permission.FOREGROUND_SERVICE_SPECIAL_USE` | Normal (Declaration required) | `WatchdogService` (`specialUse`) subtype: call-state monitoring & reply dispatch. | Install-time. | N/A. | Play Console FGS declaration + demo video required (PS-B05). |
| `android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | Normal (Policy-reviewed) | Optional user-tapped prompt on `SetupPage` to exempt ReplyX from OEM Doze killing. | Only when user taps `Unrestricted battery use`. | App continues running; warns of potential OEM delay. | Play Console justification required (PS-B05). |
| `arm.sri.cbe.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` | Signature (Auto-merged) | AndroidX internal non-exported dynamic receiver isolation. | Automatic. | N/A. | Standard AndroidX manifest merge entry. |

## Hardware Feature Declaration
- `<uses-feature android:name="android.hardware.telephony" android:required="false" />`: Allows installation on tablets/devices without cellular radio (SMS sends require telephony hardware).

## Unused / Removed Permissions Check
- No `READ_SMS`, `RECEIVE_SMS`, `WRITE_CALL_LOG`, `ACCESS_FINE_LOCATION`, `CAMERA`, `RECORD_AUDIO`, `QUERY_ALL_PACKAGES`, or `MANAGE_EXTERNAL_STORAGE` permissions are declared in the merged release manifest.
