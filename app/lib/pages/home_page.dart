import 'package:flutter/cupertino.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.onOpenTab,
    required this.onOpenCallbacks,
  });

  final void Function(int index) onOpenTab;
  final VoidCallback onOpenCallbacks;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _togglingMaster = false;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final status = app.status;
    final colors = AppColors.of(context);

    if (status == null) {
      return const CupertinoPageScaffold(
        child: Center(child: CupertinoActivityIndicator()),
      );
    }

    final now = DateTime.now();
    final rules = app.rules;
    final timeRules = rules.where((r) => r.isTimeRule).toList();
    final activeTimeRule = timeRules.cast<Rule?>().firstWhere(
      (r) => r!.isActiveAt(now),
      orElse: () => null,
    );

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      child: CustomScrollView(
        slivers: [
          const CupertinoSliverNavigationBar(largeTitle: Text('ReplyX')),
          CupertinoSliverRefreshControl(onRefresh: app.refresh),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _autoReply(context, app, status, activeTimeRule, now),
                if (!status.health.looksHealthy)
                  _readinessWarning(context, status.health),
                if (status.legacyCountryWarning)
                  _legacyCountryBanner(context, app, status),
                if (status.health.pendingCallbacks > 0)
                  _pendingCallbacksBanner(
                    context,
                    status.health.pendingCallbacks,
                  ),
                _defaultReply(context, app, status),
                _schedules(context, app, timeRules, now),
                _templates(context, app, status),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _autoReply(
    BuildContext context,
    AppController app,
    AppStatus status,
    Rule? activeRule,
    DateTime now,
  ) {
    final colors = AppColors.of(context);
    final effectiveOn = !status.isEffectivelyPaused;
    final String subtitle;

    if (!status.masterEnabled) {
      subtitle = 'Off';
    } else if (status.isTimedPaused) {
      subtitle = 'Paused until ${When.time(status.pauseUntil)}';
    } else if (!status.health.permissionsGranted || !status.health.smsReady) {
      subtitle = 'Missing permissions — SMS unavailable';
    } else if (activeRule != null) {
      final start = When.minuteOfDay(activeRule.timeStart!);
      final end = When.minuteOfDay(activeRule.timeEnd!);
      subtitle = 'Schedule active · $start–$end';
    } else {
      final delay = status.delaySeconds;
      subtitle = delay == 0
          ? 'Replies immediately'
          : 'Waits ${When.duration(delay)} before replying';
    }

    return InsetSection(
      margin: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 0),
      children: [
        InsetTile(
          title: 'Auto-reply',
          subtitle: subtitle,
          leading: StatusDot(
            color: !effectiveOn
                ? colors.tertiaryLabel
                : status.health.looksHealthy
                ? colors.success
                : colors.warning,
            size: 10,
          ),
          trailing: _togglingMaster
              ? const CupertinoActivityIndicator(radius: 9)
              : Semantics(
                  label: 'Auto-reply',
                  child: BrandSwitch(
                    value: effectiveOn,
                    onChanged: (value) => _toggleMaster(context, app, value),
                  ),
                ),
        ),
        if (status.isTimedPaused)
          InsetTile(
            title: 'Resume now',
            titleColor: colors.tint,
            leading: const GlyphBadge(icon: CupertinoIcons.play_fill),
            onTap: () => _setPause(context, app, 0, masterEnabled: true),
          )
        else if (status.masterEnabled)
          InsetTile(
            title: 'Pause temporarily',
            leading: const GlyphBadge(icon: CupertinoIcons.pause_fill),
            showChevron: true,
            onTap: () => _openPauseSheet(context, app, now),
          ),
      ],
    );
  }

  Future<void> _toggleMaster(
    BuildContext context,
    AppController app,
    bool value,
  ) async {
    setState(() => _togglingMaster = true);
    try {
      await app.setPause(untilMs: 0, masterEnabled: value);
    } catch (e) {
      if (context.mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _togglingMaster = false);
    }
  }

  Future<void> _setPause(
    BuildContext context,
    AppController app,
    int untilMs, {
    bool? masterEnabled,
  }) async {
    setState(() => _togglingMaster = true);
    try {
      await app.setPause(untilMs: untilMs, masterEnabled: masterEnabled);
    } catch (e) {
      if (context.mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _togglingMaster = false);
    }
  }

  Future<void> _openPauseSheet(
    BuildContext context,
    AppController app,
    DateTime now,
  ) async {
    final nowMs = now.millisecondsSinceEpoch;
    final tomorrowEight = DateTime(
      now.year,
      now.month,
      now.day + 1,
      8,
      0,
    ).millisecondsSinceEpoch;

    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text(
          'Pause auto-replies',
          style: TextStyle(fontFamily: 'Inter'),
        ),
        message: const Text(
          'Calls will still be logged while paused, and replies resume automatically when the timer ends.',
          style: TextStyle(fontFamily: 'Inter'),
        ),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _setPause(context, app, nowMs + 60 * 60 * 1000);
            },
            child: const Text(
              'Pause for 1 hour',
              style: TextStyle(fontFamily: 'Inter'),
            ),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _setPause(context, app, nowMs + 3 * 60 * 60 * 1000);
            },
            child: const Text(
              'Pause for 3 hours',
              style: TextStyle(fontFamily: 'Inter'),
            ),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _setPause(context, app, tomorrowEight);
            },
            child: const Text(
              'Pause until tomorrow 08:00',
              style: TextStyle(fontFamily: 'Inter'),
            ),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.of(ctx).pop();
              _setPause(context, app, 0, masterEnabled: false);
            },
            child: const Text(
              'Turn off until resumed',
              style: TextStyle(fontFamily: 'Inter'),
            ),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel', style: TextStyle(fontFamily: 'Inter')),
        ),
      ),
    );
  }

  Widget _readinessWarning(BuildContext context, Health health) {
    final colors = AppColors.of(context);
    final String title;
    final String subtitle;
    if (!health.permissionsGranted || !health.smsReady) {
      title = 'Required permissions missing';
      subtitle = 'Tap to grant phone, call log, and SMS access';
    } else if (!health.batteryUnrestricted) {
      title = 'Battery restriction active';
      subtitle = 'Android may kill ReplyX in the background';
    } else {
      title = 'Background access blocked';
      subtitle = 'Review permissions and battery settings';
    }

    return InsetSection(
      children: [
        InsetTile(
          title: title,
          subtitle: subtitle,
          leading: GlyphBadge(
            icon: CupertinoIcons.exclamationmark_triangle,
            color: colors.warning,
          ),
          showChevron: true,
          onTap: () => widget.onOpenTab(2),
        ),
      ],
    );
  }

  Widget _legacyCountryBanner(
    BuildContext context,
    AppController app,
    AppStatus status,
  ) {
    final colors = AppColors.of(context);
    return InsetSection(
      children: [
        InsetTile(
          title: 'Country code fixed to Turkey (+90)',
          subtitle:
              'Inherited from an older version. Tap to switch to SIM/network auto-detect.',
          leading: GlyphBadge(
            icon: CupertinoIcons.globe,
            color: colors.warning,
          ),
          showChevron: true,
          onTap: () => app.set('default_country_code', 'auto'),
        ),
      ],
    );
  }

  Widget _pendingCallbacksBanner(BuildContext context, int count) {
    final colors = AppColors.of(context);
    return InsetSection(
      children: [
        InsetTile(
          title: count == 1
              ? '1 missed caller to call back'
              : '$count missed callers to call back',
          subtitle: 'Review and mark callbacks in Log',
          leading: GlyphBadge(
            icon: CupertinoIcons.phone_arrow_up_right,
            color: colors.tint,
          ),
          showChevron: true,
          onTap: widget.onOpenCallbacks,
        ),
      ],
    );
  }

  Widget _schedules(
    BuildContext context,
    AppController app,
    List<Rule> rules,
    DateTime now,
  ) {
    return InsetSection(
      header: 'Schedules',
      children: [
        for (final rule in rules)
          InsetTile(
            title:
                '${When.minuteOfDay(rule.timeStart!)}–${When.minuteOfDay(rule.timeEnd!)}',
            subtitle: [
              if (rule.isActiveAt(now)) 'Active now',
              if (rule.daysOfWeek != null && rule.daysOfWeek!.isNotEmpty)
                rule.daysLabel,
              if (rule.messages.isNotEmpty) rule.messages.first,
            ].join(' · '),
            trailing: Semantics(
              label: rule.name,
              child: BrandSwitch(
                value: rule.enabled,
                onChanged: (enabled) => _toggleRule(app, rule, enabled),
              ),
            ),
            onTap: () => _openTimeSheet(context, app, rule),
          ),
        InsetTile(
          title: 'Add schedule',
          leading: const GlyphBadge(icon: CupertinoIcons.add),
          onTap: () => _openTimeSheet(context, app, null),
        ),
      ],
    );
  }

  Future<void> _toggleRule(AppController app, Rule rule, bool enabled) async {
    if (rule.id == null) return;
    try {
      final payload = await Native.toggleRuleWithConflicts(rule.id!, enabled);
      app.adoptRulesPayload(payload);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _openTimeSheet(
    BuildContext context,
    AppController app,
    Rule? existing,
  ) async {
    final changed = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (_) => _TimeScheduleSheet(rule: existing),
    );
    if (changed == true) await app.refreshRules();
  }

  Widget _defaultReply(
    BuildContext context,
    AppController app,
    AppStatus status,
  ) {
    final message = status.defaultSmsMessage.trim();
    return InsetSection(
      header: 'Default reply',
      footer:
          'Used when no schedule or custom rule matches. Supports {name}, {time}, {callback_time}.',
      children: [
        InsetTile(
          title: 'Send default reply',
          trailing: Semantics(
            label: 'Send default reply',
            child: BrandSwitch(
              value: status.defaultSmsEnabled,
              onChanged: (value) =>
                  app.set('default_sms_enabled', value ? '1' : '0'),
            ),
          ),
        ),
        InsetTile(
          title: message.isEmpty ? 'Write a reply' : message,
          maxTitleLines: 3,
          leading: const GlyphBadge(icon: CupertinoIcons.pencil),
          onTap: () => _openDefaultSheet(context, app, message),
        ),
      ],
    );
  }

  Widget _templates(BuildContext context, AppController app, AppStatus status) {
    final message = status.defaultSmsMessage.trim();
    final colors = AppColors.of(context);

    return InsetSection(
      header: 'Templates',
      footer: app.templates.isEmpty
          ? null
          : 'Select a template to use it as your default reply.',
      children: [
        for (final template in app.templates)
          InsetTile(
            title: template.body,
            leading: status.defaultSmsEnabled && template.body.trim() == message
                ? const GlyphBadge(icon: CupertinoIcons.check_mark)
                : const SizedBox(width: 24),
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => _openTemplateSheet(context, app, template),
              child: Icon(
                CupertinoIcons.pencil,
                color: colors.secondaryLabel,
                size: 18,
                semanticLabel: 'Edit template',
              ),
            ),
            onTap: () => _applyTemplate(app, template),
          ),
        InsetTile(
          title: 'Add template',
          leading: const GlyphBadge(icon: CupertinoIcons.add),
          onTap: () => _openTemplateSheet(context, app, null),
        ),
      ],
    );
  }

  Future<void> _applyTemplate(
    AppController app,
    MessageTemplate template,
  ) async {
    try {
      await app.set('default_sms_message', template.body);
      if (!(app.status?.defaultSmsEnabled ?? true)) {
        await app.set('default_sms_enabled', '1');
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _openDefaultSheet(
    BuildContext context,
    AppController app,
    String current,
  ) async {
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (_) => _DefaultMessageSheet(app: app, initialText: current),
    );
  }

  Future<void> _openTemplateSheet(
    BuildContext context,
    AppController app,
    MessageTemplate? template,
  ) async {
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (_) => _TemplateSheet(app: app, template: template),
    );
  }
}

