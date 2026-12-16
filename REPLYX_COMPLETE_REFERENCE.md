# ReplyX — Complete Application Reference

> Comprehensive technical & product specification of the **ReplyX** repository (`d:\Dev\Projects\ReplyX`), intended as a full-context brief for AI review, product ideation, architecture critique, or feature planning.
>
> **Note on naming / legacy IDs:** The project was originally named **Autoreply / CTM** (`cc.ubermensch.ctm`, `ctm-bridge`) and rebranded in the UI and Android manifest to **ReplyX**. Legacy identifiers (`cc.ubermensch.ctm`, `autoreply.db`, `ctm-bridge`, `ctm.ubermensch.cc`) remain in package names, database files, server code, and deployment configs.

---

## 1. High-Level Overview & Architecture

ReplyX is an **Android-only missed-call auto-reply application** paired with a **self-hosted Node.js WhatsApp bridge server**, a **static landing/download site**, and a **Remotion promotional explainer video**.

### Core Design Principles
1. **Zero third-party Flutter runtime dependencies**: `app/pubspec.yaml` depends only on `flutter` and `cupertino_icons: ^1.0.8` (no Firebase, no push services, no background Dart isolates).
2. **Native Kotlin owns all background execution & persistence**: Call detection, exact alarms, SMS sending, call-log cancellation checks, SQLite storage, notifications, and bridge HTTP calls all live in Kotlin so they execute reliably even when the Flutter UI process is completely dead.
3. **Synchronous WhatsApp Bridge instead of push services**: The Android app sends WhatsApp replies via synchronous `POST /v1/send` HTTPS calls to a self-hosted Fastify + Baileys (`6.7.24`) server (`https://ctm.ubermensch.cc`), returning an immediate pass/fail result so the phone can raise a failure notification when delivery fails. An optional **on-device AccessibilityService** fallback exists for users who do not want to use the bridge.
4. **Monochrome iOS-style Cupertino UI**: Uses Flutter Cupertino widgets with a monochrome obsidian/cloud palette, bundled `Inter` static fonts (`400`/`500`/`600`/`700`), and light/dark/system theme switching.

### End-to-End Architecture Diagram

