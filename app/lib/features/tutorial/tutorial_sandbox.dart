import 'package:flutter/foundation.dart';

import '../../native.dart';

/// Event emitted when user performs a verified sandbox action during the tutorial.
@immutable
class TutorialInteractionEvent {
  const TutorialInteractionEvent(this.kind, {this.detail});

  final String kind;
  final String? detail;
}

/// Complete in-memory simulation backend for ReplyX interactive tutorials.
///
/// Never touches SQLite, `SmsManager`, `BridgeClient`, `LocalWhatsAppClient`,
/// `AlarmManager`, Android permissions, or live background services.
class TutorialSandbox extends ChangeNotifier implements ReplyXBackend {
  TutorialSandbox({String theme = 'dark'}) {
    _settings = {
      'master_enabled': '1',
      'pause_until': '0',
      'default_delay_seconds': '0',
      'default_sms_message':
          "Sorry, I missed your call. I'll get back to you shortly.",
      'default_sms_enabled': '1',
      'default_channel': 'sms',
      'counter_reset_mode': 'answered',
      'quiet_enabled': '0',
      'quiet_start': '1380',
      'quiet_end': '480',
      'daily_summary_enabled': '1',
      'daily_summary_minute': '1260',
      'theme': theme,
      'whatsapp_mode': 'bridge',
      'whatsapp_enabled': '1',
      'whatsapp_fallback_to_sms': '0',
      'bridge_consent_accepted': '0',
      'bridge_url': 'https://ctm.ubermensch.cc',
      'default_country_code': 'auto',
      'dedupe_minutes': '10',
      'list_mode': 'off',
      'sim_subscription_id': '-1',
      'setup_complete': '1',
      'auto_cut_on_schedule': '1',
      'reply_on_rejected': '0',
      'reply_expiry_minutes': '60',
      'rule_priority_mode': 'timed_first',
      'availability_reason': 'in a meeting',
      'fallback_name': 'there',
      'callback_eta_minutes': '15',
      'max_replies_per_number_day': '5',
      'max_sms_per_day': '50',
      'auto_retry_sms': '1',
      'notification_privacy': 'full',
      'history_retention_days': '30',
      'active_mode_id': '0',
    };
    _seedData();
  }

  late Map<String, String> _settings;
  int _pauseUntil = 0;
  int _activeModeId = 0;
  bool _accessibilityEnabled = false;
  bool _bridgeLinked = true;
  bool _localLinked = false;
  int _nextId = 100;

  late List<Rule> _rules;
  late List<MessageTemplate> _templates;
  late List<ModeItem> _modes;
  late List<FavoritePerson> _favorites;
  late List<ListedNumber> _numbers;
  late List<_SandboxCallRecord> _calls;
  final List<String> _prohibitedOpAudit = [];

  TutorialInteractionEvent? _lastInteraction;
  String? _statusNotice;

  TutorialInteractionEvent? get lastInteraction => _lastInteraction;
  String? get statusNotice => _statusNotice;
  List<String> get prohibitedOpAudit => List.unmodifiable(_prohibitedOpAudit);
  List<LogEntry> get recentEntries =>
      _calls.map((c) => c.toEntry()).toList(growable: false);

  static const _demoContacts = <PhoneContact>[
    PhoneContact(
      name: 'Alex (Demo)',
      e164: '+15550199001',
      pretty: '+1 (555) 019-9001',
    ),
    PhoneContact(
      name: 'Jamie (Demo)',
      e164: '+15550199002',
      pretty: '+1 (555) 019-9002',
    ),
    PhoneContact(
      name: 'Family Contact (Demo)',
      e164: '+15550199003',
      pretty: '+1 (555) 019-9003',
    ),
    PhoneContact(
      name: 'Work Contact (Demo)',
      e164: '+15550199004',
      pretty: '+1 (555) 019-9004',
    ),
  ];

  void reset({String? preserveTheme}) {
    final activeTheme = preserveTheme ?? _settings['theme'] ?? 'dark';
    _settings['master_enabled'] = '1';
    _settings['pause_until'] = '0';
    _settings['default_delay_seconds'] = '0';
    _settings['default_sms_message'] =
        "Sorry, I missed your call. I'll get back to you shortly.";
    _settings['default_sms_enabled'] = '1';
    _settings['default_channel'] = 'sms';
    _settings['quiet_enabled'] = '0';
    _settings['list_mode'] = 'off';
    _settings['whatsapp_mode'] = 'bridge';
    _settings['whatsapp_enabled'] = '1';
    _settings['whatsapp_fallback_to_sms'] = '0';
    _settings['theme'] = activeTheme;
    _pauseUntil = 0;
    _activeModeId = 0;
    _accessibilityEnabled = false;
    _bridgeLinked = true;
    _localLinked = false;
    _lastInteraction = null;
    _statusNotice = null;
    _seedData();
    notifyListeners();
  }

  void _emitInteraction(String kind, {String? detail}) {
    _lastInteraction = TutorialInteractionEvent(kind, detail: detail);
    notifyListeners();
  }

