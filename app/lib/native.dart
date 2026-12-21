import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Explicit backend boundary separating live Android `MethodChannel` execution
/// from the isolated in-memory [TutorialSandbox] demonstration engine.
abstract interface class ReplyXBackend {
  Future<BootstrapPayload?> bootstrap();
  Future<AppStatus> status();
  Future<AppStatus> setSetting(String key, String value);
  Future<AppStatus> setPause({required int untilMs, bool? masterEnabled});

  Future<RulesPayload> rulesWithConflicts();
  Future<RulesPayload> saveRuleWithConflicts(Rule rule);
  Future<RulesPayload> deleteRuleWithConflicts(int id);
  Future<RulesPayload> toggleRuleWithConflicts(int id, bool enabled);
  Future<RulesPayload> reorderRulesWithConflicts(List<int> ids);
  Future<SimulationResult> simulateRule({
    required String number,
    int? attempt,
    int? atMs,
    bool? known,
  });

  Future<List<MessageTemplate>> templates();
  Future<List<MessageTemplate>> saveTemplate({
    int? id,
    required String body,
    int? modeId,
  });
  Future<List<MessageTemplate>> deleteTemplate(int id);

  Future<ModesPayload> modes();
  Future<ModesPayload> saveMode({int? id, required String name});
  Future<bool> requestPinModeWidget();
  Future<ModesPayload> deleteMode(int id);
  Future<AppStatus> setActiveMode(int modeId);
  Future<Map<String, dynamic>> autoModeStatus();
  Future<List<Map<String, dynamic>>> bondedDevices();
  Future<void> requestAutoPermission(String permission);
  Future<Map<String, dynamic>> replyStats({int days = 7});

  Future<ContactsPayload> contacts({String? search});
  Future<List<FavoritePerson>> favorites();
  Future<({int id, List<FavoritePerson> favorites})> saveFavorite({
    int? id,
    required String number,
    String? name,
  });
  Future<List<FavoritePerson>> deleteFavorite(int id);
  Future<List<FavoritePerson>> saveFavoriteMessage({
    int? id,
    required int favoriteId,
    required String body,
    int? modeId,
    bool isSelected = false,
  });
  Future<List<FavoritePerson>> selectFavoriteMessage({
    required int favoriteId,
    required int messageId,
  });
  Future<List<FavoritePerson>> deleteFavoriteMessage(int id);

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
  });
  Future<LogDetail?> logEntry(int id);
  Future<LogDetail?> entryForOutbox(int outboxId);
  Future<void> markCallbackDone(int callId, bool done);
  Future<void> retry(int outboxId);
  Future<void> clearHistory();

  Future<List<ListedNumber>> numberList();
  Future<List<ListedNumber>> addNumber(String number, {String? note});
  Future<List<ListedNumber>> removeNumber(int id);

  Future<Map<String, dynamic>> exportConfig({required String passphrase});
  Future<AppStatus> importConfig(
    String json, {
    String? passphrase,
    bool allowPlaintext = false,
  });
  Future<Map<String, dynamic>> exportDiagnostics();

  Future<SetupStatus> setupStatus();
  Future<void> requestPermissions({String? permission});
  Future<Map<String, dynamic>> requestSinglePermission(String permission);
  Future<({bool disabled, AppStatus? status})> disableAccessibility();
  Future<void> openSystemPage(String key);
  Future<AppStatus> completeSetup({String? selectedMode});

  Future<List<SimCard>> sims();
  Future<CountriesPayload> countries();
  Future<MessageShape> describeMessage(String body, {bool substitute = false});

  Future<AppStatus> bridgeRegister(String inviteCode, String name);
  Future<PairingSession> bridgeCreateSession(String phone);
  Future<Map<String, dynamic>> bridgeSessionStatus();
  Future<String?> bridgePairingCode();
  Future<BridgeState> bridgeStats();
  Future<void> bridgeReconnect();
  Future<AppStatus> bridgeLogout();

  Future<Map<String, dynamic>> localWaStatus();
  Future<String?> localWaStartPairing(String phone);
  Future<Map<String, dynamic>> localWaReconnect();
  Future<AppStatus> localWaLogout();

  Future<void> testSend({
    required String channel,
    required String to,
    required String text,
  });
}

/// Production backend forwarding calls to Kotlin over `arm.sri.cbe/native`.
class MethodChannelReplyXBackend implements ReplyXBackend {
  const MethodChannelReplyXBackend();

  static const MethodChannel _channel = MethodChannel('arm.sri.cbe/native');

