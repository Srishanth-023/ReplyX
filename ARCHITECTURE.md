# ReplyX Architecture

## 1. System Boundaries
ReplyX separates presentation (`app/lib/`), native Android automation (`app/android/app/src/main/kotlin/cc/ubermensch/ctm/`), and the optional WhatsApp bridge (`server/`):
- **Flutter UI**: Thin Cupertino client (`AppController` + `Native` MethodChannel client). Holds no persistent business state.
- **Native Kotlin Engine**: Owns `autoreply.db` (SQLite WAL), call-state correlation (`call_state` SharedPreferences), exact alarms, foreground execution (`WatchdogService`), SMS transport, and notifications. Runs reliably with no Flutter engine active.
- **MethodChannel (`cc.ubermensch.ctm/native`)**: Exchanges JSON-encoded payloads; network-bound operations (`retryOutbox`, `bridge*`, `testSend`) execute on a 2-thread executor (`io`) and post results back to the main looper.

## 2. Call-to-Reply Execution Pipeline
1. `PhoneStateReceiver` intercepts `PHONE_STATE` broadcasts:
   - `RINGING` -> `CallState.onRinging` (synchronous `commit()`), logs `"ringing"`, warms `WatchdogService`.
   - `OFFHOOK` -> `CallState.onOffHook` (handles call-waiting separately via `waiting_number` / `waiting_ring_started`).
   - `IDLE` -> `CallState.onIdle` validates ring-without-answer, deduplicates exact ring-session replays.
2. `PhoneStateReceiver.handleMissedCall`:
   - Checks `Settings.isEffectivelyPaused`.
   - Queries `CallLogReader.latestMissedEntry` for missing numbers and incoming SIM `subscriptionId`.
   - Classifies destination via `PhoneNumbers.classify` (rejects withheld, alphanumeric, emergency, short code, premium/toll-free, invalid, or own SIM numbers).
   - Filters `answered` and (unless enabled) `rejected` outcomes.
   - Inserts into `missed_calls` idempotently using unique `event_key = "<e164>:<ringBucket>"` (`CONFLICT_IGNORE`).
   - Computes effective delay and `expires_at`, then dispatches immediately (`WatchdogService.dispatch`) or arms `AlarmScheduler.scheduleDispatch`.
3. `Dispatcher.dispatch`:
   - Atomically claims `missed_calls` (`scheduled -> dispatching`).
   - Enforces `expires_at`, settles `CallLog` outcome if `unknown`, checks `listVeto`, `CallLogReader.handledSince`, `dedupeVeto`, quiet hours + `allow_in_quiet_hours`, `RuleEngine.match`, and `SafetyLimits`.
   - Renders placeholders (`TemplateEngine.render`), persists `outbox` (`dispatch_uid`) and `outbox_parts` before calling `SmsSender.send`.
4. `SmsResultReceiver` reconciles per-part `ACTION_SENT` and `ACTION_DELIVERED` broadcasts transactionally into `outbox_parts` and aggregates `outbox.status` (`submitted` -> `partially_sent` -> `sent` -> `partially_delivered` -> `delivered` or `failed`). Safe transient radio failures (`NO_SERVICE`, `RADIO_OFF`) can schedule bounded retries via `AlarmScheduler.scheduleOutboxRetry`.

## 3. Database Schema (`autoreply.db`, Version 4)
- `rules` + `rule_messages` (cascade delete)
- `missed_calls` (indexed on `occurred_at DESC`, `(e164, occurred_at DESC)`, `(state, occurred_at)`, unique partial index on `event_key`)
- `outbox` + `outbox_parts` (cascade delete; tracks per-part status and retry attempts)
- `settings` (key/value configuration)
- `number_list` (unique `e164` allowlist/blocklist)
- `message_templates` (reusable SMS templates)
- `health_events` (bounded O(1)-pruned last 500 diagnostic events)

Schema migrations from v1 -> v2 -> v3 -> v4 are additive (`addColumnIfMissing`, `CREATE INDEX IF NOT EXISTS`, `CONFLICT_IGNORE` settings) and preserve all existing user data.