```text
┌─────────────────────────────────────────────────────────────────────────┐
│ Android App (cc.ubermensch.ctm / "ReplyX", minSdk 26)                   │
│                                                                         │
│  Flutter UI (Cupertino, Inter font, Dark/Light/System)                  │
│     ↕ MethodChannel ("cc.ubermensch.ctm/native", JSON strings)          │
│  Native Kotlin Engine (owns autoreply.db & background lifecycle)        │
│    ├─ PhoneStateReceiver   : RINGING -> IDLE without OFFHOOK = miss     │
│    ├─ AlarmScheduler       : Immediate (0s) or exact alarm (RTC_WAKEUP) │
│    ├─ WatchdogService      : Foreground service + 2m Partial WakeLock   │
│    ├─ Dispatcher           : Veto checks -> RuleEngine -> Send loop     │
│    ├─ CallLogReader        : Detects callback / answered later call     │
│    ├─ SmsSender/ResultRx   : Silent SmsManager + dual-SIM + delivery rx │
│    ├─ BridgeClient         : Blocking HttpURLConnection -> Bridge       │
│    ├─ WhatsAppAutomation   : Optional AccessibilityService ("Send" tap) │
│    ├─ Notifications        : Ongoing, Alerts, Daily Summary channels    │
│    └─ BootReceiver/DailyRx : Boot alarm recovery & daily 21:00 summary  │
└─────────────────────────────────────────────────────────────────────────┘
                                   │ HTTPS (Bearer token)
                                   ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ WhatsApp Bridge Server (ctm-bridge, Node >=20, Fastify + Baileys 6.7.24)│
│  127.0.0.1:9410 behind nginx TLS (https://ctm.ubermensch.cc)            │
│    ├─ SQLite (bridge.db, WAL) : devices, invites, sessions,             │
│    │                            link_tokens, auth_keys, sent_messages   │
│    ├─ Pairing               : 8-char pairing code & 10-min web QR link  │
│    ├─ SSE Stream            : Live status / QR / pairing-code events    │
│    └─ Send Pipe             : onWhatsApp() check + sendMessage() (25s)  │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Repository Layout

| Path | Purpose |
|---|---|
| `build.bat` | Windows build/deploy helper: builds per-ABI release APKs with R8 + split debug symbols, detects connected ADB device ABI, handles `INSTALL_FAILED_UPDATE_INCOMPATIBLE` by uninstalling & reinstalling, pushes `ReplyX.apk` to `/sdcard/Download/ReplyX.apk`, launches `MainActivity`. |
| `README.md` | Project documentation (still titled "Autoreply", authored by **Qiyas CC**). |
| `LICENSE` | Repository license. |
| `app/` | Flutter + Android Kotlin application (`name: ctm`, `version: 1.0.2+3`). |
| `app/lib/` | Flutter UI: `main.dart`, `native.dart`, `theme.dart`, `widgets.dart`, and `pages/*.dart` (9 pages). |
| `app/test/` | Widget/layout tests (`mobile_layout_test.dart`). |
| `app/assets/` | App brand icons (`assets/brand/icon_256.png` bundled; `512`/`1024` on disk) and bundled fonts (`assets/fonts/Inter/` gitignored). |
| `app/tool/make_icons.py` | Python/Pillow script generating supersampled launcher, adaptive, notification, and brand PNGs. |
| `app/android/` | Gradle Kotlin DSL (`minSdk 26`, R8/resource shrinking enabled), `AndroidManifest.xml`, `proguard-rules.pro`, 23 Kotlin source files. |
| `server/` | TypeScript Fastify + Baileys + better-sqlite3 bridge server (`ctm-bridge`) + invite CLI + `web/link.html` QR/code pairing page. |
| `deploy/` | Production `ctm-bridge.service` (systemd) and `nginx-ctm.ubermensch.cc.conf`. |
| `site/` | Static marketing & APK download site (`index.html`, `explainer.mp4`, `poster.jpg`, `icon.png`). |
| `motion/` | Remotion video project (`Explainer` 1280×720 and `ExplainerSquare` 1080×1080, 24s / 720 frames @ 30fps). |

---

## 3. Android App Configuration, Permissions & Build Setup

### Gradle & SDK Configuration (`app/android/app/build.gradle.kts`, `app/pubspec.yaml`)
- **Application ID / Namespace**: `cc.ubermensch.ctm`
- **App Name** (`strings.xml`, `AndroidManifest.xml`): `ReplyX`
- **Version** (`pubspec.yaml`): `1.0.2+3` (`versionCode = 3`, `versionName = 1.0.2`)
- **SDK**: `minSdk = 26` (Android 8.0 Oreo), `compileSdk` & `targetSdk` = `flutter.compileSdkVersion`, `ndkVersion = flutter.ndkVersion`
- **Java / Kotlin**: Java 17, `JvmTarget.JVM_17`
- **Resource Configs**: `resourceConfigurations += listOf("en")`
- **Signing**: Reads `app/android/key.properties` if present (`release` signingConfig); falls back to `debug` keystore when absent.
- **Release Optimization**:
  - `isMinifyEnabled = true`, `isShrinkResources = true` with `proguard-android-optimize.txt` + `app/android/app/proguard-rules.pro` (keeps all 8 manifest-declared `cc.ubermensch.ctm.*` components).
  - `uses-material-design` is omitted in `pubspec.yaml` (zero Material icons bundled; `CupertinoIcons.ttf` is tree-shaken from 257 KB to ~6.2 KB).
  - Only `assets/brand/icon_256.png` and `Inter_18pt-{Regular,Medium,SemiBold,Bold}.ttf` are bundled.
  - `build.bat` builds `--split-per-abi --split-debug-info=app/build/app/outputs/symbols`:
    - `app-armeabi-v7a-release.apk`: ~13.1 MB
    - `app-arm64-v8a-release.apk`: ~15.8 MB (`ReplyX.apk` default / matching device ABI)
    - `app-x86_64-release.apk`: ~17.1 MB

### Android Manifest (`app/android/app/src/main/AndroidManifest.xml`)
- **Permissions**:
  - Call detection & identification: `READ_PHONE_STATE`, `READ_CALL_LOG`, `READ_CONTACTS`, `READ_PHONE_NUMBERS`
  - Replying: `SEND_SMS`, `INTERNET`, `ACCESS_NETWORK_STATE`
  - Background reliability: `RECEIVE_BOOT_COMPLETED`, `SCHEDULE_EXACT_ALARM`, `USE_EXACT_ALARM`, `WAKE_LOCK`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_SPECIAL_USE`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, `POST_NOTIFICATIONS`
- **`<queries>`**: `com.whatsapp`, `com.whatsapp.w4b`, and `ACTION_PROCESS_TEXT` (`text/plain`).
- **`<application>`**: `android:usesCleartextTraffic="false"` (HTTPS only).
- **Components**:
  - `MainActivity` (`singleTop`, `LaunchTheme` black window, `adjustResize`)
  - `PhoneStateReceiver` (`exported="true"`, `android.intent.action.PHONE_STATE`, priority `1000`)
  - `BootReceiver` (`exported="true"`, listens for `BOOT_COMPLETED`, `LOCKED_BOOT_COMPLETED`, `MY_PACKAGE_REPLACED`, `QUICKBOOT_POWERON`, `com.htc.intent.action.QUICKBOOT_POWERON`)
  - `MissedCallAlarmReceiver`, `DailySummaryReceiver`, `SmsResultReceiver` (`exported="false"`)
  - `WatchdogService` (`exported="false"`, `foregroundServiceType="specialUse"`)
  - `WhatsAppAutomationService` (`exported="false"`, `BIND_ACCESSIBILITY_SERVICE`, `res/xml/whatsapp_automation.xml` watching `com.whatsapp,com.whatsapp.w4b`)

---

## 4. Flutter UI & Design System (`app/lib/`)

### Design System (`app/lib/theme.dart`, `app/lib/widgets.dart`)
- **Typography (`AppText` + `appTheme`)**:
  - `appFont = 'Inter'` (`Inter_18pt-Regular.ttf` 400, `Medium` 500, `SemiBold` 600, `Bold` 700), overriding device system fonts on all `CupertinoTextThemeData` slots (`textStyle`, `navTitleTextStyle`, `navLargeTitleTextStyle`, `actionTextStyle`, `actionSmallTextStyle`, `navActionTextStyle`, `tabLabelTextStyle`, `pickerTextStyle`, `dateTimePickerTextStyle`).
  - Scale: `largeTitle` (32, w700), `title` (22, w600), `headline` (17, w600), `body` (16), `callout` (15), `subhead` (14), `footnote` (13), `caption` (12), `sectionHeader` (14, w600).
  - Accessibility `MediaQuery.textScaler` is respected (verified up to 2.0× scale in widget tests).
- **Color Palette (`AppColors`)**:
  - Shared accents: `obsidian = #111111`, `cloud = #F2F2F2`.
  - **Dark theme (default)**: `background #000000`, `card #101010`, `cardPressed #1A1A1A`, `border/separator #2A2A2A`, `label #F2F2F2`, `secondaryLabel #AAAAAA`, `tertiaryLabel #858585`, `tint #F2F2F2`, `onTint #111111`, `switchOffTrack #3B3B3B`, `success #32D74B`, `warning #FFB020`, `danger #FF453A`, `fill #1A1A1A`.
  - **Light theme**: `background #F2F2F2`, `card #FFFFFF`, `cardPressed #E6E8EF`, `border #DCDFE8`, `label #111111`, `secondaryLabel #5D6375`, `tertiaryLabel #9EA4B3`, `separator #E2E4EC`, `tint #111111`, `onTint #F2F2F2`, `switchOffTrack #D0D4DF`, `success #1FA83A`, `warning #D98200`, `danger #D92B20`, `fill #E4E6EE`.
- **Reusable Widgets (`widgets.dart`)**:
  - `InsetSection` (hairline top/item dividers `0.8px`, optional header & footer)
  - `InsetTile` (48px min height, leading badge, 2-line title, 3-line subtitle, trailing value/widget, chevron, press highlight)
  - `BrandSwitch`, `BrandSegmentedControl<T>`, `StatusDot` (with optional `1400ms` fade pulse), `StatTile` (`tabularFigures`), `GlyphBadge`, `PrimaryButton`, `FormSheet` (keyboard-aware modal sheet), `EmptyState`, `showError()`.

### App Root & Navigation (`app/lib/main.dart`)
- **`AppController` (`ChangeNotifier` via `AppScope`)**: Holds cached `AppStatus`, `List<Rule>`, `List<MessageTemplate>`, `error`, `loading`. Refreshes automatically on launch, app resume (`WidgetsBindingObserver`), and `permissionsChanged` callbacks.
- **Startup Flow**:
  - Loading spinner -> `_StartupFailure` (with retry) if `status == null` -> `SetupPage` if `!status.setupComplete` -> `_RootTabs`.
- **3-Tab Navigation (`_RootTabs`)**:
  - Tab 0: **Home** (`HomePage`)
  - Tab 1: **Log** (`LogPage`)
  - Tab 2: **Settings** (`SettingsPage`)
- **Deep Link Routing** (from notification taps via `takeInitialRoute` / `navigate` method calls):
  - `/log?day=<epochMs>` -> switches to Log tab filtered to that calendar day.
  - `/log/outbox/<outboxId>` -> switches to Log tab and pushes `DetailPage(callId)`.

### Screen-by-Screen Breakdown

#### 1. Setup Wizard / Phone Setup (`app/lib/pages/setup_page.dart`)
- Shown forcibly on first run (`setupComplete == false`), and re-openable from `Settings -> Phone -> Permissions & background access` (`reviewMode: true`).
- **Welcome header** (first run only): brand icon (`78×78`), title, explanation.
- **Permissions section**: Lists each runtime permission (`Phone state`, `Call log`, `Contacts`, `Send SMS`, `Notifications`) with grant status and `Grant permissions` trigger.
- **Background access section**: Checks `batteryUnrestricted` (`ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`) and `exactAlarms` (`ACTION_REQUEST_SCHEDULE_EXACT_ALARM`).
- **OEM / Manufacturer section**: If `vendorSteps` is non-empty (currently Xiaomi/Redmi/POCO), displays MIUI Autostart, MIUI Battery Saver (`No restrictions`), and manual "Lock in Recents" instructions.
- **Completion**: Button `"Start watching for calls"` enabled only when `allPermissionsGranted && batteryUnrestricted && exactAlarms`. In `reviewMode`, displays device manufacturer/model/Android version and `"Open app info in Android settings"`.

#### 2. Home (`app/lib/pages/home_page.dart`)
- **Auto-reply card**: Master switch (`master_enabled`) with dynamic status subtitle: `"Off"`, `"Schedule active · HH:MM–HH:MM"` (if a timed rule is currently active), `"Replies immediately"` (`delaySeconds == 0`), or `"Waits <duration> before replying"`.
- **Health warning banner** (conditional when `!status.health.looksHealthy`, i.e., `startRefusals > 0 || watchdogRestarts >= 10`): `"Background access blocked"` -> jumps to Settings tab.
- **Default reply section**:
  - `"Send default reply"` switch (`default_sms_enabled`).
  - Tap-to-edit tile opening `_DefaultMessageSheet` (`"Save & use now"` or `"Use & save to templates"`), with live SMS character/part/Unicode counter via `Native.describeMessage`.
- **Schedules section** (Timed-SMS fast editor):
  - Lists all rules with `timeStart != null && timeEnd != null`, showing `"HH:MM–HH:MM"`, `"Active now"` badge if currently inside window, first message preview, and per-rule enable `BrandSwitch`.
  - `"Add schedule"` opens `_TimeScheduleSheet`: 24-hour `FROM` -> `TO` time pickers (supports overnight wrap past midnight), custom SMS text field with live SMS part counter, `"Save schedule"` / `"Update schedule"`, and `"Delete schedule"`.
- **Templates section**:
  - Lists all saved `MessageTemplate` items; tapping a template sets it as `default_sms_message` and enables `default_sms_enabled` in one tap (shows a checkmark next to the currently active default reply).
  - Pencil button opens `_TemplateSheet` (`"Save & set as default"`, `"Save template only"`, `"Delete template"`). `"Add template"` creates a new template.

#### 3. Log (`app/lib/pages/log_page.dart`) & Call Detail (`app/lib/pages/detail_page.dart`)
- **LogPage**:
  - `"Clear"` nav button (with confirmation dialog calling `clearHistory`).
  - **Today summary card**: 3 tappable `StatTile`s (`missed`, `sent`, `failed`) that filter the log list.
  - **Filter bar**: `BrandSegmentedControl` (`All`, `Sent`, `Failed`) + optional day filter pill (`Showing <day>` -> `Show all`).
  - **Timeline**: Up to 300 entries grouped by calendar day (`Today`, `Yesterday`, weekday, or date), showing contact/number, outcome summary (`RuleName · #attempt`, `Failed · #attempt`, `Pending`, or cancel/skip reason), timestamp, and channel/status icon.
- **DetailPage**:
  - Header card: avatar badge, contact name or number, formatted number, timestamp.
  - **Outcome section**: Call number (`#attemptIndex`), Rule matched, Outcome state (`Replied` / `Cancelled` / `Skipped` / `Waiting to reply` + `cancelReason`), Reply delay (`Reply sent after <duration>`).
  - **Messages section(s)**: One section per `OutboxMessage` (`WhatsApp` or `Text message`), showing message body, status dot (`Delivered`, `Sent`, `Failed`, `Pending`), timestamp, error message if failed, `"Delivery confirmed"` time if delivered, and `"Try again"` button (`Native.retry(outboxId)`) for failed messages.

#### 4. Settings (`app/lib/pages/settings_page.dart`) & Sub-pages
- **Timing**:
  - `Wait before replying` (`default_delay_seconds`): picker with `Immediate (0s)`, `30 seconds`, `1 minute`, `2 minutes`, `5 minutes`, `10 minutes`.
  - `Ignore repeats within` (`dedupe_minutes`): picker with `Off (0)`, `5 minutes`, `10 minutes`, `30 minutes`, `1 hour`.
- **Advanced rules** -> pushes `ConfigurationPage` -> `RuleEditorPage`:
  - `ConfigurationPage`: Top-to-bottom ordered list of all rules (first match wins), with `Reorder` mode (up/down buttons calling `reorderRules`) and `Add rule`.
  - `RuleEditorPage`: Full rule builder:
    - Name & `Enabled` switch
    - **Applies to** (`_ConditionMode`): `Any`, `Nth call` (exact), `Nth+` (onwards), `Range` (`From call`..`To call`, wheel 1–20)
    - **Time of day**: `Limit to certain hours` switch + `From`/`To` quarter-hour pickers (`96` steps of 15 min)
    - **Caller** (`contactFilter`): `Anyone` (`any`), `In contacts` (`known`), `Unknown` (`unknown`)
    - **Send via** (`channel`): `SMS` (`sms`), `WhatsApp` (`whatsapp`), `Both` (`both`)
    - **Messages**: 1 or more messages (sent in order ~3 seconds apart), each with live `Native.describeMessage` char/part/unicode counter
    - Delete rule confirmation dialog
- **Quiet hours**: `Stay silent overnight` (`quiet_enabled`) + `From` (`quiet_start`, 15-min picker) and `To` (`quiet_end`, 15-min picker).
- **Daily summary**: `Send a daily summary` (`daily_summary_enabled`) + `Time` (`daily_summary_minute`, 15-min picker).
- **SIM** (visible only when `_sims.length > 1`): `Send texts from` (`sim_subscription_id`: `Default (-1)` or active SIM subscription IDs).
- **Who gets replies** -> pushes `NumbersPage`:
  - `BrandSegmentedControl` (`list_mode`: `Off`, `Block these`, `Only these`)
  - List of `ListedNumber` entries (`pretty`, optional `note`, delete button) + `Add a number` dialog.
- **Phone**: `Permissions & background access` -> pushes `SetupPage(reviewMode: true)`.
- **Test delivery**: `Send a test message` modal sheet (phone number + text -> `Native.testSend(channel: 'sms', ...)`).
- **Appearance**: `BrandSegmentedControl` (`theme`: `Dark`, `Light`, `System`).
- **About**: Version (`ReplyX · Version <appVersion>`) + attribution (`"Built by Arunaw Rishe M and Srishanth PM."`).

*(Note: `WhatsAppLinkPage` in `app/lib/pages/whatsapp_link_page.dart` implements the full WhatsApp invite-code registration, phone entry, 8-character pairing code display + 2s polling + copyable browser QR link, connected status, unlink button, and on-device Accessibility mode UI, though navigation links to `WhatsAppLinkPage` and `counter_reset_mode` / `whatsapp_mode` pickers are not currently exposed in the simplified `SettingsPage` / `HomePage` UI.)*

---

## 5. Native Kotlin Engine (`app/android/app/src/main/kotlin/cc/ubermensch/ctm/`)

### 5.1 Local SQLite Database (`Db.kt`: `autoreply.db`, `VERSION = 3`, WAL + FK enabled)

1. **`rules`**:
   - `id INTEGER PRIMARY KEY AUTOINCREMENT`, `position INTEGER NOT NULL`, `enabled INTEGER NOT NULL DEFAULT 1`, `name TEXT NOT NULL`, `attempt_min INTEGER`, `attempt_max INTEGER`, `time_start INTEGER`, `time_end INTEGER`, `contact_filter TEXT NOT NULL DEFAULT 'any'`, `channel TEXT NOT NULL`, `delay_seconds INTEGER`
2. **`rule_messages`**:
   - `id INTEGER PRIMARY KEY AUTOINCREMENT`, `rule_id INTEGER NOT NULL REFERENCES rules(id) ON DELETE CASCADE`, `position INTEGER NOT NULL`, `body TEXT NOT NULL`
   - Index: `idx_rule_messages(rule_id, position)`
3. **`missed_calls`**:
   - `id INTEGER PRIMARY KEY AUTOINCREMENT`, `number TEXT`, `e164 TEXT`, `contact_name TEXT`, `occurred_at INTEGER NOT NULL`, `attempt_index INTEGER`, `state TEXT NOT NULL` (`scheduled` | `cancelled` | `dispatched` | `skipped`), `cancel_reason TEXT`, `rule_id INTEGER`, `rule_name TEXT`, `dispatched_at INTEGER`
   - Indexes: `idx_missed_time(occurred_at DESC)`, `idx_missed_number(e164, occurred_at DESC)`
4. **`outbox`**:
   - `id INTEGER PRIMARY KEY AUTOINCREMENT`, `missed_call_id INTEGER REFERENCES missed_calls(id) ON DELETE CASCADE`, `rule_id INTEGER`, `message_index INTEGER NOT NULL DEFAULT 0`, `channel TEXT NOT NULL` (`sms` | `whatsapp`), `to_e164 TEXT NOT NULL`, `body TEXT NOT NULL`, `status TEXT NOT NULL` (`pending` | `sent` | `delivered` | `failed`), `error TEXT`, `scheduled_at INTEGER NOT NULL`, `sent_at INTEGER`, `delivered_at INTEGER`
   - Indexes: `idx_outbox_call(missed_call_id)`, `idx_outbox_time(scheduled_at DESC)`
5. **`settings`**:
   - `key TEXT PRIMARY KEY`, `value TEXT`
6. **`number_list`**:
   - `id INTEGER PRIMARY KEY AUTOINCREMENT`, `e164 TEXT NOT NULL UNIQUE`, `note TEXT`
7. **`health_events`**:
   - `id INTEGER PRIMARY KEY AUTOINCREMENT`, `kind TEXT NOT NULL`, `detail TEXT`, `created_at INTEGER NOT NULL`
   - Index: `idx_health_time(created_at DESC)`; capped to the most recent **500 rows** on every `logHealth` insert.
8. **`message_templates`**:
   - `id INTEGER PRIMARY KEY AUTOINCREMENT`, `body TEXT NOT NULL`, `created_at INTEGER NOT NULL`
   - Seeded when empty with `[activeDefaultMessage, "In a meeting right now — I'll call you back soon.", "Driving at the moment. I'll get back to you once I stop."]`.

### 5.2 Settings Keys (`Settings.kt` — stored in SQLite `settings` table)

| Key | Seeded Default | Fallback | Meaning |
|---|---|---|---|
| `master_enabled` | `"1"` | `true` | Master auto-reply on/off switch |
| `default_delay_seconds` | `"0"` | `0` | Wait before replying (`0` = immediate; otherwise exact alarm delay) |
| `default_sms_message` | `"Sorry, I missed your call. I'll get back to you shortly."` | `""` | Fallback SMS message when no rule matches |
| `default_sms_enabled` | `"1"` | `true` | Whether default SMS fallback is enabled |
| `counter_reset_mode` | `"answered"` | `"answered"` | Attempt counter reset: `answered`, `6h`, `12h`, `24h`, `7d`, `never` |
| `quiet_enabled` | `"0"` | `false` | Quiet hours enable |
| `quiet_start` | `"1380"` | `1380` | Quiet hours start minute of day (23:00) |
| `quiet_end` | `"480"` | `480` | Quiet hours end minute of day (08:00) |
| `daily_summary_enabled` | `"1"` | `true` | Daily summary notification enable |
| `daily_summary_minute` | `"1260"` | `1260` | Daily summary minute of day (21:00) |
| `theme` | `"dark"` | `"dark"` | `dark`, `light`, `system` |
| `whatsapp_mode` | `"bridge"` | `"bridge"` | `bridge` (server) or `device` (AccessibilityService) |
| `bridge_url` | `"https://ctm.ubermensch.cc"` | `"https://ctm.ubermensch.cc"` | Bridge base URL |
| `bridge_token` | *(unseeded)* | `""` | Device Bearer token from `/v1/devices` |
| `bridge_device_id` | *(unseeded)* | `""` | Device ID from `/v1/devices` |
| `bridge_session_id` | *(unseeded)* | `""` | Active WhatsApp bridge session ID |
| `default_country_code` | `"90"` | `"90"` | Default dialing code for local numbers without `+` |
| `dedupe_minutes` | `"10"` | `10` | Minimum minutes between replies to the same caller (`0` = off) |
| `list_mode` | `"off"` | `"off"` | `off`, `blocklist`, `allowlist` |
| `sim_subscription_id` | `"-1"` | `-1` | `-1` = system default SIM, else Android subscriptionId |
| `setup_complete` | `"0"` | `false` | Whether initial setup wizard was completed |

### 5.3 Transient Call State (`CallState.kt` — `SharedPreferences` `"call_state"`)
Persists `last_state` (`"IDLE"` | `"RINGING"` | `"OFFHOOK"`), `number` (`String?`), `ring_started` (`Long`), `answered` (`Boolean`), `last_handled_at` (`Long`) across process kills between broadcasts.

### 5.4 MethodChannel API (`cc.ubermensch.ctm/native` in `MainActivity.kt` & `NativeApi.kt`)
All `NativeApi` calls return JSON-encoded strings (errors map to `BridgeError.code`, `"sms_failed"`, `"invalid_input"`, `"invalid_state"`, `"native_error"`):
- **Lifecycle/Routing**: `takeInitialRoute` (returns `String?`), plus native->Flutter pushes `"navigate"` and `"permissionsChanged"`.
- **Status/Settings**: `getStatus`, `getSettings`, `setSetting` (side effects: starts/stops `WatchdogService` on `master_enabled`; reschedules daily summary on `daily_summary_*`).
- **Rules & Templates**: `getRules`, `saveRule`, `deleteRule`, `toggleRule`, `reorderRules`, `getTemplates`, `saveTemplate`, `deleteTemplate`.
- **Log & Outbox**: `getLog` (`limit`, `offset`, `dayStart`, `status`, `channel`), `getLogEntry`, `findEntryForOutbox`, `retryOutbox`, `clearHistory`.
- **Filtering**: `getNumberList`, `addNumber`, `removeNumber`.
- **Device & Helpers**: `getSetupStatus`, `requestPermissions`, `openSystemPage` (`battery`, `exact_alarms`, `autostart`, `battery_saver`, `accessibility`, app settings), `completeSetup`, `getSims`, `describeMessage` (`chars`, `parts`, `unicode`).
- **Bridge & Testing** (run asynchronously on a 2-thread executor): `bridgeRegister`, `bridgeCreateSession`, `bridgeSessionStatus`, `bridgePairingCode`, `bridgeStats`, `bridgeReconnect`, `bridgeLogout`, `testSend`.

### 5.5 Background Execution Pipeline

1. **Missed Call Detection (`PhoneStateReceiver.kt`, `CallLogReader.kt`, `PhoneNumbers.kt`)**:
   - `RINGING`: records `last_state="RINGING"`, stashes incoming number, ensures `WatchdogService` is running.
   - `OFFHOOK`: marks `answered=true`.
   - `IDLE`: if previous state was `RINGING` and `!answered` (and not a duplicate `IDLE` within `1000ms`), treats as missed call.
   - Resolves number from intent extra or falls back to `CallLog.Calls` (`MISSED_TYPE` / `REJECTED_TYPE` within last 60s).
   - Normalizes to E.164 digits via `PhoneNumbers.toE164` (rejects withheld/private/restricted IDs; short codes `<=6` digits kept; prefixes `default_country_code`; requires 7–15 digits).
   - Inserts `missed_calls` row (`state="scheduled"`). If `default_delay_seconds <= 0`, dispatches immediately via `WatchdogService.dispatch`; otherwise schedules an exact alarm via `AlarmScheduler.scheduleDispatch`.

2. **Exact Alarms & Watchdog (`AlarmScheduler.kt`, `MissedCallAlarmReceiver.kt`, `WatchdogService.kt`)**:
   - Uses `AlarmManager.setExactAndAllowWhileIdle(RTC_WAKEUP, ...)` if `canScheduleExactAlarms`, else falls back to `setAndAllowWhileIdle` and logs `"inexact_alarm"`.
   - `WatchdogService` runs as `START_STICKY` foreground service (`IMPORTANCE_MIN` channel `"ongoing"`) with a single-thread executor and 2-minute `PARTIAL_WAKE_LOCK` during dispatch/retry.

3. **Cancellation / Veto Order (`Dispatcher.kt`, `RuleEngine.kt`, `CallLogReader.kt`)**:
   1. Missing `e164` -> `cancelled` (`"caller id was withheld"`)
   2. `!master_enabled` -> `cancelled` (`"auto-reply is switched off"`)
   3. Quiet hours active (`quiet_enabled == "1"` within `quiet_start..quiet_end`, handles midnight wrap) -> `cancelled` (`"quiet hours"`)
   4. Number list (`number_list` compared on last 9 digits): blocklist match or allowlist miss -> `cancelled`
   5. Call log check (`CallLogReader.handledSince` scanning last 40 calls after `occurredAt`): `OUTGOING_TYPE` -> `"you called them back"`; `INCOMING_TYPE` -> `"you answered a later call"`
   6. Repeat guard (`dedupe_minutes`, default 10): prior `sent`/`delivered` outbox row to same last-9-digit number within window -> `cancelled`

4. **Attempt Counting & Rule Matching (`RuleEngine.kt`)**:
   - Computes `attemptIndex` since `boundary` (`answered`: last answered incoming or >0s outgoing call; or `6h`/`12h`/`24h`/`7d`; or `never` = `0`).
   - Queries enabled rules ordered by **timed rules first** (`CASE WHEN time_start IS NOT NULL AND time_end IS NOT NULL THEN 0 ELSE 1 END ASC`), then `position ASC, id ASC`.
   - First matching rule wins (checking `attemptMin`/`attemptMax`, `timeStart`/`timeEnd` with midnight wrap, `contactFilter` `any`/`known`/`unknown`, non-empty messages).
   - If no rule matches and `default_sms_enabled == "1"` with non-blank `default_sms_message`, synthesizes a `"Default SMS"` SMS match.
   - If nothing matches, marks `missed_calls.state = "skipped"`.

5. **Dispatch & Delivery (`Dispatcher.kt`, `SmsSender.kt`, `SmsResultReceiver.kt`, `BridgeClient.kt`, `WhatsAppAutomationService.kt`)**:
   - Marks `missed_calls.state = "dispatched"`. Expands `channel == "both"` into `["sms", "whatsapp"]`, sending each message/channel pair with a `3,000ms` delay between sends.
   - **SMS**: Divides message via `SmsManager` (selected by `sim_subscription_id` if >= 0), fires per-part `PendingIntent`s to `SmsResultReceiver` (`ACTION_SENT` updates `sent`/`failed`; `ACTION_DELIVERED` updates `delivered`). Failures trigger `Notifications.replyFailed` deep-linking to `/log/outbox/<id>`.
   - **WhatsApp (Bridge mode)**: Blocking HTTPS `POST /v1/send` (`10s` connect, `30s` read timeout).
   - **WhatsApp (Device mode)**: Launches `https://api.whatsapp.com/send?phone=...&text=...` into `com.whatsapp`/`com.whatsapp.w4b`, watches up to `20s` via `WhatsAppAutomationService` for node ID `com.whatsapp:id/send` or `com.whatsapp.w4b:id/send`, clicks Send, then performs `GLOBAL_ACTION_BACK` after `700ms`.

6. **Daily Summary, Boot Recovery & OEM Helpers (`DailySummaryReceiver.kt`, `BootReceiver.kt`, `DeviceSetup.kt`)**:
   - Daily summary fires at `daily_summary_minute` (21:00 default), re-arms tomorrow, and posts a notification if `missed + sent + failed > 0` for today.
   - `BootReceiver` and `MainActivity.onCreate` call `AlarmScheduler.rescheduleAll` (re-arming daily summary and any `missed_calls` still in `scheduled` state, firing overdue ones in 5s) and start `WatchdogService`.
   - `DeviceSetup` detects Xiaomi/Redmi/POCO and provides intents for MIUI Autostart (`com.miui.securitycenter`), MIUI Battery Saver (`com.miui.powerkeeper`), Android Battery Optimization exemption, Exact Alarm settings, and App Info.

---

## 6. WhatsApp Bridge Server (`server/`)

### Runtime & Dependencies (`server/package.json`, `server/src/index.ts`, `server/src/config.ts`)
- **Stack**: Node.js `>=20.0.0`, TypeScript, `fastify@^4.28.1`, `baileys@6.7.24` (pinned), `better-sqlite3@^11.10.0`, `@hapi/boom@^10.0.1`, `@fastify/static@^7.0.4`, `pino@^9.6.0`, `qrcode@^1.5.4`.
- **Fastify setup**: `trustProxy: true`, `bodyLimit: 64 KiB`, custom `application/x-www-form-urlencoded` parser (treats empty bodies from Java `HttpURLConnection` as `{}` or parses JSON).
- **Environment Variables**:
  - `CTM_SECRET` (**required**; HMAC-SHA256 secret for hashing device and link tokens)
  - `CTM_DATA_DIR` (default `./data`, holds `bridge.db`)
  - `CTM_HOST` (`127.0.0.1`), `CTM_PORT` (`9410`)
  - `CTM_PUBLIC_URL` (`https://ctm.ubermensch.cc`)
  - `CTM_LINK_TTL_SECONDS` (`600`), `CTM_RECONNECT_MIN_MS` (`1000`), `CTM_RECONNECT_MAX_MS` (`60000`), `CTM_SEND_TIMEOUT_MS` (`25000`), `CTM_LOG_LEVEL` (`info`).
- **Startup**: Listens on host:port, calls `sessions.resumeAll()` for `connected`/`disconnected`/`pairing` sessions, purges expired link tokens (>24h past expiry) hourly.

### Server SQLite Schema (`server/src/db.ts`, `bridge.db`, WAL + FK)
1. `devices`: `id`, `name`, `token_hash UNIQUE`, `created_at`, `last_seen_at`
2. `invites`: `code PK`, `label`, `created_at`, `expires_at`, `used_by`, `used_at`
3. `sessions`: `id PK`, `device_id`, `phone`, `status` (`pending|pairing|connected|disconnected|logged_out`), `jid`, `created_at`, `connected_at`, `last_seen_at`, `messages_sent`, `last_error`
4. `link_tokens`: `token_hash PK`, `session_id`, `created_at`, `expires_at`, `consumed_at`
5. `auth_keys`: `(session_id, category, key_id) PK`, `value` — SQLite-backed Signal/Baileys auth store (`auth-state.ts`, replacing multi-file auth)
6. `sent_messages`: `id PK`, `session_id`, `device_id`, `to_number`, `body`, `wa_message_id`, `status` (`sent|failed`), `error`, `created_at`

### HTTP & SSE Endpoints
- `GET /healthz` -> `{ ok: true, uptime }`
- `POST /v1/devices` (no auth) -> redeems single-use invite (`XXXX-XXXX-XXXX`, generated via `npm run invite`) -> returns `{ deviceId, token, name }`
- `GET /v1/me` (Bearer token) -> device info + active session
- `GET /v1/stats` (Bearer token) -> `{ linked, connected, canReconnect, status, phone, jid, connectedAt, lastSeenAt, messagesSent, messagesSentLast24h, lastError }`
- `POST /v1/sessions` (Bearer token, `{ phone }`) -> destroys prior active session, starts Baileys socket, returns `{ sessionId, phone, linkUrl, expiresAt, expiresInSeconds }`
- `GET /v1/sessions/:id`, `POST /v1/sessions/:id/pairing-code`, `GET /v1/sessions/:id/stream` (SSE), `POST /v1/sessions/:id/logout` (Bearer token + ownership)
- `POST /v1/reconnect` (Bearer token) -> reconnects existing creds or `409 needs_pairing`
- `POST /v1/send` (Bearer token, `{ to, text }`) -> checks `sock.onWhatsApp(...)`, sends via `sock.sendMessage` within `CTM_SEND_TIMEOUT_MS`, logs `sent_messages`, returns `{ ok: true, messageId }` (or `503 not_connected`, `502 not_on_whatsapp | timeout | send_failed`)
- **Public one-time browser pairing routes** (`/link/:token`, `/link/:token/state`, `/link/:token/stream` SSE, `/link/:token/pairing-code`): serves `server/web/link.html` (QR code + 8-char pairing code tabs, auto-consumed on `connection === 'open'`).
- **SSE Events (`events.ts`, `sse.ts`)**: `status`, `qr` (data URL), `pairing-code`, `connected`, `closed` + `: ping` every 25s.

### Baileys Session Lifecycle (`server/src/wa.ts`)
- Uses `Browsers.ubuntu('Chrome')`, `markOnlineOnConnect: false`, `syncFullHistory: false`, `generateHighQualityLinkPreview: false`.
- Handles `DisconnectReason.restartRequired` (`515`, immediate restart), `loggedOut` (wipes `auth_keys`), `forbidden`/`connectionReplaced` (stops auto-retry, keeps creds), and transient closes (exponential backoff `1s..60s`).

---

## 7. Deployment, Landing Site & Motion Film

### Production Deployment (`deploy/`)
- **systemd (`ctm-bridge.service`)**: Runs `/usr/bin/node /opt/mobile/server/dist/index.js` as user `ctm`, `Restart=always`, `MemoryMax=768M`, strict filesystem hardening (`ProtectSystem=strict`, `ReadWritePaths=/opt/mobile/server/data`).
- **nginx (`nginx-ctm.ubermensch.cc.conf`)**: TLS termination for `ctm.ubermensch.cc` (Let's Encrypt), serves static `/opt/mobile/site`, streams `/explainer.mp4` (`Accept-Ranges bytes`), serves `/download/*.apk` as `application/vnd.android.package-archive`, and proxies `/v1/`, `/link/`, `/healthz` + unbuffered 1h-timeout SSE streams to `127.0.0.1:9410`.

### Landing Page (`site/index.html`)
- Static responsive page with `#top` hero, embedded `/explainer.mp4` (`poster="/poster.jpg"`), `#how` (4 steps), `#features` (6 highlights), `#download` (per-ABI APK links + client-side `HEAD` size fetch + Android ABI auto-tagging `"Your device"`), `#contact` (`qiyascc` on WhatsApp/Telegram/Instagram), and `#faq` (6 accordions).

### Motion Explainer (`motion/`)
- Remotion project rendering `Explainer` (`1280×720`, 30fps, 720 frames / 24s) and `ExplainerSquare` (`1080×1080`, 30fps, 720 frames) across 6 scenes (`MissedCall` 4.0s -> `AngryMessages` 5.5s -> `TitleCard` 3.0s -> `CallAgain` 3.5s -> `AutoReply` 5.5s -> `Outro` 2.5s).

---

## 8. Important Current State, Quirks & Gaps (Useful for AI Critique)

1. **Unexposed UI paths for existing backend features**:
   - `NativeApi` and `BridgeClient` implement full WhatsApp Bridge registration/pairing/stats/reconnect/logout, `whatsapp_mode` (`bridge` vs `device`), and `counter_reset_mode`, and `WhatsAppLinkPage` exists in `app/lib/pages/whatsapp_link_page.dart`, **but the current `HomePage` / `SettingsPage` UI does not currently link to `WhatsAppLinkPage` or expose `whatsapp_mode` / `counter_reset_mode` / `default_country_code` controls** (unless a rule is created with `whatsapp`/`both` in `RuleEditorPage`).
2. **Legacy naming inconsistencies**:
   - `README.md`, `site/index.html`, and `motion/` still refer to **Autoreply / Qiyas CC**, whereas the app UI and manifest are branded **ReplyX** (`Built by Arunaw Rishe M and Srishanth PM` in `SettingsPage`).
   - Default `default_country_code` is `"90"` (Turkey), and `MessageShape` comments reference Turkish UCS-2 characters.
   - `site/index.html` APK filenames (`Autoreply-*.apk`) differ from `build.bat` (`ReplyX.apk`).
3. **Dialog font fallback**:
   - `CupertinoAlertDialog` and `CupertinoActionSheet` in Flutter hardcode `CupertinoSystemText`/`CupertinoSystemDisplay`, which ignore `CupertinoThemeData.textTheme.textStyle.fontFamily` (`Inter`) on Android and fall back to the device system font inside alert dialogs.
4. **Synchronous `retryOutbox` on main thread**:
   - `NativeApi.kt` invokes `retryOutbox` via `reply` (main thread) rather than `replyAsync` (background thread pool), which would throw `NetworkOnMainThreadException` if retrying a failed WhatsApp bridge message from `DetailPage`.
5. **Dual-SIM / country-code UX**:
   - `default_country_code` is hardcoded to `"90"` in `Db.seedDefaults()` with no Settings UI to change it, which affects local number normalization (`PhoneNumbers.toE164`) for users outside `+90` when callers lack an international prefix.
6. **Distribution & Play Store constraints**:
   - Uses `SEND_SMS`, `READ_CALL_LOG`, `READ_PHONE_STATE`, and `BIND_ACCESSIBILITY_SERVICE`, which restrict Google Play distribution (designed for direct APK sideloading).
   - `build.gradle.kts` falls back to the debug keystore if `app/android/key.properties` is absent.