  static Future<Map<String, dynamic>> _call(
    String method, [
    Map<String, dynamic>? args,
  ]) async {
    final raw = await _channel.invokeMethod<String>(method, args);
    if (raw == null || raw.isEmpty) return const {};
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  @override
  Future<BootstrapPayload?> bootstrap() async {
    final json = await _call('bootstrap');
    if (json['status'] is! Map) return null;
    final status = AppStatus.fromJson(
      Map<String, dynamic>.from(json['status'] as Map),
    );
    final rules = ((json['rules'] as List?) ?? const [])
        .map((e) => Rule.fromJson(e))
        .toList();
    final conflicts = ((json['conflicts'] as List?) ?? const [])
        .map((e) => '$e')
        .toList();
    final templates = ((json['templates'] as List?) ?? const [])
        .map((e) => MessageTemplate.fromJson(e))
        .toList();
    return BootstrapPayload(
      status: status,
      rulesPayload: RulesPayload(rules: rules, conflicts: conflicts),
      templates: templates,
    );
  }

  @override
  Future<AppStatus> status() async =>
      AppStatus.fromJson(await _call('getStatus'));

  @override
  Future<AppStatus> setSetting(String key, String value) async {
    final json = await _call('setSetting', {'key': key, 'value': value});
    if (json.containsKey('appVersion')) {
      return AppStatus.fromJson(json);
    }
    return status();
  }

  @override
  Future<AppStatus> setPause({
    required int untilMs,
    bool? masterEnabled,
  }) async => AppStatus.fromJson(
    await _call('setPause', {
      'untilMs': untilMs,
      'masterEnabled': ?masterEnabled,
    }),
  );

  @override
  Future<RulesPayload> rulesWithConflicts() async {
    final json = await _call('getRules');
    return RulesPayload(
      rules: ((json['rules'] as List?) ?? const [])
          .map((e) => Rule.fromJson(e))
          .toList(),
      conflicts: ((json['conflicts'] as List?) ?? const [])
          .map((e) => '$e')
          .toList(),
    );
  }

  @override
  Future<RulesPayload> saveRuleWithConflicts(Rule rule) async {
    final json = await _call('saveRule', {'rule': jsonEncode(rule.toJson())});
    return RulesPayload(
      rules: ((json['rules'] as List?) ?? const [])
          .map((e) => Rule.fromJson(e))
          .toList(),
      conflicts: ((json['conflicts'] as List?) ?? const [])
          .map((e) => '$e')
          .toList(),
    );
  }

  @override
  Future<RulesPayload> deleteRuleWithConflicts(int id) async {
    final json = await _call('deleteRule', {'id': id});
    return RulesPayload(
      rules: ((json['rules'] as List?) ?? const [])
          .map((e) => Rule.fromJson(e))
          .toList(),
      conflicts: ((json['conflicts'] as List?) ?? const [])
          .map((e) => '$e')
          .toList(),
    );
  }

  @override
  Future<RulesPayload> toggleRuleWithConflicts(int id, bool enabled) async {
    final json = await _call('toggleRule', {'id': id, 'enabled': enabled});
    return RulesPayload(
      rules: ((json['rules'] as List?) ?? const [])
          .map((e) => Rule.fromJson(e))
          .toList(),
      conflicts: ((json['conflicts'] as List?) ?? const [])
          .map((e) => '$e')
          .toList(),
    );
  }

  @override
  Future<RulesPayload> reorderRulesWithConflicts(List<int> ids) async {
    final json = await _call('reorderRules', {'ids': ids});
    return RulesPayload(
      rules: ((json['rules'] as List?) ?? const [])
          .map((e) => Rule.fromJson(e))
          .toList(),
      conflicts: ((json['conflicts'] as List?) ?? const [])
          .map((e) => '$e')
          .toList(),
    );
  }

  @override
  Future<SimulationResult> simulateRule({
    required String number,
    int? attempt,
    int? atMs,
    bool? known,
  }) async => SimulationResult.fromJson(
    await _call('simulateRule', {
      'number': number,
      'attempt': ?attempt,
      'atMs': ?atMs,
      'known': ?known,
    }),
  );

  @override
  Future<List<MessageTemplate>> templates() async {
    final json = await _call('getTemplates');
    return (json['templates'] as List)
        .map((e) => MessageTemplate.fromJson(e))
        .toList();
  }

  @override
  Future<List<MessageTemplate>> saveTemplate({
    int? id,
    required String body,
    int? modeId,
  }) async {
    final json = await _call('saveTemplate', {
      'id': id,
      'body': body,
      'modeId': ?modeId,
    });
    return (json['templates'] as List)
        .map((e) => MessageTemplate.fromJson(e))
        .toList();
  }

  @override
  Future<List<MessageTemplate>> deleteTemplate(int id) async {
    final json = await _call('deleteTemplate', {'id': id});
    return (json['templates'] as List)
        .map((e) => MessageTemplate.fromJson(e))
        .toList();
  }

  @override
  Future<ModesPayload> modes() async =>
      ModesPayload.fromJson(await _call('getModes'));

  @override
  Future<ModesPayload> saveMode({int? id, required String name}) async =>
      ModesPayload.fromJson(await _call('saveMode', {'id': id, 'name': name}));

  @override
  Future<bool> requestPinModeWidget() async {
    final json = await _call('requestPinModeWidget');
    return json['supported'] as bool? ?? false;
  }

  @override
  Future<ModesPayload> deleteMode(int id) async =>
      ModesPayload.fromJson(await _call('deleteMode', {'id': id}));

  @override
  Future<AppStatus> setActiveMode(int modeId) async =>
      AppStatus.fromJson(await _call('setActiveMode', {'modeId': modeId}));

  @override
  Future<ContactsPayload> contacts({String? search}) async =>
      ContactsPayload.fromJson(await _call('getContacts', {'search': ?search}));

  @override
  Future<List<FavoritePerson>> favorites() async {
    final json = await _call('getFavorites');
    return ((json['favorites'] as List?) ?? const [])
        .map((e) => FavoritePerson.fromJson(e))
        .toList();
  }

  @override
  Future<({int id, List<FavoritePerson> favorites})> saveFavorite({
    int? id,
    required String number,
    String? name,
  }) async {
    final json = await _call('saveFavorite', {
      'id': id,
      'number': number,
      'name': ?name,
    });
    return (
      id: (json['id'] as num?)?.toInt() ?? 0,
      favorites: ((json['favorites'] as List?) ?? const [])
          .map((e) => FavoritePerson.fromJson(e))
          .toList(),
    );
  }

  @override
  Future<List<FavoritePerson>> deleteFavorite(int id) async {
    final json = await _call('deleteFavorite', {'id': id});
    return ((json['favorites'] as List?) ?? const [])
        .map((e) => FavoritePerson.fromJson(e))
        .toList();
  }

  @override
  Future<List<FavoritePerson>> saveFavoriteMessage({
    int? id,
    required int favoriteId,
    required String body,
    int? modeId,
    bool isSelected = false,
  }) async {
    final json = await _call('saveFavoriteMessage', {
      'id': id,
      'favoriteId': favoriteId,
      'body': body,
      'modeId': ?modeId,
      'isSelected': isSelected,
    });
    return ((json['favorites'] as List?) ?? const [])
        .map((e) => FavoritePerson.fromJson(e))
        .toList();
  }

  @override
  Future<List<FavoritePerson>> selectFavoriteMessage({
    required int favoriteId,
    required int messageId,
  }) async {
    final json = await _call('selectFavoriteMessage', {
      'favoriteId': favoriteId,
      'messageId': messageId,
    });
    return ((json['favorites'] as List?) ?? const [])
        .map((e) => FavoritePerson.fromJson(e))
        .toList();
  }

  @override
  Future<List<FavoritePerson>> deleteFavoriteMessage(int id) async {
    final json = await _call('deleteFavoriteMessage', {'id': id});
    return ((json['favorites'] as List?) ?? const [])
        .map((e) => FavoritePerson.fromJson(e))
        .toList();
  }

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
    final json = await _call('getLog', {
      'limit': limit,
      'offset': offset,
      'beforeOccurredAt': ?beforeOccurredAt,
      'beforeId': ?beforeId,
      'dayStart': ?dayStart,
      'status': ?status,
      'channel': ?channel,
      'search': ?search,
      'pendingCallbacksOnly': pendingCallbacksOnly,
    });
    return (json['entries'] as List).map((e) => LogEntry.fromJson(e)).toList();
  }

  @override
  Future<LogDetail?> logEntry(int id) async {
    final json = await _call('getLogEntry', {'id': id});
    return json.isEmpty ? null : LogDetail.fromJson(json);
  }

  @override
  Future<LogDetail?> entryForOutbox(int outboxId) async {
    final json = await _call('findEntryForOutbox', {'outboxId': outboxId});
    return json.isEmpty ? null : LogDetail.fromJson(json);
  }

  @override
  Future<void> markCallbackDone(int callId, bool done) =>
      _call('markCallbackDone', {'id': callId, 'done': done});

  @override
  Future<void> retry(int outboxId) =>
      _call('retryOutbox', {'outboxId': outboxId});

  @override
  Future<void> clearHistory() => _call('clearHistory');

  @override
  Future<List<ListedNumber>> numberList() async {
    final json = await _call('getNumberList');
    return (json['numbers'] as List)
        .map((e) => ListedNumber.fromJson(e))
        .toList();
  }

  @override
  Future<List<ListedNumber>> addNumber(String number, {String? note}) async {
    final json = await _call('addNumber', {'number': number, 'note': note});
    return (json['numbers'] as List)
        .map((e) => ListedNumber.fromJson(e))
        .toList();
  }

  @override
  Future<List<ListedNumber>> removeNumber(int id) async {
    final json = await _call('removeNumber', {'id': id});
    return (json['numbers'] as List)
        .map((e) => ListedNumber.fromJson(e))
        .toList();
  }

  // ---- automatic modes & stats --------------------------------------------------

  @override
  Future<Map<String, dynamic>> autoModeStatus() => _call('getAutoModeStatus');

