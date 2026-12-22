# ReplyX — Permission Audit

Every permission declared in `app/android/app/src/main/AndroidManifest.xml`:

| Permission | Purpose | Necessity | Request / Grant Behavior | Denial / Revocation Handling |
|---|---|---|---|---|
| `READ_PHONE_STATE` | Detect `RINGING`/`OFFHOOK`/`IDLE` transitions and active SIM IDs | Required (Core) | Progressive runtime prompt in `SetupPage` | `AutomationState` marks `PERMISSIONS_MISSING`; disables activation |
| `READ_CALL_LOG` | Confirm missed vs rejected/answered calls, presentation flags, callback cancellation | Required (Core) | Progressive runtime prompt in `SetupPage` | `AutomationState` marks `PERMISSIONS_MISSING`; blocks mode/automation activation |
| `SEND_SMS` | Send automatic SMS replies silently via `SmsManager` | Required (Core) | Progressive runtime prompt in `SetupPage` | `SmsSender.canSend` returns `false`; blocks activation |
| `READ_CONTACTS` | Resolve caller names and known/unknown rules | Optional (Runtime) | Requested in `SetupPage`; graceful fallback to phone number if denied | Rules still run; contact names omitted |
| `ANSWER_PHONE_CALLS` | Auto-cut ringing calls after 6s during active schedule (`auto_cut_on_schedule`) | Optional (Runtime) | Requested in `SetupPage`; checked before `TelecomManager.endCall()` | Logs `auto_cut_denied` in `health_events`; SMS still works on missed call |
| `POST_NOTIFICATIONS` | Show active dispatch notification, delivery failures, and daily summary | Optional (API 33+) | Requested in `SetupPage` | `Notifications.canPost` checks before posting; core SMS unaffected |
| `INTERNET` / `ACCESS_NETWORK_STATE` | Optional WhatsApp Server Bridge / Linked Devices | Optional (Normal) | Only active when WhatsApp Bridge or Linked Devices is used | Offline SMS works with zero network |
| `RECEIVE_BOOT_COMPLETED` | Restore scheduled alarms and auto-mode sync after reboot | Core (Normal) | Manifest normal permission; `BootReceiver` enforces `UserManager.isUserUnlocked` | N/A |
| `SCHEDULE_EXACT_ALARM` | Fire delayed replies on time in Doze | Optional (Special) | User-granted in system settings; falls back to `setAndAllowWhileIdle` | Logs `inexact_alarm` and falls back safely |
| `WAKE_LOCK` / `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_SPECIAL_USE` | Short-lived wakelocks and on-demand `WatchdogService` (`START_NOT_STICKY`) during dispatch | Core (Normal/FGS) | Used only during active dispatch/retry; stops immediately when idle | `startForegroundService` refusal falls back to `AppExecutors.io` |
| `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | Prevent OEM background suspension | Optional (System intent) | Guided user action in `SetupPage` | Reported as `OPERATIONAL_WITH_WARNINGS` if restricted |
| `READ_CALENDAR` | Optional automatic mode switching during busy calendar events | Optional (Runtime) | Requested only when user enables Calendar Auto Mode in `AutoModesPage` | Disabled cleanly when not granted |
| `BLUETOOTH_CONNECT` | Optional automatic mode switching when car Bluetooth connects | Optional (Runtime) | Requested only when user picks car device in `AutoModesPage` | Disabled cleanly when not granted |