  void _seedData() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _modes = const [
      ModeItem(
        id: 1,
        name: 'Meeting',
        templateId: 1,
        templateBody: "In a meeting right now (Demo) — I'll call you back.",
      ),
      ModeItem(
        id: 2,
        name: 'Driving',
        templateId: 2,
        templateBody: "Driving safely right now (Demo). I'll reply soon.",
      ),
    ];
    _templates = [
      MessageTemplate(
        id: 1,
        body: "Sorry, I missed your call. I'll get back to you shortly.",
        createdAt: now - 7200000,
      ),
      MessageTemplate(
        id: 2,
        body:
            "Hi {name}, I'm {reason} right now and will call you back in {callback_time}.",
        createdAt: now - 3600000,
        modeId: 1,
        modeName: 'Meeting',
      ),
    ];
    _rules = [
      Rule(
        id: 1,
        name: 'Work hours (Demo)',
        enabled: true,
        timeStart: 9 * 60,
        timeEnd: 18 * 60,
        daysOfWeek: const [1, 2, 3, 4, 5],
        channel: 'sms',
        messages: const [
          "Hi {name}, I'm at work right now (Demo). Will call back in {callback_time}.",
        ],
      ),
      Rule(
        id: 2,
        name: 'Urgent 2nd attempt (Demo)',
        enabled: true,
        attemptMin: 2,
        contactFilter: 'known',
        channel: 'sms',
        allowInQuietHours: true,
        messages: const ['Saw your second call (Demo) — stepping out shortly.'],
      ),
    ];
    _favorites = [
      FavoritePerson(
        id: 1,
        e164: '+15550199003',
        pretty: '+1 (555) 019-9003',
        displayName: 'Family Contact (Demo)',
        messages: const [
          FavoriteMessage(
            id: 1,
            favoriteId: 1,
            body: 'Calling you right back shortly! (Demo)',
            isSelected: true,
          ),
        ],
      ),
    ];
    _numbers = [
      const ListedNumber(
        id: 1,
        e164: '+15550199004',
        pretty: '+1 (555) 019-9004',
        note: 'Work Contact (Demo)',
      ),
    ];
    _calls = [
      _SandboxCallRecord(
        id: 1,
        display: 'Alex (Demo)',
        e164: '+15550199001',
        occurredAt: now - 120_000,
        attemptIndex: 1,
        state: 'dispatched',
        ruleName: 'Default SMS (Demo)',
        callOutcome: 'missed',
        callbackDone: false,
        explanation:
            "Demo: Missed call matched 'Default SMS' and simulated carrier delivery.",
        messages: [
          OutboxMessage(
            id: 101,
            channel: 'sms',
            body:
                "[Demo] Sorry, I missed your call. I'll get back to you shortly.",
            status: 'delivered',
            scheduledAt: now - 119_000,
            sentAt: now - 118_000,
            deliveredAt: now - 115_000,
          ),
        ],
      ),
      _SandboxCallRecord(
        id: 2,
        display: 'Jamie (Demo)',
        e164: '+15550199002',
        occurredAt: now - 600_000,
        attemptIndex: 1,
        state: 'scheduled',
        ruleName: 'Delayed reply (Demo)',
        callOutcome: 'missed',
        callbackDone: false,
        explanation:
            'Demo: Pending 2-minute delay so you can cancel if you call Jamie back.',
        messages: [
          OutboxMessage(
            id: 102,
            channel: 'sms',
            body: '[Demo] Will call you back shortly.',
            status: 'pending',
            scheduledAt: now + 90_000,
          ),
        ],
      ),
      _SandboxCallRecord(
        id: 3,
        display: 'Family Contact (Demo)',
        e164: '+15550199003',
        occurredAt: now - 1_800_000,
        attemptIndex: 1,
        state: 'dispatched',
        ruleName: 'Work hours (Demo)',
        callOutcome: 'missed',
        callbackDone: true,
        explanation:
            'Demo: Handed to simulated carrier (sent) — callback completed.',
        messages: [
          OutboxMessage(
            id: 103,
            channel: 'sms',
            body: '[Demo] Calling you right back shortly!',
            status: 'sent',
            scheduledAt: now - 1_799_000,
            sentAt: now - 1_798_000,
          ),
        ],
      ),
      _SandboxCallRecord(
        id: 4,
        display: 'Work Contact (Demo)',
        e164: '+15550199004',
        occurredAt: now - 3_600_000,
        attemptIndex: 1,
        state: 'cancelled',
        ruleName: 'Default SMS (Demo)',
        cancelReason: 'you called them back',
        callOutcome: 'missed',
        callbackDone: true,
        explanation:
            'Demo: Cancelled before dispatch because you returned the call.',
        messages: const [],
      ),
      _SandboxCallRecord(
        id: 5,
        display: 'Alex (Demo)',
        e164: '+15550199001',
        occurredAt: now - 7_200_000,
        attemptIndex: 2,
        state: 'dispatched',
        ruleName: 'Urgent 2nd attempt (Demo)',
        callOutcome: 'missed',
        callbackDone: false,
        explanation:
            'Demo: Simulated no-service failure; tap Try again in details to simulate retry.',
        messages: [
          OutboxMessage(
            id: 105,
            channel: 'sms',
            body: '[Demo] Saw your second call — stepping out shortly.',
            status: 'failed',
            error: 'No cellular service (Demo simulation)',
            scheduledAt: now - 7_199_000,
          ),
        ],
      ),
    ];
  }

  /// Deterministic Chapter G action: simulates missed call -> rule match -> simulated reply.
  LogEntry simulateMissedCall() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = ++_nextId;
    final body = _settings['default_sms_message'] ?? '';
    final record = _SandboxCallRecord(
      id: id,
      display: 'Alex (Demo)',
      e164: '+15550199001',
      occurredAt: now,
      attemptIndex: 1,
      state: 'dispatched',
      ruleName: _rules.isNotEmpty ? _rules.first.name : 'Default SMS (Demo)',
      callOutcome: 'missed',
      callbackDone: false,
      explanation:
          'Practice simulation: Alex (Demo) missed call -> Rule evaluated -> Simulated reply dispatched (no real message sent).',
      messages: [
        OutboxMessage(
          id: ++_nextId,
          channel: _settings['default_channel'] == 'whatsapp'
              ? 'whatsapp'
              : 'sms',
          body: '[Demo] $body',
          status: 'sent',
          scheduledAt: now,
          sentAt: now + 400,
        ),
      ],
    );
    _calls.insert(0, record);
    _statusNotice = 'Simulated reply logged for Alex (Demo). No real SMS sent.';
    _emitInteraction('simulateMissedCall', detail: '$id');
    return record.toEntry();
  }

  /// Prepares or updates a pending reply so Chapter H can practice callback cancellation.
  int ensurePendingCallbackCall() {
    final existing = _calls.cast<_SandboxCallRecord?>().firstWhere(
      (c) => c!.state == 'scheduled',
      orElse: () => null,
    );
    if (existing != null) return existing.id;
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = ++_nextId;
    _calls.insert(
      0,
      _SandboxCallRecord(
        id: id,
        display: 'Jamie (Demo)',
        e164: '+15550199002',
        occurredAt: now,
        attemptIndex: 1,
        state: 'scheduled',
        ruleName: 'Delayed reply (Demo)',
        callOutcome: 'missed',
        callbackDone: false,
        explanation:
            'Demo: Pending scheduled reply waiting 60s before dispatch.',
        messages: [
          OutboxMessage(
            id: ++_nextId,
            channel: 'sms',
            body: '[Demo] Will call you back shortly.',
            status: 'pending',
            scheduledAt: now + 60_000,
          ),
        ],
      ),
    );
    notifyListeners();
    return id;
  }

  /// Deterministic Chapter H action: simulates calling Jamie back before dispatch.
  void simulateCallbackCancellation() {
    final targetId = ensurePendingCallbackCall();
    final idx = _calls.indexWhere((c) => c.id == targetId);
    if (idx < 0) return;
    final cur = _calls[idx];
    _calls[idx] = _SandboxCallRecord(
      id: cur.id,
      display: cur.display,
      e164: cur.e164,
      occurredAt: cur.occurredAt,
      attemptIndex: cur.attemptIndex,
      state: 'cancelled',
      ruleName: cur.ruleName,
      cancelReason: 'you called them back',
      callOutcome: cur.callOutcome,
      callbackDone: true,
      explanation:
          'Demo: Cancelled automatically because you called Jamie (Demo) back before dispatch.',
      messages: const [],
    );
    _statusNotice = 'Pending reply to Jamie (Demo) cancelled cleanly.';
    _emitInteraction('simulateCallback', detail: '$targetId');
  }

  AppStatus _buildStatus() {
    final dispatched = _calls.where((c) => c.state == 'dispatched').length;
    final failed = _calls
        .where((c) => c.messages.any((m) => m.status == 'failed'))
        .length;
    final cancelled = _calls.where((c) => c.state == 'cancelled').length;
    final skipped = _calls.where((c) => c.state == 'skipped').length;
    final pendingCallbacks = _calls
        .where((c) => !c.callbackDone && c.e164 != null)
        .length;
    final activeMode = _modes.cast<ModeItem?>().firstWhere(
      (m) => m!.id == _activeModeId,
      orElse: () => null,
    );

    return AppStatus(
      appVersion: '1.0.2 (Practice)',
      settings: Map<String, String>.from(_settings),
      today: DayCounts(
        missed: _calls.length,
        sent: dispatched,
        failed: failed,
        cancelled: cancelled,
        skipped: skipped,
      ),
      health: Health(
        ringsSeen: _calls.length,
        alarmsFired: dispatched,
        watchdogRestarts: 0,
        startRefusals: 0,
        lastEventKind: 'demo_ready',
        lastEventAt: DateTime.now().millisecondsSinceEpoch,
        pendingOutbox: _calls.where((c) => c.state == 'scheduled').length,
        pendingCallbacks: pendingCallbacks,
        smsReady: true,
        permissionsGranted: true,
        batteryUnrestricted: true,
        exactAlarms: true,
      ),
      bridgeLinked: _bridgeLinked,
      localWaLinked: _localLinked,
      whatsappInstalled: true,
      accessibilityEnabled: _accessibilityEnabled,
      setupComplete: true,
      recent: _calls.take(5).map((c) => c.toEntry()).toList(),
      resolvedCountryCode: '1',
      pauseUntil: _pauseUntil,
      activeModeId: _activeModeId,
      activeModeName: activeMode?.name,
      activeModeTemplate: activeMode?.templateBody,
      favoritesCount: _favorites.length,
      templatesCount: _templates.length,
    );
  }

  RulesPayload _buildRulesPayload() {
    final conflicts = <String>[];
    for (var i = 0; i < _rules.length; i++) {
      final a = _rules[i];
      if (!a.enabled) continue;
      if (a.attemptMin == null &&
          a.attemptMax == null &&
          a.timeStart == null &&
          a.specificNumbers.isEmpty &&
          a.contactFilter == 'any' &&
          i < _rules.length - 1) {
        conflicts.add(
          "'${a.name}' matches all calls and shadows lower rules in the list.",
        );
      }
    }
    return RulesPayload(rules: List.unmodifiable(_rules), conflicts: conflicts);
  }

  // ---- ReplyXBackend implementation (100% isolated in memory) ------------------

  @override
  Future<BootstrapPayload?> bootstrap() async => BootstrapPayload(
    status: _buildStatus(),
    rulesPayload: _buildRulesPayload(),
    templates: List.unmodifiable(_templates),
  );

  @override
  Future<AppStatus> status() async => _buildStatus();

  @override
  Future<AppStatus> setSetting(String key, String value) async {
    _settings[key] = value;
    if (key == 'default_channel') {
      _rules = [for (final r in _rules) r.copyWith(channel: value)];
    }
    _emitInteraction('setSetting', detail: '$key=$value');
    return _buildStatus();
  }

  @override
  Future<AppStatus> setPause({
    required int untilMs,
    bool? masterEnabled,
  }) async {
    if (masterEnabled != null) {
      _settings['master_enabled'] = masterEnabled ? '1' : '0';
    }
    _pauseUntil = untilMs;
    _settings['pause_until'] = '$untilMs';
    _emitInteraction(
      untilMs > 0 ? 'setPause' : 'toggleMaster',
      detail: 'master=${_settings['master_enabled']},pause=$untilMs',
    );
    return _buildStatus();
  }

  @override
  Future<RulesPayload> rulesWithConflicts() async => _buildRulesPayload();

  @override
  Future<RulesPayload> saveRuleWithConflicts(Rule rule) async {
    if (rule.id == null) {
      _rules = [
        ..._rules,
        Rule(
          id: ++_nextId,
          name: rule.name,
          enabled: rule.enabled,
          attemptMin: rule.attemptMin,
          attemptMax: rule.attemptMax,
          timeStart: rule.timeStart,
          timeEnd: rule.timeEnd,
          daysOfWeek: rule.daysOfWeek,
          allowInQuietHours: rule.allowInQuietHours,
          pausedUntil: rule.pausedUntil,
          specificNumbers: rule.specificNumbers,
          contactFilter: rule.contactFilter,
          channel: rule.channel,
          delaySeconds: rule.delaySeconds,
          messages: rule.messages,
        ),
      ];
    } else {
      _rules = [
        for (final existing in _rules) existing.id == rule.id ? rule : existing,
      ];
    }
    _emitInteraction('saveRule', detail: rule.name);
    return _buildRulesPayload();
  }

  @override
  Future<RulesPayload> deleteRuleWithConflicts(int id) async {
    _rules = _rules.where((r) => r.id != id).toList();
    _emitInteraction('deleteRule', detail: '$id');
    return _buildRulesPayload();
  }

  @override
  Future<RulesPayload> toggleRuleWithConflicts(int id, bool enabled) async {
    _rules = [
      for (final r in _rules) r.id == id ? r.copyWith(enabled: enabled) : r,
    ];
    _emitInteraction('toggleRule', detail: '$id=$enabled');
    return _buildRulesPayload();
  }

  @override
  Future<RulesPayload> reorderRulesWithConflicts(List<int> ids) async {
    final map = {
      for (final r in _rules)
        if (r.id != null) r.id!: r,
    };
    _rules = [
      for (final id in ids)
        if (map[id] != null) map[id]!,
    ];
    _emitInteraction('reorderRules');
    return _buildRulesPayload();
  }

  @override
  Future<SimulationResult> simulateRule({
    required String number,
    int? attempt,
    int? atMs,
    bool? known,
  }) async {
    final effectiveAttempt = attempt ?? 1;
    final when = DateTime.fromMillisecondsSinceEpoch(
      atMs ?? DateTime.now().millisecondsSinceEpoch,
    );
    Rule? matched;
    for (final r in _rules) {
      if (!r.enabled) continue;
      if (r.attemptMin != null && effectiveAttempt < r.attemptMin!) continue;
      if (r.attemptMax != null && effectiveAttempt > r.attemptMax!) continue;
      if (r.contactFilter == 'known' && known != true) continue;
      if (r.contactFilter == 'unknown' && known == true) continue;
      if (r.isTimeRule && !r.isActiveAt(when)) continue;
      matched = r;
      break;
    }

    final body =
        matched?.messages.firstOrNull ?? _settings['default_sms_message'] ?? '';
    final rendered = _substitutePlaceholders(body);
    final shape = MessageShape.localDescribe(rendered);
    _emitInteraction('simulateRule', detail: matched?.name ?? 'Default');
    return SimulationResult(
      decision: 'send',
      reason: matched != null
          ? "Matched '${matched.name}' (Practice simulation)"
          : 'Matched Default SMS fallback (Practice simulation)',
      ruleName: matched?.name ?? 'Default SMS',
      channel: matched?.channel ?? (_settings['default_channel'] ?? 'sms'),
      delaySeconds:
          matched?.delaySeconds ??
          int.tryParse(_settings['default_delay_seconds'] ?? '0'),
      trace: [
        'Sandbox caller: $number (${known == true ? 'Known' : 'Unknown'}, #$effectiveAttempt)',
        'Zero external SMS/WhatsApp calls executed',
      ],
      renderedMessages: [
        SimulationMessage(
          body: rendered,
          chars: shape.chars,
          parts: shape.parts,
          unicode: shape.unicode,
        ),
      ],
    );
  }

  @override
  Future<List<MessageTemplate>> templates() async =>
      List.unmodifiable(_templates);

  @override
  Future<List<MessageTemplate>> saveTemplate({
    int? id,
    required String body,
    int? modeId,
  }) async {
    final modeName = modeId == null
        ? null
        : _modes
              .cast<ModeItem?>()
              .firstWhere((m) => m!.id == modeId, orElse: () => null)
              ?.name;
    if (id == null) {
      _templates = [
        MessageTemplate(
          id: ++_nextId,
          body: body,
          createdAt: DateTime.now().millisecondsSinceEpoch,
          modeId: modeId,
          modeName: modeName,
        ),
        ..._templates,
      ];
    } else {
      _templates = [
        for (final t in _templates)
          t.id == id
              ? MessageTemplate(
                  id: id,
                  body: body,
                  createdAt: t.createdAt,
                  modeId: modeId,
                  modeName: modeName,
                )
              : t,
      ];
    }
    _emitInteraction('saveTemplate');
    return List.unmodifiable(_templates);
  }

  @override
  Future<List<MessageTemplate>> deleteTemplate(int id) async {
    _templates = _templates.where((t) => t.id != id).toList();
    _emitInteraction('deleteTemplate');
    return List.unmodifiable(_templates);
  }

  @override
  Future<ModesPayload> modes() async => ModesPayload(
    activeModeId: _activeModeId,
    modes: List.unmodifiable(_modes),
  );

  @override
  Future<ModesPayload> saveMode({int? id, required String name}) async {
    if (id == null) {
      _modes = [..._modes, ModeItem(id: ++_nextId, name: name)];
    }
    _emitInteraction('saveMode', detail: name);
    return modes();
  }

  @override
  Future<ModesPayload> deleteMode(int id) async {
    _modes = _modes.where((m) => m.id != id).toList();
    if (_activeModeId == id) _activeModeId = 0;
    _emitInteraction('deleteMode');
    return modes();
  }

  @override
  Future<AppStatus> setActiveMode(int modeId) async {
    _activeModeId = modeId;
    _settings['active_mode_id'] = '$modeId';
    _emitInteraction('setActiveMode', detail: '$modeId');
    return _buildStatus();
  }

  @override
  Future<ContactsPayload> contacts({String? search}) async {
    final q = search?.trim().toLowerCase() ?? '';
    final list = q.isEmpty
        ? _demoContacts
        : _demoContacts
              .where(
                (c) =>
                    c.name.toLowerCase().contains(q) ||
                    c.e164.contains(q) ||
                    c.pretty.toLowerCase().contains(q),
              )
              .toList();
    return ContactsPayload(granted: true, contacts: list);
  }

  @override
  Future<List<FavoritePerson>> favorites() async =>
      List.unmodifiable(_favorites);

  @override
  Future<({int id, List<FavoritePerson> favorites})> saveFavorite({
    int? id,
    required String number,
    String? name,
  }) async {
    final newId = id ?? ++_nextId;
    if (id == null) {
      _favorites = [
        ..._favorites,
        FavoritePerson(
          id: newId,
          e164: number,
          pretty: number,
          displayName: name ?? number,
        ),
      ];
    }
    _emitInteraction('saveFavorite');
    return (
      id: newId,
      favorites: List<FavoritePerson>.unmodifiable(_favorites),
    );
  }

  @override
  Future<List<FavoritePerson>> deleteFavorite(int id) async {
    _favorites = _favorites.where((f) => f.id != id).toList();
    return List.unmodifiable(_favorites);
  }

  @override
  Future<List<FavoritePerson>> saveFavoriteMessage({
    int? id,
    required int favoriteId,
    required String body,
    int? modeId,
    bool isSelected = false,
  }) async {
    _emitInteraction('saveFavoriteMessage');
    return List.unmodifiable(_favorites);
  }

  @override
  Future<List<FavoritePerson>> selectFavoriteMessage({
    required int favoriteId,
    required int messageId,
  }) async => List.unmodifiable(_favorites);

  @override
  Future<List<FavoritePerson>> deleteFavoriteMessage(int id) async =>
      List.unmodifiable(_favorites);

  @override
  Future<List<LogEntry>> log({
    int limit = 100,
    int offset = 0,
    int? beforeOccurredAt,
    int? beforeId,
    int? dayStart,
    String? status,
    String? channel,
    String? search,
    bool pendingCallbacksOnly = false,
  }) async {
    final q = search?.trim().toLowerCase() ?? '';
    return _calls
        .where((c) {
          if (pendingCallbacksOnly && (c.callbackDone || c.e164 == null)) {
            return false;
          }
          if (status != null && status != 'all') {
            if (status == 'cancelled') {
              if (c.state != 'cancelled' && c.state != 'skipped') return false;
            } else if (status == 'sent') {
              if (!c.messages.any(
                (m) => m.status == 'sent' || m.status == 'delivered',
              )) {
                return false;
              }
            } else if (status == 'failed') {
              if (!c.messages.any((m) => m.status == 'failed')) return false;
            }
          }
          if (q.isNotEmpty) {
            final hay = '${c.display} ${c.e164 ?? ''} ${c.ruleName ?? ''}'
                .toLowerCase();
            if (!hay.contains(q)) return false;
          }
          return true;
        })
        .skip(offset)
        .take(limit)
        .map((c) => c.toEntry())
        .toList();
  }

  @override
  Future<LogDetail?> logEntry(int id) async {
    final rec = _calls.cast<_SandboxCallRecord?>().firstWhere(
      (c) => c!.id == id,
      orElse: () => null,
    );
    if (rec == null) return null;
    _emitInteraction('openLogDetail', detail: '$id');
    return rec.toDetail();
  }

  @override
  Future<LogDetail?> entryForOutbox(int outboxId) async => null;

  @override
  Future<void> markCallbackDone(int callId, bool done) async {
    final idx = _calls.indexWhere((c) => c.id == callId);
    if (idx >= 0) {
      final cur = _calls[idx];
      _calls[idx] = _SandboxCallRecord(
        id: cur.id,
        display: cur.display,
        e164: cur.e164,
        occurredAt: cur.occurredAt,
        attemptIndex: cur.attemptIndex,
        state: cur.state,
        ruleName: cur.ruleName,
        cancelReason: cur.cancelReason,
        callOutcome: cur.callOutcome,
        callbackDone: done,
        explanation: cur.explanation,
        messages: cur.messages,
      );
      _emitInteraction('markCallbackDone', detail: '$callId=$done');
    }
  }

  @override
  Future<void> retry(int outboxId) async {
    for (var ci = 0; ci < _calls.length; ci++) {
      final rec = _calls[ci];
      final mi = rec.messages.indexWhere((m) => m.id == outboxId);
      if (mi >= 0) {
        final now = DateTime.now().millisecondsSinceEpoch;
        final updatedMsgs = [...rec.messages];
        final old = updatedMsgs[mi];
        updatedMsgs[mi] = OutboxMessage(
          id: old.id,
          channel: old.channel,
          body: old.body,
          status: 'sent',
          scheduledAt: old.scheduledAt,
          sentAt: now,
        );
        _calls[ci] = _SandboxCallRecord(
          id: rec.id,
          display: rec.display,
          e164: rec.e164,
          occurredAt: rec.occurredAt,
          attemptIndex: rec.attemptIndex,
          state: 'dispatched',
          ruleName: rec.ruleName,
          callOutcome: rec.callOutcome,
          callbackDone: rec.callbackDone,
          explanation:
              'Demo: Simulated retry succeeded without sending a real SMS.',
          messages: updatedMsgs,
        );
        _emitInteraction('retryOutbox', detail: '$outboxId');
        return;
      }
    }
  }

  @override
  Future<void> clearHistory() async {
    _calls.clear();
    _emitInteraction('clearHistory');
  }

  @override
  Future<List<ListedNumber>> numberList() async => List.unmodifiable(_numbers);

  @override
  Future<List<ListedNumber>> addNumber(String number, {String? note}) async {
    final trimmed = number.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Enter a demo phone number first.');
    }
    _numbers = [
      ListedNumber(
        id: ++_nextId,
        e164: trimmed.startsWith('+') ? trimmed : '+1555$trimmed',
        pretty: trimmed,
        note: note ?? 'Demo filter',
      ),
      ..._numbers,
    ];
    _emitInteraction('addNumber');
    return List.unmodifiable(_numbers);
  }

  @override
  Future<List<ListedNumber>> removeNumber(int id) async {
    _numbers = _numbers.where((n) => n.id != id).toList();
    _emitInteraction('removeNumber');
    return List.unmodifiable(_numbers);
  }

  @override
  Future<Map<String, dynamic>> exportConfig({
    required String passphrase,
  }) async {
    _emitInteraction('exportConfig');
    return {
      'format': 'replyx-backup-demo',
      'schemaVersion': 9,
      'cipher': 'AES-256-GCM',
      'kdf': 'PBKDF2WithHmacSHA256',
      'note': 'Synthetic tutorial preview only — zero real settings exported',
    };
  }

  @override
  Future<AppStatus> importConfig(
    String json, {
    String? passphrase,
    bool allowPlaintext = false,
  }) async {
    _emitInteraction('importConfig');
    return _buildStatus();
  }

  @override
  Future<Map<String, dynamic>> exportDiagnostics() async {
    _emitInteraction('exportDiagnostics');
    return {
      'app': 'ReplyX (Practice Mode)',
      'version': '1.0.2',
      'note': 'Synthetic redacted diagnostics — zero real data included',
      'health': {'smsReady': true, 'permissionsGranted': true},
    };
  }

  @override
  Future<SetupStatus> setupStatus() async => SetupStatus(
    permissions: const [
      PermissionItem(
        permission: 'demo.READ_PHONE_STATE',
        label: 'Phone calls (Demo)',
        why: 'Detect incoming & missed calls automatically',
        granted: true,
      ),
      PermissionItem(
        permission: 'demo.READ_CALL_LOG',
        label: 'Call log (Demo)',
        why: 'Verify whether you called back before replying',
        granted: true,
      ),
      PermissionItem(
        permission: 'demo.SEND_SMS',
        label: 'Send SMS (Demo)',
        why: 'Deliver automatic text replies',
        granted: true,
      ),
    ],
    batteryUnrestricted: true,
    exactAlarms: true,
    isXiaomi: false,
    whatsappInstalled: true,
    accessibilityEnabled: _accessibilityEnabled,
    setupComplete: true,
    vendorSteps: const [],
    manufacturer: 'Demo',
    model: 'Practice Device',
    androidVersion: '16',
  );

  @override
  Future<bool> requestPinModeWidget() async => false;

  @override
  Future<Map<String, dynamic>> autoModeStatus() async => const {
    'calendarGranted': false,
    'bluetoothGranted': false,
    'calendarBusy': false,
    'drivingConnected': false,
    'appliedModeId': 0,
  };

  @override
  Future<List<Map<String, dynamic>>> bondedDevices() async => const [];

  @override
  Future<void> requestAutoPermission(String permission) async {
    _prohibitedOpAudit.add('blocked:requestAutoPermission');
  }

  @override
  Future<Map<String, dynamic>> replyStats({int days = 7}) async => const {
    'days': <Map<String, dynamic>>[],
    'topCallers': <Map<String, dynamic>>[],
    'totalMissed': 0,
    'totalSent': 0,
  };

  @override
  Future<Map<String, dynamic>> requestSinglePermission(
    String permission,
  ) async {
    _prohibitedOpAudit.add('blocked:requestSinglePermission');
    return const {'granted': true, 'requested': false};
  }

  @override
  Future<void> requestPermissions({String? permission}) async {
    _prohibitedOpAudit.add('blocked:requestPermissions');
    _statusNotice = 'Practice mode: real permission prompts are disabled.';
    _emitInteraction('blockedPermissionRequest');
  }

  @override
  Future<({bool disabled, AppStatus? status})> disableAccessibility() async {
    _accessibilityEnabled = false;
    _emitInteraction('disableAccessibility');
    return (disabled: true, status: _buildStatus());
  }

  @override
  Future<void> openSystemPage(String key) async {
    _prohibitedOpAudit.add('blocked:openSystemPage:$key');
    _statusNotice =
        'Practice mode: Android system screen ($key) stays closed during the tour.';
    _emitInteraction('openSystemPageBlocked', detail: key);
  }

  @override
  Future<AppStatus> completeSetup({String? selectedMode}) async {
    _prohibitedOpAudit.add('blocked:completeSetup:$selectedMode');
    return _buildStatus();
  }

  @override
  Future<List<SimCard>> sims() async => const [
    SimCard(id: 1, label: 'SIM 1 · Demo Carrier'),
    SimCard(id: 2, label: 'SIM 2 · Secondary Demo'),
  ];

  @override
  Future<CountriesPayload> countries() async => const CountriesPayload(
    detected: '1',
    countries: [
      CountryOption(iso: 'US', code: '1', name: 'United States / Canada'),
      CountryOption(iso: 'IN', code: '91', name: 'India'),
      CountryOption(iso: 'GB', code: '44', name: 'United Kingdom'),
    ],
  );

  String _substitutePlaceholders(String raw) {
    return raw
        .replaceAll('{name}', 'Alex')
        .replaceAll('{time}', '11:30 AM')
        .replaceAll('{date}', 'Today')
        .replaceAll(
          '{callback_time}',
          '${_settings['callback_eta_minutes'] ?? '15'} min',
        )
        .replaceAll(
          '{reason}',
          _settings['availability_reason'] ?? 'in a meeting',
        )
        .replaceAll('{attempt}', '1');
  }

  @override
  Future<MessageShape> describeMessage(
    String body, {
    bool substitute = false,
  }) async {
    final effective = substitute ? _substitutePlaceholders(body) : body;
    final base = MessageShape.localDescribe(effective);
    final unknown = RegExp(r'\{([a-zA-Z0-9_]+)\}')
        .allMatches(body)
        .map((m) => '{${m.group(1)}}')
        .where(
          (t) =>
              const {
                '{name}',
                '{time}',
                '{date}',
                '{callback_time}',
                '{reason}',
                '{attempt}',
              }.contains(t) ==
              false,
        )
        .toSet()
        .toList();
    return MessageShape(
      chars: base.chars,
      parts: base.parts,
      unicode: base.unicode,
      preview: substitute ? effective : null,
      unknownPlaceholders: unknown,
    );
  }

  @override
  Future<AppStatus> bridgeRegister(String inviteCode, String name) async {
    _prohibitedOpAudit.add('blocked:bridgeRegister');
    _statusNotice = 'Practice mode: Bridge account registration is simulated.';
    return _buildStatus();
  }

  @override
  Future<PairingSession> bridgeCreateSession(String phone) async {
    _prohibitedOpAudit.add('blocked:bridgeCreateSession');
    return const PairingSession(
      sessionId: 'demo-session',
      linkUrl: 'https://demo.invalid/pair',
      expiresAt: 0,
    );
  }

  @override
  Future<Map<String, dynamic>> bridgeSessionStatus() async => {
    'status': _bridgeLinked ? 'connected' : 'none',
    'demo': true,
  };

  @override
  Future<String?> bridgePairingCode() async => 'DEMO-CODE';

  @override
  Future<BridgeState> bridgeStats() async => BridgeState(
    linked: _bridgeLinked,
    connected: _bridgeLinked,
    canReconnect: true,
    status: _bridgeLinked ? 'connected' : 'disconnected',
  );

  @override
  Future<void> bridgeReconnect() async {
    _prohibitedOpAudit.add('blocked:bridgeReconnect');
    _emitInteraction('bridgeReconnectDemo');
  }

  @override
  Future<AppStatus> bridgeLogout() async {
    _bridgeLinked = false;
    return _buildStatus();
  }

  @override
  Future<Map<String, dynamic>> localWaStatus() async => {
    'linked': _localLinked,
    'connected': _localLinked,
    'status': _localLinked ? 'connected' : 'none',
    'jid': _localLinked ? 'demo@s.whatsapp.net' : '',
    'lastError': '',
  };

  @override
  Future<String?> localWaStartPairing(String phone) async {
    _prohibitedOpAudit.add('blocked:localWaStartPairing');
    return 'DEMO-PAIR';
  }

  @override
  Future<Map<String, dynamic>> localWaReconnect() async => localWaStatus();

  @override
  Future<AppStatus> localWaLogout() async {
    _localLinked = false;
    return _buildStatus();
  }

  @override
  Future<void> testSend({
    required String channel,
    required String to,
    required String text,
  }) async {
    _prohibitedOpAudit.add('blocked:testSend:$channel');
    _statusNotice =
        'Practice mode: Simulated test send recorded without sending.';
    _emitInteraction('testSendDemo', detail: channel);
  }
}