  @override
  Future<List<Map<String, dynamic>>> bondedDevices() async {
    final json = await _call('getBondedDevices');
    return ((json['devices'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  @override
  Future<void> requestAutoPermission(String permission) =>
      _call('requestAutoPermission', {'permission': permission});

  @override
  Future<Map<String, dynamic>> replyStats({int days = 7}) =>
      _call('getReplyStats', {'days': days});

  // ---- backup & diagnostics -----------------------------------------------------

  @override
  Future<Map<String, dynamic>> exportConfig({required String passphrase}) =>
      _call('exportConfig', {'passphrase': passphrase});

  @override
  Future<AppStatus> importConfig(
    String json, {
    String? passphrase,
    bool allowPlaintext = false,
  }) async => AppStatus.fromJson(
    await _call('importConfig', {
      'json': json,
      'passphrase': ?passphrase,
      'allowPlaintext': allowPlaintext,
    }),
  );

  @override
  Future<Map<String, dynamic>> exportDiagnostics() =>
      _call('exportDiagnostics');

  @override
  Future<SetupStatus> setupStatus() async =>
      SetupStatus.fromJson(await _call('getSetupStatus'));

  @override
  Future<void> requestPermissions({String? permission}) => _call(
    'requestPermissions',
    permission == null ? null : {'permission': permission},
  );

  @override
  Future<Map<String, dynamic>> requestSinglePermission(String permission) =>
      _call('requestSinglePermission', {'permission': permission});

  @override
  Future<({bool disabled, AppStatus? status})> disableAccessibility() async {
    final json = await _call('disableAccessibility');
    final rawStatus = json['status'];
    return (
      disabled: json['disabled'] as bool? ?? false,
      status: rawStatus is Map
          ? AppStatus.fromJson(Map<String, dynamic>.from(rawStatus))
          : null,
    );
  }

  @override
  Future<void> openSystemPage(String key) =>
      _call('openSystemPage', {'key': key});

  @override
  Future<AppStatus> completeSetup({String? selectedMode}) async =>
      AppStatus.fromJson(
        await _call(
          'completeSetup',
          selectedMode == null ? null : {'selectedMode': selectedMode},
        ),
      );

  @override
  Future<List<SimCard>> sims() async {
    final json = await _call('getSims');
    return (json['sims'] as List).map((e) => SimCard.fromJson(e)).toList();
  }

  @override
  Future<CountriesPayload> countries() async {
    final json = await _call('getCountries');
    return CountriesPayload(
      detected: json['detected'] as String? ?? '1',
      countries: ((json['countries'] as List?) ?? const [])
          .map((e) => CountryOption.fromJson(e))
          .toList(),
    );
  }

  @override
  Future<MessageShape> describeMessage(
    String body, {
    bool substitute = false,
  }) async => MessageShape.fromJson(
    await _call('describeMessage', {'body': body, 'substitute': substitute}),
  );

  @override
  Future<AppStatus> bridgeRegister(String inviteCode, String name) async =>
      AppStatus.fromJson(
        await _call('bridgeRegister', {'inviteCode': inviteCode, 'name': name}),
      );

  @override
  Future<PairingSession> bridgeCreateSession(String phone) async =>
      PairingSession.fromJson(
        await _call('bridgeCreateSession', {'phone': phone}),
      );

  @override
  Future<Map<String, dynamic>> bridgeSessionStatus() =>
      _call('bridgeSessionStatus');

  @override
  Future<String?> bridgePairingCode() async {
    final json = await _call('bridgePairingCode');
    return json['code'] as String?;
  }

  @override
  Future<BridgeState> bridgeStats() async =>
      BridgeState.fromJson(await _call('bridgeStats'));

  @override
  Future<void> bridgeReconnect() => _call('bridgeReconnect');

  @override
  Future<AppStatus> bridgeLogout() async =>
      AppStatus.fromJson(await _call('bridgeLogout'));

  @override
  Future<Map<String, dynamic>> localWaStatus() => _call('localWaStatus');

  @override
  Future<String?> localWaStartPairing(String phone) async {
    final json = await _call('localWaStartPairing', {'phone': phone});
    return json['code'] as String?;
  }

  @override
  Future<Map<String, dynamic>> localWaReconnect() => _call('localWaReconnect');

  @override
  Future<AppStatus> localWaLogout() async =>
      AppStatus.fromJson(await _call('localWaLogout'));

  @override
  Future<void> testSend({
    required String channel,
    required String to,
    required String text,
  }) => _call('testSend', {'channel': channel, 'to': to, 'text': text});
}

/// Thin client delegating to Kotlin in live mode or [TutorialSandbox] in practice mode.
///
/// Everything that must survive the app being killed — call detection, alarms, SMS,
/// notifications, database storage — lives natively in Kotlin unless sandboxed.
class Native {
  static const MethodChannel _channel = MethodChannel('arm.sri.cbe/native');
  static const ReplyXBackend _liveBackend = MethodChannelReplyXBackend();
  static ReplyXBackend? _sandboxBackend;
  static final ValueNotifier<int> permissionChangeTick = ValueNotifier<int>(0);

  static ReplyXBackend get _backend => _sandboxBackend ?? _liveBackend;
  static bool get isSandboxActive => _sandboxBackend != null;

  static void setTutorialBackend(ReplyXBackend? sandbox) {
    _sandboxBackend = sandbox;
  }

  static void listen({
    required void Function(String route) onNavigate,
    required void Function() onPermissionsChanged,
    void Function()? onStateChanged,
  }) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'navigate':
          final route = call.arguments as String?;
          if (route != null) onNavigate(route);
        case 'permissionsChanged':
          permissionChangeTick.value++;
          onPermissionsChanged();
        case 'stateChanged':
          onStateChanged?.call();
      }
      return null;
    });
  }

  static Future<String?> takeInitialRoute() => _sandboxBackend != null
      ? Future.value(null)
      : _channel.invokeMethod<String>('takeInitialRoute');

  // ---- status & pause -----------------------------------------------------------

  static Future<BootstrapPayload?> bootstrap() => _backend.bootstrap();

  static Future<AppStatus> status() => _backend.status();

  static Future<AppStatus> setSetting(String key, String value) =>
      _backend.setSetting(key, value);

  static Future<AppStatus> setPause({
    required int untilMs,
    bool? masterEnabled,
  }) => _backend.setPause(untilMs: untilMs, masterEnabled: masterEnabled);

  // ---- rules & simulator --------------------------------------------------------

  static Future<RulesPayload> rulesWithConflicts() =>
      _backend.rulesWithConflicts();

  static Future<List<Rule>> rules() async => (await rulesWithConflicts()).rules;

  static Future<RulesPayload> saveRuleWithConflicts(Rule rule) =>
      _backend.saveRuleWithConflicts(rule);

  static Future<List<Rule>> saveRule(Rule rule) async =>
      (await saveRuleWithConflicts(rule)).rules;

  static Future<RulesPayload> deleteRuleWithConflicts(int id) =>
      _backend.deleteRuleWithConflicts(id);

  static Future<List<Rule>> deleteRule(int id) async =>
      (await deleteRuleWithConflicts(id)).rules;

  static Future<RulesPayload> toggleRuleWithConflicts(int id, bool enabled) =>
      _backend.toggleRuleWithConflicts(id, enabled);

  static Future<List<Rule>> toggleRule(int id, bool enabled) async =>
      (await toggleRuleWithConflicts(id, enabled)).rules;

  static Future<RulesPayload> reorderRulesWithConflicts(List<int> ids) =>
      _backend.reorderRulesWithConflicts(ids);

  static Future<List<Rule>> reorderRules(List<int> ids) async =>
      (await reorderRulesWithConflicts(ids)).rules;

  static Future<SimulationResult> simulateRule({
    required String number,
    int? attempt,
    int? atMs,
    bool? known,
  }) => _backend.simulateRule(
    number: number,
    attempt: attempt,
    atMs: atMs,
    known: known,
  );

  // ---- templates ----------------------------------------------------------------

  static Future<List<MessageTemplate>> templates() => _backend.templates();

  static Future<List<MessageTemplate>> saveTemplate({
    int? id,
    required String body,
    int? modeId,
  }) => _backend.saveTemplate(id: id, body: body, modeId: modeId);

  static Future<List<MessageTemplate>> deleteTemplate(int id) =>
      _backend.deleteTemplate(id);

  // ---- modes --------------------------------------------------------------------

  static Future<ModesPayload> modes() => _backend.modes();

  static Future<ModesPayload> saveMode({int? id, required String name}) =>
      _backend.saveMode(id: id, name: name);

  static Future<bool> requestPinModeWidget() => _backend.requestPinModeWidget();

  static Future<ModesPayload> deleteMode(int id) => _backend.deleteMode(id);

  static Future<AppStatus> setActiveMode(int modeId) =>
      _backend.setActiveMode(modeId);

  static Future<Map<String, dynamic>> autoModeStatus() =>
      _backend.autoModeStatus();

  static Future<List<Map<String, dynamic>>> bondedDevices() =>
      _backend.bondedDevices();

  static Future<void> requestAutoPermission(String permission) =>
      _backend.requestAutoPermission(permission);

