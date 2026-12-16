# ReplyX Architecture

## 1. System Boundaries
ReplyX separates presentation (`app/lib/`), native Android automation (`app/android/app/src/main/kotlin/cc/ubermensch/ctm/`), and the optional preserved WhatsApp bridge (`server/`):
- **Flutter UI**: Thin Cupertino client (`AppController` + `Native` MethodChannel adapter). Holds no persistent business state; uses keyset cursor pagination for call history.
- **Native Kotlin Engine**: Owns `autoreply.db` (SQLite WAL), call-state correlation (`call_state` SharedPreferences), exact alarms, foreground execution (`WatchdogService`), Quick Settings tile (`ReplyXTileService`), home-screen widget (`ReplyXWidgetProvider`), encrypted backups (`BackupCrypto`), and SMS transport. Runs reliably with no Flutter engine active.
- **MethodChannel (`cc.ubermensch.ctm/native`)**: Exchanges JSON-encoded payloads; cryptographic backup export/import, retries, and network-bound operations execute on a 2-thread executor (`io`) off the main thread.

## 2. Call-to-Reply Execution Pipeline
1. `PhoneStateReceiver` intercepts `PHONE_STATE` broadcasts:
   - `RINGING` -> `CallState.onRinging` (synchronous `commit()`), warms `WatchdogService`, logs `"ringing"` via `goAsync()`.
   - `OFFHOOK` -> `CallState.onOffHook` (tracks call-waiting separately via `waiting_number` / `waiting_ring_started`).
   - `IDLE` -> `CallState.onIdle` settles ring-without-answer and deduplicates replay bursts. Heavy CallLog/Contacts/DB work runs off the main thread inside `goAsync()`.
2. `PhoneStateReceiver.processMissedCall`:
   - Checks `Settings.isEffectivelyPaused`.
   - Queries `CallLogReader.latestMissedEntry` anchored strictly to `[ringStartedAt - 2s, now]`, checking `NUMBER_PRESENTATION` and `expectedNumber` so withheld calls never hijack prior callers' rows.
   - Validates and normalizes destination via Google `libphonenumber` (`PhoneNumbers.classify`), rejecting withheld, alphanumeric, emergency, short code, toll-free/premium/service, invalid, and own SIM numbers.
   - Inserts into `missed_calls` idempotently using unique partial index `event_key = "<e164>:<ringBucket>"` (`CONFLICT_IGNORE`) and persists `dispatch_due_at` and `expires_at`.
3. `Dispatcher.dispatch`:
   - Atomically claims `missed_calls` (`scheduled -> dispatching`) and enforces `expires_at`, CallLog settle window, `listVeto`, `CallLogReader.handledSince`, `dedupeVeto`, quiet hours, single-query `RuleEngine.match`, and `SafetyLimits` (per-caller daily cap, 5-minute burst cap, and daily SMS cap).
   - Renders placeholders (`TemplateEngine.render`), persists `outbox` (`dispatching` + `dispatch_uid`) and `outbox_parts` before invoking `SmsSender.send`.
4. `SmsResultReceiver` reconciles per-part `ACTION_SENT` and `ACTION_DELIVERED` broadcasts via `goAsync()` transactionally into `outbox_parts` and updates `outbox.status` (`submitted` -> `partially_sent` -> `sent` -> `partially_delivered` -> `delivered` or `failed`). Safe transient radio retries (`NO_SERVICE`, `RADIO_OFF`) are scheduled ONLY when zero parts succeeded (`parts_sent == 0 && parts_delivered == 0`).
5. `AlarmScheduler.rescheduleAll`:
   - Uses namespace-partitioned `PendingIntent` request codes (zero hash collisions), preserves per-rule `dispatch_due_at`, resets abandoned `dispatching` rows safely, expires stale calls, and re-arms surviving `outbox` retry alarms across reboots and `TIME_SET` / `TIMEZONE_CHANGED`.

## 3. Database Schema (`autoreply.db`, Version 5)
- `rules` + `rule_messages` (cascade delete)
- `missed_calls` (indexed on `occurred_at DESC`, `(e164, occurred_at DESC)`, `(state, occurred_at)`, `(callback_done, occurred_at DESC)`, unique partial index on `event_key`)
- `outbox` + `outbox_parts` (cascade delete; indexed on `(to_e164, status, sent_at DESC)`, `(to_e164, scheduled_at DESC)`, `(status, sent_at)`, and partial `(status, next_retry_at)`)
- `settings`, `number_list` (unique `e164`), `message_templates`
- `health_events` (bounded prune keeping at most 500 recent diagnostics events via indexed `OFFSET 500` scan)

Schema migrations from v1 -> v2 -> v3 -> v4 -> v5 are additive (`addColumnIfMissing`, `CREATE INDEX IF NOT EXISTS`, `CONFLICT_IGNORE` settings) and preserve all existing user data and excluded WhatsApp channels.