void _insertToken(TextEditingController controller, String token) {
  final sel = controller.selection;
  final text = controller.text;
  final start = sel.isValid ? sel.start : text.length;
  final end = sel.isValid ? sel.end : text.length;
  final next = text.replaceRange(start, end, token);
  controller.value = TextEditingValue(
    text: next,
    selection: TextSelection.collapsed(offset: start + token.length),
  );
}

// =============================================================================
// 2-tap Default SMS Sheet
// =============================================================================

class _DefaultMessageSheet extends StatefulWidget {
  const _DefaultMessageSheet({required this.app, required this.initialText});

  final AppController app;
  final String initialText;

  @override
  State<_DefaultMessageSheet> createState() => _DefaultMessageSheetState();
}

class _DefaultMessageSheetState extends State<_DefaultMessageSheet> {
  late final TextEditingController _controller;
  MessageShape? _shape;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
    _controller.addListener(_describe);
    _describe();
  }

  Future<void> _describe() async {
    final text = _controller.text;
    if (text.isEmpty) {
      if (mounted) setState(() => _shape = null);
      return;
    }
    try {
      final shape = await Native.describeMessage(
        text,
        substitute: text.contains('{'),
      );
      if (mounted) setState(() => _shape = shape);
    } catch (_) {}
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save({bool alsoSaveTemplate = false}) async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      await showError(
        context,
        'Enter a message to send via SMS.',
        title: 'Empty message',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.app.set('default_sms_message', text);
      await widget.app.set('default_sms_enabled', '1');
      if (alsoSaveTemplate) {
        final alreadyExists = widget.app.templates.any(
          (t) => t.body.trim() == text,
        );
        if (!alreadyExists) {
          final updated = await Native.saveTemplate(body: text);
          widget.app.adoptTemplates(updated);
        }
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        await showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shape = _shape;

    return FormSheet(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Default reply',
                  style: AppText.headline.copyWith(color: colors.label),
                ),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Cancel',
                  style: AppText.subhead.copyWith(color: colors.secondaryLabel),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border, width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CupertinoTextField.borderless(
                  controller: _controller,
                  autofocus: true,
                  maxLines: 5,
                  minLines: 3,
                  placeholder: 'What should missed callers receive by SMS?',
                  placeholderStyle: AppText.body.copyWith(
                    color: colors.tertiaryLabel,
                  ),
                  style: AppText.body.copyWith(color: colors.label),
                  padding: EdgeInsets.zero,
                ),
                if (shape != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    '${shape.chars}/${shape.perPart} · ${shape.parts} '
                    '${shape.parts == 1 ? 'SMS part' : 'SMS parts'}'
                    '${shape.unicode ? ' · unicode' : ''}',
                    style: AppText.caption.copyWith(
                      color: shape.parts > 1
                          ? colors.warning
                          : colors.secondaryLabel,
                    ),
                  ),
                  if (shape.preview != null &&
                      _controller.text.contains('{')) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Preview: ${shape.preview}',
                      style: AppText.caption.copyWith(
                        color: colors.secondaryLabel,
                      ),
                    ),
                  ],
                  if (shape.unknownPlaceholders.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Unknown placeholder(s): ${shape.unknownPlaceholders.join(', ')}',
                      style: AppText.caption.copyWith(color: colors.warning),
                    ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          PlaceholderChipBar(
            onInsert: (token) => _insertToken(_controller, token),
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: 'Save & use now',
            busy: _saving,
            onPressed: () => _save(alsoSaveTemplate: false),
          ),
          const SizedBox(height: 6),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(vertical: 10),
            onPressed: _saving ? null : () => _save(alsoSaveTemplate: true),
            child: Text(
              'Use & save to templates',
              style: AppText.subhead.copyWith(
                color: colors.secondaryLabel,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Create / Edit Saved Default Template Sheet
// =============================================================================

class _TemplateSheet extends StatefulWidget {
  const _TemplateSheet({required this.app, this.template});

  final AppController app;
  final MessageTemplate? template;

  @override
  State<_TemplateSheet> createState() => _TemplateSheetState();
}

class _TemplateSheetState extends State<_TemplateSheet> {
  late final TextEditingController _controller;
  MessageShape? _shape;
  bool _saving = false;

  bool get _isNew => widget.template == null;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.template?.body ?? '');
    _controller.addListener(_describe);
    _describe();
  }

  Future<void> _describe() async {
    final text = _controller.text;
    if (text.isEmpty) {
      if (mounted) setState(() => _shape = null);
      return;
    }
    try {
      final shape = await Native.describeMessage(
        text,
        substitute: text.contains('{'),
      );
      if (mounted) setState(() => _shape = shape);
    } catch (_) {}
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save({required bool setAsDefault}) async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      await showError(
        context,
        'Enter the template SMS message.',
        title: 'Empty message',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final updated = await Native.saveTemplate(
        id: widget.template?.id,
        body: text,
      );
      widget.app.adoptTemplates(updated);
      if (setAsDefault) {
        await widget.app.set('default_sms_message', text);
        await widget.app.set('default_sms_enabled', '1');
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        await showError(context, e);
      }
    }
  }

  Future<void> _delete() async {
    final id = widget.template?.id;
    if (id == null) return;
    setState(() => _saving = true);
    try {
      final updated = await Native.deleteTemplate(id);
      widget.app.adoptTemplates(updated);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        await showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shape = _shape;

    return FormSheet(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  _isNew ? 'New template' : 'Edit template',
                  style: AppText.headline.copyWith(color: colors.label),
                ),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Cancel',
                  style: AppText.subhead.copyWith(color: colors.secondaryLabel),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border, width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CupertinoTextField.borderless(
                  controller: _controller,
                  autofocus: true,
                  maxLines: 5,
                  minLines: 3,
                  placeholder: 'Write a message you can reuse anytime',
                  placeholderStyle: AppText.body.copyWith(
                    color: colors.tertiaryLabel,
                  ),
                  style: AppText.body.copyWith(color: colors.label),
                  padding: EdgeInsets.zero,
                ),
                if (shape != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    '${shape.chars}/${shape.perPart} · ${shape.parts} '
                    '${shape.parts == 1 ? 'SMS part' : 'SMS parts'}'
                    '${shape.unicode ? ' · unicode' : ''}',
                    style: AppText.caption.copyWith(
                      color: shape.parts > 1
                          ? colors.warning
                          : colors.secondaryLabel,
                    ),
                  ),
                  if (shape.preview != null &&
                      _controller.text.contains('{')) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Preview: ${shape.preview}',
                      style: AppText.caption.copyWith(
                        color: colors.secondaryLabel,
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          PlaceholderChipBar(
            onInsert: (token) => _insertToken(_controller, token),
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: 'Save & set as default',
            busy: _saving,
            onPressed: () => _save(setAsDefault: true),
          ),
          const SizedBox(height: 6),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(vertical: 10),
            onPressed: _saving ? null : () => _save(setAsDefault: false),
            child: Text(
              'Save template only',
              style: AppText.subhead.copyWith(
                color: colors.secondaryLabel,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (!_isNew)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(vertical: 8),
              onPressed: _saving ? null : _delete,
              child: Text(
                'Delete template',
                style: AppText.subhead.copyWith(
                  color: colors.danger,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// =============================================================================
// Fast Timed-SMS Schedule Sheet
// =============================================================================

class _TimeScheduleSheet extends StatefulWidget {
  const _TimeScheduleSheet({this.rule});

  final Rule? rule;

  @override
  State<_TimeScheduleSheet> createState() => _TimeScheduleSheetState();
}

class _TimeScheduleSheetState extends State<_TimeScheduleSheet> {
  late int _startMinute;
  late int _endMinute;
  late Set<int> _days;
  late final TextEditingController _messageController;
  MessageShape? _shape;
  bool _saving = false;

  bool get _isNew => widget.rule?.id == null;

  @override
  void initState() {
    super.initState();
    _startMinute = widget.rule?.timeStart ?? 9 * 60;
    _endMinute = widget.rule?.timeEnd ?? 17 * 60;
    _days = {...(widget.rule?.daysOfWeek ?? const <int>[])};
    _messageController = TextEditingController(
      text: widget.rule?.messages.isNotEmpty == true
          ? widget.rule!.messages.first
          : '',
    );
    _messageController.addListener(_describe);
    _describe();
  }

  Future<void> _describe() async {
    final text = _messageController.text;
    if (text.isEmpty) {
      if (mounted) setState(() => _shape = null);
      return;
    }
    try {
      final shape = await Native.describeMessage(
        text,
        substitute: text.contains('{'),
      );
      if (mounted) setState(() => _shape = shape);
    } catch (_) {}
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _pickExactTime({
    required String title,
    required int currentMinute,
    required ValueChanged<int> onPicked,
  }) async {
    final colors = AppColors.of(context);
    var chosen = currentMinute;
    final initial = DateTime(
      2026,
      1,
      1,
      currentMinute ~/ 60,
      currentMinute % 60,
    );

    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => Container(
        height: 270,
        decoration: BoxDecoration(
          color: colors.card,
          border: Border(top: BorderSide(color: colors.border, width: 0.8)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: AppText.headline.copyWith(color: colors.label),
                      ),
                    ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: Text(
                        'Done',
                        style: AppText.body.copyWith(
                          color: colors.tint,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: CupertinoDatePicker(
                  mode: CupertinoDatePickerMode.time,
                  use24hFormat: true,
                  initialDateTime: initial,
                  onDateTimeChanged: (dt) => chosen = dt.hour * 60 + dt.minute,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    onPicked(chosen);
  }

  Future<void> _save() async {
    if (_startMinute == _endMinute) {
      await showError(
        context,
        'Start time and end time must be different.',
        title: 'Invalid time range',
      );
      return;
    }
    final text = _messageController.text.trim();
    if (text.isEmpty) {
      await showError(
        context,
        'Enter the SMS message to send during this time.',
        title: 'Empty message',
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final base =
          widget.rule ??
          Rule(name: '', enabled: true, contactFilter: 'any', channel: 'sms');
      final label =
          '${When.minuteOfDay(_startMinute)}–${When.minuteOfDay(_endMinute)}';
      await Native.saveRule(
        base.copyWith(
          name: label,
          enabled: true,
          attemptMin: null,
          attemptMax: null,
          timeStart: _startMinute,
          timeEnd: _endMinute,
          daysOfWeek: _days.isEmpty ? null : (_days.toList()..sort()),
          channel: base.channel == 'whatsapp' || base.channel == 'both'
              ? base.channel
              : 'sms',
          messages: [text],
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        await showError(context, e, title: 'Could not save');
      }
    }
  }

  Future<void> _delete() async {
    final id = widget.rule?.id;
    if (id == null) return;
    setState(() => _saving = true);
    try {
      await Native.deleteRule(id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        await showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shape = _shape;
    final wrapsMidnight = _startMinute > _endMinute;
    const dayLabels = {1: 'M', 2: 'T', 3: 'W', 4: 'T', 5: 'F', 6: 'S', 7: 'S'};

    return FormSheet(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  _isNew ? 'Schedule SMS' : 'Edit schedule',
                  style: AppText.headline.copyWith(color: colors.label),
                ),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(
                  'Cancel',
                  style: AppText.subhead.copyWith(color: colors.secondaryLabel),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _timePill(
                  colors: colors,
                  label: 'FROM',
                  value: When.minuteOfDay(_startMinute),
                  onTap: () => _pickExactTime(
                    title: 'Start time',
                    currentMinute: _startMinute,
                    onPicked: (m) => setState(() => _startMinute = m),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Icon(
                  CupertinoIcons.arrow_right,
                  size: 16,
                  color: colors.secondaryLabel,
                ),
              ),
              Expanded(
                child: _timePill(
                  colors: colors,
                  label: 'TO',
                  value: When.minuteOfDay(_endMinute),
                  onTap: () => _pickExactTime(
                    title: 'End time',
                    currentMinute: _endMinute,
                    onPicked: (m) => setState(() => _endMinute = m),
                  ),
                ),
              ),
            ],
          ),
          if (wrapsMidnight)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 2),
              child: Text(
                'Runs overnight past midnight',
                style: AppText.caption.copyWith(color: colors.secondaryLabel),
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in dayLabels.entries)
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  minimumSize: const Size(34, 34),
                  color: _days.contains(entry.key) ? colors.tint : colors.fill,
                  borderRadius: BorderRadius.circular(8),
                  onPressed: () => setState(() {
                    if (_days.contains(entry.key)) {
                      _days.remove(entry.key);
                    } else {
                      _days.add(entry.key);
                    }
                  }),
                  child: Text(
                    entry.value,
                    style: AppText.caption.copyWith(
                      color: _days.contains(entry.key)
                          ? colors.onTint
                          : colors.secondaryLabel,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border, width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CupertinoTextField.borderless(
                  controller: _messageController,
                  autofocus: _isNew,
                  maxLines: 4,
                  minLines: 3,
                  placeholder: 'Custom SMS message for this time period',
                  placeholderStyle: AppText.body.copyWith(
                    color: colors.tertiaryLabel,
                  ),
                  style: AppText.body.copyWith(color: colors.label),
                  padding: EdgeInsets.zero,
                ),
                if (shape != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    '${shape.chars}/${shape.perPart} · ${shape.parts} '
                    '${shape.parts == 1 ? 'SMS part' : 'SMS parts'}'
                    '${shape.unicode ? ' · unicode' : ''}',
                    style: AppText.caption.copyWith(
                      color: shape.parts > 1
                          ? colors.warning
                          : colors.secondaryLabel,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          PlaceholderChipBar(
            onInsert: (token) => _insertToken(_messageController, token),
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: _isNew ? 'Save schedule' : 'Update schedule',
            busy: _saving,
            onPressed: _save,
          ),
          if (!_isNew) ...[
            const SizedBox(height: 8),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(vertical: 10),
              onPressed: _saving ? null : _delete,
              child: Text(
                'Delete schedule',
                style: AppText.subhead.copyWith(
                  color: colors.danger,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _timePill({
    required AppColors colors,
    required String label,
    required String value,
    required VoidCallback onTap,
  }) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: colors.border, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppText.sectionHeader.copyWith(color: colors.secondaryLabel),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: AppText.title.copyWith(
              color: colors.label,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    ),
  );
}