  static Future<Map<String, dynamic>> replyStats({int days = 7}) =>
      _backend.replyStats(days: days);

  // ---- favorites & contacts -----------------------------------------------------

  static Future<ContactsPayload> contacts({String? search}) =>
      _backend.contacts(search: search);

  static Future<List<FavoritePerson>> favorites() => _backend.favorites();

  static Future<({int id, List<FavoritePerson> favorites})> saveFavorite({
    int? id,
    required String number,
    String? name,
  }) => _backend.saveFavorite(id: id, number: number, name: name);

  static Future<List<FavoritePerson>> deleteFavorite(int id) =>
      _backend.deleteFavorite(id);

  static Future<List<FavoritePerson>> saveFavoriteMessage({
    int? id,
    required int favoriteId,
    required String body,
    int? modeId,
    bool isSelected = false,
  }) => _backend.saveFavoriteMessage(
    id: id,
    favoriteId: favoriteId,
    body: body,
    modeId: modeId,
    isSelected: isSelected,
  );

  static Future<List<FavoritePerson>> selectFavoriteMessage({
    required int favoriteId,
    required int messageId,
  }) => _backend.selectFavoriteMessage(
    favoriteId: favoriteId,
    messageId: messageId,
  );

  static Future<List<FavoritePerson>> deleteFavoriteMessage(int id) =>
      _backend.deleteFavoriteMessage(id);

  // ---- history & callbacks ------------------------------------------------------

  static Future<List<LogEntry>> log({
    int limit = 100,
    int offset = 0,
    int? beforeOccurredAt,
    int? beforeId,
    int? dayStart,
    String? status,
    String? channel,
    String? search,
    bool pendingCallbacksOnly = false,
  }) => _backend.log(
    limit: limit,
    offset: offset,
    beforeOccurredAt: beforeOccurredAt,
    beforeId: beforeId,
    dayStart: dayStart,
    status: status,
    channel: channel,
    search: search,
    pendingCallbacksOnly: pendingCallbacksOnly,
  );

  static Future<LogDetail?> logEntry(int id) => _backend.logEntry(id);

  static Future<LogDetail?> entryForOutbox(int outboxId) =>
      _backend.entryForOutbox(outboxId);

  static Future<void> markCallbackDone(int callId, bool done) =>
      _backend.markCallbackDone(callId, done);

  static Future<void> retry(int outboxId) => _backend.retry(outboxId);

  static Future<void> clearHistory() => _backend.clearHistory();

  // ---- number list --------------------------------------------------------------

  static Future<List<ListedNumber>> numberList() => _backend.numberList();

  static Future<List<ListedNumber>> addNumber(String number, {String? note}) =>
      _backend.addNumber(number, note: note);

  static Future<List<ListedNumber>> removeNumber(int id) =>
      _backend.removeNumber(id);

  // ---- backup & diagnostics -----------------------------------------------------

  static Future<Map<String, dynamic>> exportConfig({
    required String passphrase,
  }) => _backend.exportConfig(passphrase: passphrase);

  static Future<AppStatus> importConfig(
    String json, {
    String? passphrase,
    bool allowPlaintext = false,
  }) => _backend.importConfig(
    json,
    passphrase: passphrase,
    allowPlaintext: allowPlaintext,
  );

  static Future<Map<String, dynamic>> exportDiagnostics() =>
      _backend.exportDiagnostics();

  // ---- setup --------------------------------------------------------------------

  static Future<SetupStatus> setupStatus() => _backend.setupStatus();

  static Future<void> requestPermissions({String? permission}) =>
      _backend.requestPermissions(permission: permission);

  static Future<Map<String, dynamic>> requestSinglePermission(
    String permission,
  ) => _backend.requestSinglePermission(permission);

  static Future<({bool disabled, AppStatus? status})> disableAccessibility() =>
      _backend.disableAccessibility();

  static Future<void> openSystemPage(String key) =>
      _backend.openSystemPage(key);

  static Future<AppStatus> completeSetup({String? selectedMode}) =>
      _backend.completeSetup(selectedMode: selectedMode);

  // ---- helpers ------------------------------------------------------------------

  static Future<List<SimCard>> sims() => _backend.sims();

  static Future<CountriesPayload> countries() => _backend.countries();

  static Future<MessageShape> describeMessage(
    String body, {
    bool substitute = false,
  }) => _backend.describeMessage(body, substitute: substitute);

  // ---- preserved excluded WhatsApp bridge surface -------------------------------

  static Future<AppStatus> bridgeRegister(String inviteCode, String name) =>
      _backend.bridgeRegister(inviteCode, name);

  static Future<PairingSession> bridgeCreateSession(String phone) =>
      _backend.bridgeCreateSession(phone);

  static Future<Map<String, dynamic>> bridgeSessionStatus() =>
      _backend.bridgeSessionStatus();

  static Future<String?> bridgePairingCode() => _backend.bridgePairingCode();

  static Future<BridgeState> bridgeStats() => _backend.bridgeStats();

  static Future<void> bridgeReconnect() => _backend.bridgeReconnect();

  static Future<AppStatus> bridgeLogout() => _backend.bridgeLogout();

  // ---- on-device Linked Devices WhatsApp (whatsmeow) ------------------------

  static Future<Map<String, dynamic>> localWaStatus() =>
      _backend.localWaStatus();

  static Future<String?> localWaStartPairing(String phone) =>
      _backend.localWaStartPairing(phone);

  static Future<Map<String, dynamic>> localWaReconnect() =>
      _backend.localWaReconnect();

  static Future<AppStatus> localWaLogout() => _backend.localWaLogout();

  static Future<void> testSend({
    required String channel,
    required String to,
    required String text,
  }) => _backend.testSend(channel: channel, to: to, text: text);
}

// ---- models ---------------------------------------------------------------------

class AppStatus {
  AppStatus({
    required this.settings,
    required this.today,
    required this.health,
    required this.bridgeLinked,
    this.localWaLinked = false,
    required this.whatsappInstalled,
    required this.accessibilityEnabled,
    required this.setupComplete,
    required this.recent,
    required this.appVersion,
    this.resolvedCountryCode = '1',
    this.legacyCountryWarning = false,
    this.pauseUntil = 0,
    this.activeModeId = 0,
    this.activeModeName,
    this.activeModeTemplate,
    this.favoritesCount = 0,
    this.templatesCount = 0,
    this.transports,
  });

  final String appVersion;
  final Map<String, String> settings;
  final DayCounts today;
  final Health health;
  final bool bridgeLinked;
  final bool localWaLinked;
  final bool whatsappInstalled;
  final bool accessibilityEnabled;
  final bool setupComplete;
  final List<LogEntry> recent;
  final String resolvedCountryCode;
  final bool legacyCountryWarning;
  final int pauseUntil;
  final int activeModeId;
  final String? activeModeName;
  final String? activeModeTemplate;
  final int favoritesCount;
  final int templatesCount;
  final Map<String, dynamic>? transports;

  factory AppStatus.fromJson(Map<String, dynamic> json) => AppStatus(
    settings: (json['settings'] as Map).map((k, v) => MapEntry('$k', '$v')),
    today: DayCounts.fromJson(Map<String, dynamic>.from(json['today'] as Map)),
    health: Health.fromJson(Map<String, dynamic>.from(json['health'] as Map)),
    bridgeLinked: json['bridgeLinked'] as bool? ?? false,
    localWaLinked: json['localWaLinked'] as bool? ?? false,
    whatsappInstalled: json['whatsappInstalled'] as bool? ?? false,
    accessibilityEnabled: json['accessibilityEnabled'] as bool? ?? false,
    setupComplete: json['setupComplete'] as bool? ?? false,
    recent: ((json['recent'] as List?) ?? const [])
        .map((e) => LogEntry.fromJson(e))
        .toList(),
    appVersion: json['appVersion'] as String? ?? '?',
    resolvedCountryCode: json['resolvedCountryCode'] as String? ?? '1',
    legacyCountryWarning: json['legacyCountryWarning'] as bool? ?? false,
    pauseUntil: json['pauseUntil'] as int? ?? 0,
    activeModeId: (json['activeModeId'] as num?)?.toInt() ?? 0,
    activeModeName: json['activeModeName'] as String?,
    activeModeTemplate: json['activeModeTemplate'] as String?,
    favoritesCount: (json['favoritesCount'] as num?)?.toInt() ?? 0,
    templatesCount: (json['templatesCount'] as num?)?.toInt() ?? 0,
    transports: json['transports'] is Map
        ? Map<String, dynamic>.from(json['transports'] as Map)
        : null,
  );