class _SandboxCallRecord {
  const _SandboxCallRecord({
    required this.id,
    required this.display,
    this.e164,
    required this.occurredAt,
    this.attemptIndex,
    required this.state,
    this.cancelReason,
    this.ruleName,
    this.callOutcome,
    required this.callbackDone,
    this.explanation,
    required this.messages,
  });

  final int id;
  final String display;
  final String? e164;
  final int occurredAt;
  final int? attemptIndex;
  final String state;
  final String? cancelReason;
  final String? ruleName;
  final String? callOutcome;
  final bool callbackDone;
  final String? explanation;
  final List<OutboxMessage> messages;

  LogEntry toEntry() => LogEntry(
    id: id,
    display: display,
    occurredAt: occurredAt,
    state: state,
    messageCount: messages.length,
    failedCount: messages.where((m) => m.status == 'failed').length,
    e164: e164,
    attemptIndex: attemptIndex,
    cancelReason: cancelReason,
    ruleName: ruleName,
    callOutcome: callOutcome,
    callbackDone: callbackDone,
    explanation: explanation,
    channels: messages.isEmpty
        ? null
        : messages.map((m) => m.channel).toSet().join(','),
  );

  LogDetail toDetail() => LogDetail(
    id: id,
    display: display,
    prettyNumber: e164 ?? '',
    occurredAt: occurredAt,
    state: state,
    messages: messages,
    e164: e164,
    contactName: display,
    attemptIndex: attemptIndex,
    cancelReason: cancelReason,
    ruleName: ruleName,
    dispatchedAt: state == 'dispatched' ? occurredAt + 400 : null,
    callOutcome: callOutcome,
    callbackDone: callbackDone,
    explanation: explanation,
  );
}