  bool get masterEnabled => settings['master_enabled'] == '1';
  bool get isTimedPaused => pauseUntil > DateTime.now().millisecondsSinceEpoch;
  bool get isEffectivelyPaused => !masterEnabled || isTimedPaused;
  String get theme => settings['theme'] ?? 'dark';
  String get defaultSmsMessage => settings['default_sms_message'] ?? '';
  bool get defaultSmsEnabled => settings['default_sms_enabled'] != '0';
  int get delaySeconds =>
      int.tryParse(settings['default_delay_seconds'] ?? '0') ?? 0;
  String get counterResetMode => settings['counter_reset_mode'] ?? 'answered';
  String get defaultChannel => settings['default_channel'] ?? 'sms';
  String get whatsappMode => settings['whatsapp_mode'] ?? 'local';
  bool get whatsappEnabled => settings['whatsapp_enabled'] != '0';
  bool get whatsappFallbackToSms => settings['whatsapp_fallback_to_sms'] == '1';
  bool get bridgeConsentAccepted => settings['bridge_consent_accepted'] == '1';
  bool get isWhatsAppReady =>
      whatsappEnabled &&
      switch (whatsappMode) {
        'bridge' => bridgeLinked,
        'device' => whatsappInstalled && accessibilityEnabled,
        _ => localWaLinked,
      };
  bool get quietEnabled => settings['quiet_enabled'] == '1';
  int get quietStart => int.tryParse(settings['quiet_start'] ?? '1380') ?? 1380;
  int get quietEnd => int.tryParse(settings['quiet_end'] ?? '480') ?? 480;
  bool get dailySummaryEnabled => settings['daily_summary_enabled'] == '1';
  int get dailySummaryMinute =>
      int.tryParse(settings['daily_summary_minute'] ?? '1260') ?? 1260;
  String get listMode => settings['list_mode'] ?? 'off';
  int get dedupeMinutes =>
      int.tryParse(settings['dedupe_minutes'] ?? '10') ?? 10;
  int get simSubscriptionId =>
      int.tryParse(settings['sim_subscription_id'] ?? '-1') ?? -1;
  String get bridgeUrl => settings['bridge_url'] ?? 'https://ctm.ubermensch.cc';
  String get countryCodeSetting => settings['default_country_code'] ?? 'auto';
  String get countryCode => resolvedCountryCode;
  bool get autoCutOnSchedule => settings['auto_cut_on_schedule'] != '0';
  bool get replyOnRejected => settings['reply_on_rejected'] == '1';
  int get replyExpiryMinutes =>
      int.tryParse(settings['reply_expiry_minutes'] ?? '60') ?? 60;
  String get rulePriorityMode =>
      settings['rule_priority_mode'] ?? 'timed_first';
  String get availabilityReason =>
      settings['availability_reason'] ?? 'in a meeting';
  String get fallbackName => settings['fallback_name'] ?? 'there';
  int get callbackEtaMinutes =>
      int.tryParse(settings['callback_eta_minutes'] ?? '15') ?? 15;
  int get maxRepliesPerNumberDay =>
      int.tryParse(settings['max_replies_per_number_day'] ?? '5') ?? 5;
  int get maxSmsPerDay =>
      int.tryParse(settings['max_sms_per_day'] ?? '50') ?? 50;
  bool get autoRetrySms => settings['auto_retry_sms'] != '0';
  String get notificationPrivacy => settings['notification_privacy'] ?? 'full';
  int get historyRetentionDays =>
      int.tryParse(settings['history_retention_days'] ?? '0') ?? 0;
}

class DayCounts {
  const DayCounts({
    required this.missed,
    required this.sent,
    required this.failed,
    required this.cancelled,
    required this.skipped,
  });

  final int missed;
  final int sent;
  final int failed;
  final int cancelled;
  final int skipped;

  factory DayCounts.fromJson(Map<String, dynamic> json) => DayCounts(
    missed: json['missed'] as int? ?? 0,
    sent: json['sent'] as int? ?? 0,
    failed: json['failed'] as int? ?? 0,
    cancelled: json['cancelled'] as int? ?? 0,
    skipped: json['skipped'] as int? ?? 0,
  );
}

class Health {
  const Health({
    required this.ringsSeen,
    required this.alarmsFired,
    required this.watchdogRestarts,
    required this.startRefusals,
    required this.lastEventKind,
    required this.lastEventAt,
    this.inexactAlarms24h = 0,
    this.lastDispatchAt,
    this.pendingOutbox = 0,
    this.pendingCallbacks = 0,
    this.smsReady = true,
    this.permissionsGranted = true,
    this.batteryUnrestricted = true,
    this.exactAlarms = true,
  });

  final int ringsSeen;
  final int alarmsFired;
  final int watchdogRestarts;
  final int startRefusals;
  final String? lastEventKind;
  final int? lastEventAt;
  final int inexactAlarms24h;
  final int? lastDispatchAt;
  final int pendingOutbox;
  final int pendingCallbacks;
  final bool smsReady;
  final bool permissionsGranted;
  final bool batteryUnrestricted;
  final bool exactAlarms;

  factory Health.fromJson(Map<String, dynamic> json) => Health(
    ringsSeen: json['ringsSeen24h'] as int? ?? 0,
    alarmsFired: json['alarmsFired24h'] as int? ?? 0,
    watchdogRestarts: json['watchdogRestarts24h'] as int? ?? 0,
    startRefusals: json['startRefusals24h'] as int? ?? 0,
    inexactAlarms24h: json['inexactAlarms24h'] as int? ?? 0,
    lastEventKind: json['lastEventKind'] as String?,
    lastEventAt: json['lastEventAt'] as int?,
    lastDispatchAt: json['lastDispatchAt'] as int?,
    pendingOutbox: json['pendingOutbox'] as int? ?? 0,
    pendingCallbacks: json['pendingCallbacks'] as int? ?? 0,
    smsReady: json['smsReady'] as bool? ?? true,
    permissionsGranted: json['permissionsGranted'] as bool? ?? true,
    batteryUnrestricted: json['batteryUnrestricted'] as bool? ?? true,
    exactAlarms: json['exactAlarms'] as bool? ?? true,
  );

  bool get looksHealthy =>
      startRefusals == 0 &&
      watchdogRestarts < 10 &&
      permissionsGranted &&
      smsReady &&
      batteryUnrestricted;
}

class RulesPayload {
  const RulesPayload({required this.rules, required this.conflicts});

  final List<Rule> rules;
  final List<String> conflicts;
}

class Rule {
  Rule({
    this.id,
    required this.name,
    this.enabled = true,
    this.attemptMin,
    this.attemptMax,
    this.timeStart,
    this.timeEnd,
    this.daysOfWeek,
    this.allowInQuietHours = false,
    this.pausedUntil,
    this.specificNumbers = const [],
    this.contactFilter = 'any',
    this.channel = 'sms',
    this.delaySeconds,
    this.messages = const [],
  });

  final int? id;
  final String name;
  final bool enabled;
  final int? attemptMin;
  final int? attemptMax;
  final int? timeStart;
  final int? timeEnd;
  final List<int>? daysOfWeek;
  final bool allowInQuietHours;
  final int? pausedUntil;
  final List<String> specificNumbers;
  final String contactFilter;
  final String channel;
  final int? delaySeconds;
  final List<String> messages;

  factory Rule.fromJson(Map<String, dynamic> json) => Rule(
    id: json['id'] as int?,
    name: json['name'] as String? ?? 'Rule',
    enabled: json['enabled'] as bool? ?? true,
    attemptMin: json['attemptMin'] as int?,
    attemptMax: json['attemptMax'] as int?,
    timeStart: json['timeStart'] as int?,
    timeEnd: json['timeEnd'] as int?,
    daysOfWeek: (json['daysOfWeek'] as List?)?.map((e) => e as int).toList(),
    allowInQuietHours: json['allowInQuietHours'] as bool? ?? false,
    pausedUntil: json['pausedUntil'] as int?,
    specificNumbers: ((json['specificNumbers'] as List?) ?? const [])
        .map((e) => '$e')
        .toList(),
    contactFilter: json['contactFilter'] as String? ?? 'any',
    channel: json['channel'] as String? ?? 'sms',
    delaySeconds: json['delaySeconds'] as int?,
    messages: ((json['messages'] as List?) ?? const [])
        .map((e) => '$e')
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'enabled': enabled,
    'attemptMin': attemptMin,
    'attemptMax': attemptMax,
    'timeStart': timeStart,
    'timeEnd': timeEnd,
    'daysOfWeek': daysOfWeek,
    'allowInQuietHours': allowInQuietHours,
    'pausedUntil': pausedUntil,
    'specificNumbers': specificNumbers,
    'contactFilter': contactFilter,
    'channel': channel,
    'delaySeconds': delaySeconds,
    'messages': messages,
  };

  Rule copyWith({
    String? name,
    bool? enabled,
    Object? attemptMin = _unset,
    Object? attemptMax = _unset,
    Object? timeStart = _unset,
    Object? timeEnd = _unset,
    Object? daysOfWeek = _unset,
    bool? allowInQuietHours,
    Object? pausedUntil = _unset,
    List<String>? specificNumbers,
    String? contactFilter,
    String? channel,
    Object? delaySeconds = _unset,
    List<String>? messages,
  }) => Rule(
    id: id,
    name: name ?? this.name,
    enabled: enabled ?? this.enabled,
    attemptMin: attemptMin == _unset ? this.attemptMin : attemptMin as int?,
    attemptMax: attemptMax == _unset ? this.attemptMax : attemptMax as int?,
    timeStart: timeStart == _unset ? this.timeStart : timeStart as int?,
    timeEnd: timeEnd == _unset ? this.timeEnd : timeEnd as int?,
    daysOfWeek: daysOfWeek == _unset
        ? this.daysOfWeek
        : daysOfWeek as List<int>?,
    allowInQuietHours: allowInQuietHours ?? this.allowInQuietHours,
    pausedUntil: pausedUntil == _unset ? this.pausedUntil : pausedUntil as int?,
    specificNumbers: specificNumbers ?? this.specificNumbers,
    contactFilter: contactFilter ?? this.contactFilter,
    channel: channel ?? this.channel,
    delaySeconds: delaySeconds == _unset
        ? this.delaySeconds
        : delaySeconds as int?,
    messages: messages ?? this.messages,
  );

  static const Object _unset = Object();

  bool get isTimeRule => timeStart != null && timeEnd != null;
  bool get isPaused =>
      pausedUntil != null &&
      pausedUntil! > DateTime.now().millisecondsSinceEpoch;

  bool isActiveAt(DateTime at) {
    if (!enabled || isPaused || !isTimeRule) return false;
    if (daysOfWeek != null &&
        daysOfWeek!.isNotEmpty &&
        !daysOfWeek!.contains(at.weekday)) {
      return false;
    }
    final start = timeStart!;
    final end = timeEnd!;
    final minute = at.hour * 60 + at.minute;
    if (start == end) return false;
    return start < end
        ? (minute >= start && minute < end)
        : (minute >= start || minute < end);
  }

  String get daysLabel {
    final d = daysOfWeek;
    if (d == null || d.isEmpty || d.length == 7) return 'Every day';
    final sorted = [...d]..sort();
    if (sorted.length == 5 && sorted.first == 1 && sorted.last == 5) {
      return 'Weekdays';
    }
    if (sorted.length == 2 && sorted[0] == 6 && sorted[1] == 7) {
      return 'Weekends';
    }
    const names = {
      1: 'Mon',
      2: 'Tue',
      3: 'Wed',
      4: 'Thu',
      5: 'Fri',
      6: 'Sat',
      7: 'Sun',
    };
    return sorted.map((e) => names[e] ?? '$e').join(', ');
  }

  String get attemptLabel {
    if (attemptMin == null && attemptMax == null) return 'Any call';
    if (attemptMin != null && attemptMin == attemptMax) {
      return '${_ordinal(attemptMin!)} call';
    }
    if (attemptMin != null && attemptMax == null) {
      return '${_ordinal(attemptMin!)} call onwards';
    }
    if (attemptMin == null && attemptMax != null) {
      return 'Up to the ${_ordinal(attemptMax!)} call';
    }
    return 'Calls ${attemptMin!}–${attemptMax!}';
  }

  static String _ordinal(int n) {
    if (n >= 11 && n <= 13) return '${n}th';
    return switch (n % 10) {
      1 => '${n}st',
      2 => '${n}nd',
      3 => '${n}rd',
      _ => '${n}th',
    };
  }
}

class MessageTemplate {
  const MessageTemplate({
    required this.id,
    required this.body,
    required this.createdAt,
    this.modeId,
    this.modeName,
  });

  final int id;
  final String body;
  final int createdAt;
  final int? modeId;
  final String? modeName;

  factory MessageTemplate.fromJson(Map<String, dynamic> json) =>
      MessageTemplate(
        id: json['id'] as int,
        body: json['body'] as String? ?? '',
        createdAt: json['createdAt'] as int? ?? 0,
        modeId: (json['modeId'] as num?)?.toInt(),
        modeName: json['modeName'] as String?,
      );
}

class ModeItem {
  const ModeItem({
    required this.id,
    required this.name,
    this.templateId,
    this.templateBody,
  });

  final int id;
  final String name;
  final int? templateId;
  final String? templateBody;

  factory ModeItem.fromJson(Map<String, dynamic> json) => ModeItem(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String? ?? '',
    templateId: (json['templateId'] as num?)?.toInt(),
    templateBody: json['templateBody'] as String?,
  );
}

class ModesPayload {
  const ModesPayload({required this.activeModeId, required this.modes});

  final int activeModeId;
  final List<ModeItem> modes;

  factory ModesPayload.fromJson(Map<String, dynamic> json) => ModesPayload(
    activeModeId: (json['activeModeId'] as num?)?.toInt() ?? 0,
    modes: ((json['modes'] as List?) ?? const [])
        .map((e) => ModeItem.fromJson(e))
        .toList(),
  );
}

class PhoneContact {
  const PhoneContact({
    required this.name,
    required this.e164,
    required this.pretty,
  });

  final String name;
  final String e164;
  final String pretty;

  factory PhoneContact.fromJson(Map<String, dynamic> json) => PhoneContact(
    name: json['name'] as String? ?? '',
    e164: json['e164'] as String? ?? '',
    pretty: json['pretty'] as String? ?? '',
  );
}

class ContactsPayload {
  const ContactsPayload({required this.granted, required this.contacts});

  final bool granted;
  final List<PhoneContact> contacts;

  factory ContactsPayload.fromJson(Map<String, dynamic> json) =>
      ContactsPayload(
        granted: json['granted'] as bool? ?? false,
        contacts: ((json['contacts'] as List?) ?? const [])
            .map((e) => PhoneContact.fromJson(e))
            .toList(),
      );
}

class FavoriteMessage {
  const FavoriteMessage({
    required this.id,
    required this.favoriteId,
    required this.body,
    this.modeId,
    this.modeName,
    this.isSelected = false,
  });

  final int id;
  final int favoriteId;
  final String body;
  final int? modeId;
  final String? modeName;
  final bool isSelected;

  factory FavoriteMessage.fromJson(Map<String, dynamic> json) =>
      FavoriteMessage(
        id: (json['id'] as num).toInt(),
        favoriteId: (json['favoriteId'] as num).toInt(),
        body: json['body'] as String? ?? '',
        modeId: (json['modeId'] as num?)?.toInt(),
        modeName: json['modeName'] as String?,
        isSelected: json['isSelected'] as bool? ?? false,
      );
}

class FavoritePerson {
  const FavoritePerson({
    required this.id,
    required this.e164,
    required this.pretty,
    required this.displayName,
    this.messages = const [],
  });

  final int id;
  final String e164;
  final String pretty;
  final String displayName;
  final List<FavoriteMessage> messages;

  factory FavoritePerson.fromJson(Map<String, dynamic> json) => FavoritePerson(
    id: (json['id'] as num).toInt(),
    e164: json['e164'] as String? ?? '',
    pretty: json['pretty'] as String? ?? '',
    displayName: json['displayName'] as String? ?? '',
    messages: ((json['messages'] as List?) ?? const [])
        .map((e) => FavoriteMessage.fromJson(e))
        .toList(),
  );
}

class LogEntry {
  const LogEntry({
    required this.id,
    required this.display,
    required this.occurredAt,
    required this.state,
    this.e164,
    this.attemptIndex,
    this.cancelReason,
    this.ruleName,
    this.callOutcome,
    this.callbackDone = false,
    this.explanation,
    this.messageCount = 0,
    this.failedCount = 0,
    this.channels,
  });

  final int id;
  final String display;
  final int occurredAt;
  final String state;
  final String? e164;
  final int? attemptIndex;
  final String? cancelReason;
  final String? ruleName;
  final String? callOutcome;
  final bool callbackDone;
  final String? explanation;
  final int messageCount;
  final int failedCount;
  final String? channels;

  factory LogEntry.fromJson(Map<String, dynamic> json) => LogEntry(
    id: json['id'] as int,
    display: json['display'] as String? ?? 'Unknown',
    occurredAt: json['occurredAt'] as int,
    state: json['state'] as String? ?? 'scheduled',
    e164: json['e164'] as String?,
    attemptIndex: json['attemptIndex'] as int?,
    cancelReason: json['cancelReason'] as String?,
    ruleName: json['ruleName'] as String?,
    callOutcome: json['callOutcome'] as String?,
    callbackDone: json['callbackDone'] as bool? ?? false,
    explanation: json['explanation'] as String?,
    messageCount: json['messageCount'] as int? ?? 0,
    failedCount: json['failedCount'] as int? ?? 0,
    channels: json['channels'] as String?,
  );
}

class OutboxMessage {
  const OutboxMessage({
    required this.id,
    required this.channel,
    required this.body,
    required this.status,
    required this.scheduledAt,
    this.error,
    this.sentAt,
    this.deliveredAt,
    this.partsTotal = 1,
    this.partsSent = 0,
    this.partsDelivered = 0,
    this.partsFailed = 0,
  });

  final int id;
  final String channel;
  final String body;
  final String status;
  final int scheduledAt;
  final String? error;
  final int? sentAt;
  final int? deliveredAt;
  final int partsTotal;
  final int partsSent;
  final int partsDelivered;
  final int partsFailed;

  factory OutboxMessage.fromJson(Map<String, dynamic> json) => OutboxMessage(
    id: json['id'] as int,
    channel: json['channel'] as String,
    body: json['body'] as String? ?? '',
    status: json['status'] as String? ?? 'pending',
    scheduledAt: json['scheduledAt'] as int? ?? 0,
    error: json['error'] as String?,
    sentAt: json['sentAt'] as int?,
    deliveredAt: json['deliveredAt'] as int?,
    partsTotal: json['partsTotal'] as int? ?? 1,
    partsSent: json['partsSent'] as int? ?? 0,
    partsDelivered: json['partsDelivered'] as int? ?? 0,
    partsFailed: json['partsFailed'] as int? ?? 0,
  );
}

class LogDetail {
  const LogDetail({
    required this.id,
    required this.display,
    required this.prettyNumber,
    required this.occurredAt,
    required this.state,
    required this.messages,
    this.e164,
    this.contactName,
    this.attemptIndex,
    this.cancelReason,
    this.ruleName,
    this.dispatchedAt,
    this.callOutcome,
    this.callbackDone = false,
    this.explanation,
  });

  final int id;
  final String display;
  final String prettyNumber;
  final int occurredAt;
  final String state;
  final List<OutboxMessage> messages;
  final String? e164;
  final String? contactName;
  final int? attemptIndex;
  final String? cancelReason;
  final String? ruleName;
  final int? dispatchedAt;
  final String? callOutcome;
  final bool callbackDone;
  final String? explanation;

  factory LogDetail.fromJson(Map<String, dynamic> json) => LogDetail(
    id: json['id'] as int,
    display: json['display'] as String? ?? 'Unknown',
    prettyNumber: json['prettyNumber'] as String? ?? '',
    occurredAt: json['occurredAt'] as int,
    state: json['state'] as String? ?? 'scheduled',
    messages: ((json['messages'] as List?) ?? const [])
        .map((e) => OutboxMessage.fromJson(e))
        .toList(),
    e164: json['e164'] as String?,
    contactName: json['contactName'] as String?,
    attemptIndex: json['attemptIndex'] as int?,
    cancelReason: json['cancelReason'] as String?,
    ruleName: json['ruleName'] as String?,
    dispatchedAt: json['dispatchedAt'] as int?,
    callOutcome: json['callOutcome'] as String?,
    callbackDone: json['callbackDone'] as bool? ?? false,
    explanation: json['explanation'] as String?,
  );
}

class ListedNumber {
  const ListedNumber({
    required this.id,
    required this.e164,
    required this.pretty,
    this.note,
  });

  final int id;
  final String e164;
  final String pretty;
  final String? note;

  factory ListedNumber.fromJson(Map<String, dynamic> json) => ListedNumber(
    id: json['id'] as int,
    e164: json['e164'] as String,
    pretty: json['pretty'] as String? ?? json['e164'] as String,
    note: json['note'] as String?,
  );
}

class SimCard {
  const SimCard({required this.id, required this.label});

  final int id;
  final String label;

  factory SimCard.fromJson(Map<String, dynamic> json) =>
      SimCard(id: json['id'] as int, label: json['label'] as String? ?? 'SIM');
}

class CountryOption {
  const CountryOption({
    required this.iso,
    required this.code,
    required this.name,
  });

  final String iso;
  final String code;
  final String name;

  factory CountryOption.fromJson(Map<String, dynamic> json) => CountryOption(
    iso: json['iso'] as String? ?? '',
    code: json['code'] as String? ?? '',
    name: json['name'] as String? ?? '',
  );
}

class CountriesPayload {
  const CountriesPayload({required this.detected, required this.countries});

  final String detected;
  final List<CountryOption> countries;
}

class SimulationMessage {
  const SimulationMessage({
    required this.body,
    required this.chars,
    required this.parts,
    required this.unicode,
  });

  final String body;
  final int chars;
  final int parts;
  final bool unicode;

  factory SimulationMessage.fromJson(Map<String, dynamic> json) =>
      SimulationMessage(
        body: json['body'] as String? ?? '',
        chars: json['chars'] as int? ?? 0,
        parts: json['parts'] as int? ?? 1,
        unicode: json['unicode'] as bool? ?? false,
      );
}

class SimulationResult {
  const SimulationResult({
    required this.decision,
    required this.reason,
    required this.trace,
    required this.renderedMessages,
    this.ruleName,
    this.channel,
    this.delaySeconds,
  });

  final String decision;
  final String reason;
  final List<String> trace;
  final List<SimulationMessage> renderedMessages;
  final String? ruleName;
  final String? channel;
  final int? delaySeconds;

  factory SimulationResult.fromJson(Map<String, dynamic> json) =>
      SimulationResult(
        decision: json['decision'] as String? ?? 'skip',
        reason: json['reason'] as String? ?? '',
        ruleName: json['ruleName'] as String?,
        channel: json['channel'] as String?,
        delaySeconds: json['delaySeconds'] as int?,
        trace: ((json['trace'] as List?) ?? const []).map((e) => '$e').toList(),
        renderedMessages: ((json['renderedMessages'] as List?) ?? const [])
            .map((e) => SimulationMessage.fromJson(e))
            .toList(),
      );
}

class BootstrapPayload {
  const BootstrapPayload({
    required this.status,
    required this.rulesPayload,
    required this.templates,
  });

  final AppStatus status;
  final RulesPayload rulesPayload;
  final List<MessageTemplate> templates;
}

class MessageShape {
  const MessageShape({
    required this.chars,
    required this.parts,
    required this.unicode,
    this.preview,
    this.unknownPlaceholders = const [],
  });

  final int chars;
  final int parts;
  final bool unicode;
  final String? preview;
  final List<String> unknownPlaceholders;

  factory MessageShape.fromJson(Map<String, dynamic> json) => MessageShape(
    chars: json['chars'] as int? ?? 0,
    parts: json['parts'] as int? ?? 1,
    unicode: json['unicode'] as bool? ?? false,
    preview: json['preview'] as String?,
    unknownPlaceholders: ((json['unknownPlaceholders'] as List?) ?? const [])
        .map((e) => '$e')
        .toList(),
  );

  static const _gsmExt = r'^{}[]~|\€';
  static const _gsmBasicExtra =
      '@£\$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞ\x1bÆæßÉ !"#¤%&\'()*+,-./0123456789:;<=>?¡ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÑÜ§¿abcdefghijklmnopqrstuvwxyzäöñüà';

  /// Synchronous pure-Dart GSM-7 / UCS-2 SMS length & segment calculator for zero-latency keystroke feedback.
  static MessageShape localDescribe(String text) {
    var septets = 0;
    var isUnicode = false;
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      if (rune <= 0xFFFF && _gsmBasicExtra.contains(ch)) {
        septets += 1;
      } else if (_gsmExt.contains(ch)) {
        septets += 2;
      } else {
        isUnicode = true;
        break;
      }
    }
    if (isUnicode) {
      final chars = text.length;
      final parts = chars <= 70 ? 1 : (chars + 66) ~/ 67;
      return MessageShape(chars: chars, parts: parts, unicode: true);
    }
    final parts = septets <= 160 ? 1 : (septets + 152) ~/ 153;
    return MessageShape(chars: septets, parts: parts, unicode: false);
  }

  int get perPart => unicode ? 70 : 160;
}

class PermissionItem {
  const PermissionItem({
    required this.permission,
    required this.label,
    required this.why,
    required this.granted,
    this.group = 'core',
    this.optional = false,
  });

  final String permission;
  final String label;
  final String why;
  final bool granted;
  final String group;
  final bool optional;

  factory PermissionItem.fromJson(Map<String, dynamic> json) => PermissionItem(
    permission: json['permission'] as String,
    label: json['label'] as String? ?? '',
    why: json['why'] as String? ?? '',
    granted: json['granted'] as bool? ?? false,
    group: json['group'] as String? ?? 'core',
    optional: json['optional'] as bool? ?? false,
  );
}

class VendorStep {
  const VendorStep({
    required this.key,
    required this.title,
    required this.detail,
    required this.manualOnly,
  });

  final String key;
  final String title;
  final String detail;
  final bool manualOnly;

  factory VendorStep.fromJson(Map<String, dynamic> json) => VendorStep(
    key: json['key'] as String,
    title: json['title'] as String? ?? '',
    detail: json['detail'] as String? ?? '',
    manualOnly: json['manualOnly'] as bool? ?? false,
  );
}

class SetupStatus {
  const SetupStatus({
    required this.permissions,
    required this.vendorSteps,
    required this.batteryUnrestricted,
    required this.exactAlarms,
    required this.isXiaomi,
    required this.manufacturer,
    required this.model,
    required this.androidVersion,
    required this.whatsappInstalled,
    required this.accessibilityEnabled,
    required this.setupComplete,
  });

  final List<PermissionItem> permissions;
  final List<VendorStep> vendorSteps;
  final bool batteryUnrestricted;
  final bool exactAlarms;
  final bool isXiaomi;
  final String manufacturer;
  final String model;
  final String androidVersion;
  final bool whatsappInstalled;
  final bool accessibilityEnabled;
  final bool setupComplete;

  factory SetupStatus.fromJson(Map<String, dynamic> json) => SetupStatus(
    permissions: ((json['permissions'] as List?) ?? const [])
        .map((e) => PermissionItem.fromJson(e))
        .toList(),
    vendorSteps: ((json['vendorSteps'] as List?) ?? const [])
        .map((e) => VendorStep.fromJson(e))
        .toList(),
    batteryUnrestricted: json['batteryUnrestricted'] as bool? ?? false,
    exactAlarms: json['exactAlarms'] as bool? ?? false,
    isXiaomi: json['isXiaomi'] as bool? ?? false,
    manufacturer: json['manufacturer'] as String? ?? '',
    model: json['model'] as String? ?? '',
    androidVersion: json['androidVersion'] as String? ?? '',
    whatsappInstalled: json['whatsappInstalled'] as bool? ?? false,
    accessibilityEnabled: json['accessibilityEnabled'] as bool? ?? false,
    setupComplete: json['setupComplete'] as bool? ?? false,
  );

  bool get allPermissionsGranted => permissions.every((p) => p.granted);
  bool get allCoreGranted =>
      permissions.where((p) => !p.optional).every((p) => p.granted);
  int get grantedCount => permissions.where((p) => p.granted).length;
  int get coreTotalCount => permissions.where((p) => !p.optional).length;
  int get coreGrantedCount =>
      permissions.where((p) => !p.optional && p.granted).length;
  bool get ready => allCoreGranted && batteryUnrestricted && exactAlarms;
}

class BridgeState {
  const BridgeState({
    required this.linked,
    required this.connected,
    required this.canReconnect,
    this.status,
    this.messagesSent = 0,
    this.lastError,
    this.reachable = true,
  });

  final bool linked;
  final bool connected;
  final bool canReconnect;
  final String? status;
  final int messagesSent;
  final String? lastError;
  final bool reachable;

  factory BridgeState.fromJson(Map<String, dynamic> json) => BridgeState(
    linked: json['linked'] as bool? ?? false,
    connected: json['connected'] as bool? ?? false,
    canReconnect: json['canReconnect'] as bool? ?? false,
    status: json['status'] as String?,
    messagesSent: json['messagesSent'] as int? ?? 0,
    lastError: json['lastError'] as String?,
  );

  static const BridgeState unreachable = BridgeState(
    linked: false,
    connected: false,
    canReconnect: false,
    reachable: false,
  );

  String get summary {
    if (!reachable) return 'Bridge unreachable';
    if (connected) return 'Linked and ready';
    if (!linked) return 'Not linked yet';
    if (canReconnect) {
      return lastError == null ? 'Disconnected' : 'Disconnected — $lastError';
    }
    return 'Session ended — pair again';
  }
}

class PairingSession {
  const PairingSession({
    required this.sessionId,
    required this.linkUrl,
    required this.expiresAt,
  });

  final String sessionId;
  final String linkUrl;
  final int expiresAt;

  factory PairingSession.fromJson(Map<String, dynamic> json) => PairingSession(
    sessionId: json['sessionId'] as String,
    linkUrl: json['linkUrl'] as String,
    expiresAt: json['expiresAt'] as int? ?? 0,
  );
}
