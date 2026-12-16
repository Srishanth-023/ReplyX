import 'package:flutter/cupertino.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'whatsapp_link_page.dart';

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
    final notice = _buildPriorityNotice(context, app, status, rules, colors);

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
                ?notice,
                if (status.health.pendingCallbacks > 0)
                  _pendingCallbacksBanner(
                    context,
                    status.health.pendingCallbacks,
                  ),
                _defaultReply(context, app, status),
                _schedules(context, app, timeRules, now),
                _templates(context, app, status),
                const SizedBox(height: AppSpace.lg),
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
      subtitle = 'Permissions needed';
    } else if (activeRule != null) {
      final start = When.minuteOfDay(activeRule.timeStart!);
      final end = When.minuteOfDay(activeRule.timeEnd!);
      final ch = activeRule.channel == 'sms'
          ? ''
          : ' · ${_channelLabel(activeRule.channel)}';
      subtitle = 'Schedule · $start–$end$ch';
    } else {
      final delay = status.delaySeconds;
      final base = delay == 0
          ? 'Replies immediately'
          : 'Waits ${When.duration(delay)} before replying';
      final ch = status.defaultChannel == 'sms'
          ? ''
          : ' · ${_channelLabel(status.defaultChannel)}';
      subtitle = '$base$ch';
    }

    return InsetSection(
      margin: const EdgeInsetsDirectional.fromSTEB(
        AppSpace.page,
        AppSpace.sm,
        AppSpace.page,
        0,
      ),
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
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.page,
            10,
            AppSpace.page,
            10,
          ),
          child: BrandSegmentedControl<String>(
            groupValue: status.defaultChannel,
            onValueChanged: (value) {
              if (value != null && value != status.defaultChannel) {
                _setReplyChannel(app, value);
              }
            },
            labels: const {
              'sms': 'SMS',
              'whatsapp': 'WhatsApp',
              'both': 'Both',
            },
          ),
        ),
        if (status.isTimedPaused)
          InsetTile(
            title: 'Resume now',
            titleColor: colors.tint,
            leading: GlyphBadge(
              icon: CupertinoIcons.play_fill,
              color: colors.tint,
            ),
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

  String _channelLabel(String channel) => switch (channel) {
    'whatsapp' => 'WhatsApp',
    'both' => 'SMS + WhatsApp',
    _ => 'SMS',
  };

  Widget? _buildPriorityNotice(
    BuildContext context,
    AppController app,
    AppStatus status,
    List<Rule> rules,
    AppColors colors,
  ) {
    final health = status.health;
    if (!health.permissionsGranted || !health.smsReady) {
      return InsetSection(
        children: [
          InsetTile(
            title: 'Permissions required',
            subtitle: 'Grant phone, call log, and SMS access in Settings',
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
    final usesWhatsApp =
        status.defaultChannel != 'sms' ||
        rules.any((r) => r.enabled && r.channel != 'sms');
    if (usesWhatsApp) {
      if (status.whatsappMode == 'bridge' && !status.bridgeLinked) {
        return InsetSection(
          children: [
            InsetTile(
              title: 'Link WhatsApp for background replies',
              subtitle:
                  'Pair your WhatsApp once so replies send silently even when locked',
              leading: GlyphBadge(
                icon: CupertinoIcons.link,
                color: colors.warning,
              ),
              showChevron: true,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(builder: (_) => const WhatsAppLinkPage()),
              ),
            ),
          ],
        );
      }
      if (status.whatsappMode == 'device') {
        if (!status.whatsappInstalled) {
          return InsetSection(
            children: [
              InsetTile(
                title: 'WhatsApp not installed',
                subtitle: 'Install WhatsApp on this phone or switch channel to SMS',
                leading: GlyphBadge(
                  icon: CupertinoIcons.chat_bubble,
                  color: colors.warning,
                ),
                showChevron: true,
                onTap: () => widget.onOpenTab(2),
              ),
            ],
          );
        }
        if (!status.accessibilityEnabled) {
          return InsetSection(
            children: [
              InsetTile(
                title: 'Finish WhatsApp setup',
                subtitle:
                    'Enable Accessibility (unlocked) or switch to Background link (works locked)',
                leading: GlyphBadge(
                  icon: CupertinoIcons.chat_bubble,
                  color: colors.warning,
                ),
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => const WhatsAppLinkPage(),
                  ),
                ),
              ),
            ],
          );
        }
      }
    }
    if (status.legacyCountryWarning) {
      return InsetSection(
        children: [
          InsetTile(
            title: 'Country code fixed to Turkey (+90)',
            subtitle: 'Tap to switch to SIM and network auto-detection',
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
    if (!health.batteryUnrestricted) {
      return InsetSection(
        children: [
          InsetTile(
            title: 'Battery restriction active',
            subtitle: 'Android may suspend background call watching',
            leading: GlyphBadge(
              icon: CupertinoIcons.bolt_slash,
              color: colors.warning,
            ),
            showChevron: true,
            onTap: () => widget.onOpenTab(2),
          ),
        ],
      );
    }
    return null;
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
          'Missed calls are still logged while paused. Replies resume automatically when the timer ends.',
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
              'Pause until tomorrow 8:00 AM',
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

  Widget _pendingCallbacksBanner(BuildContext context, int count) {
    final colors = AppColors.of(context);
    return InsetSection(
      children: [
        InsetTile(
          title: count == 1
              ? '1 missed caller to call back'
              : '$count missed callers to call back',
          subtitle: 'View and mark callbacks in Log',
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
      footer: (app.status?.autoCutOnSchedule ?? true)
          ? 'Incoming calls ring for 6 seconds during an active schedule, then cut and send your reply.'
          : null,
      children: [
        for (final rule in rules)
          InsetTile(
            title:
                '${When.minuteOfDay(rule.timeStart!)}–${When.minuteOfDay(rule.timeEnd!)}',
            subtitle: [
              if (rule.isActiveAt(now)) 'Active',
              if (rule.channel != 'sms') _channelLabel(rule.channel),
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

  Future<void> _setReplyChannel(AppController app, String channel) async {
    try {
      await app.set('default_channel', channel);
      await app.refreshRules();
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
      builder: (_) => _TimeScheduleSheet(
        rule: existing,
        defaultChannel: app.status?.defaultChannel ?? 'sms',
      ),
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
      footer: 'Sent when no schedule or custom rule matches.',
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
          title: message.isEmpty ? 'Write default message' : message,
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
          : 'Tap a template to set it as your default reply.',
      children: [
        for (final template in app.templates)
          InsetTile(
            title: template.body,
            leading: status.defaultSmsEnabled && template.body.trim() == message
                ? GlyphBadge(
                    icon: CupertinoIcons.check_mark,
                    color: colors.tint,
                  )
                : const SizedBox(width: 22),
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
      builder: (_) => _MessageEditorSheet(
        app: app,
        initialText: current,
        title: 'Default reply',
        placeholder: 'Write your default missed-call SMS',
        primaryLabel: 'Save & use',
        secondaryLabel: 'Save as template',
        mode: _EditorMode.defaultReply,
      ),
    );
  }

  Future<void> _openTemplateSheet(
    BuildContext context,
    AppController app,
    MessageTemplate? template,
  ) async {
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (_) => _MessageEditorSheet(
        app: app,
        initialText: template?.body ?? '',
        template: template,
        title: template == null ? 'New template' : 'Edit template',
        placeholder: 'Reusable SMS template',
        primaryLabel: 'Save & set default',
        secondaryLabel: 'Save template only',
        mode: _EditorMode.template,
      ),
    );
  }
}

enum _EditorMode { defaultReply, template }

class _MessageEditorSheet extends StatefulWidget {
  const _MessageEditorSheet({
    required this.app,
    required this.initialText,
    required this.title,
    required this.placeholder,
    required this.primaryLabel,
    required this.secondaryLabel,
    required this.mode,
    this.template,
  });

  final AppController app;
  final String initialText;
  final String title;
  final String placeholder;
  final String primaryLabel;
  final String secondaryLabel;
  final _EditorMode mode;
  final MessageTemplate? template;

  @override
  State<_MessageEditorSheet> createState() => _MessageEditorSheetState();
}

class _MessageEditorSheetState extends State<_MessageEditorSheet> {
  late final TextEditingController _controller;
  MessageShape? _shape;
  bool _saving = false;

  bool get _isNewTemplate =>
      widget.mode == _EditorMode.template && widget.template == null;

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

  Future<void> _submit({required bool secondary}) async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      await showError(
        context,
        'Enter an SMS message first.',
        title: 'Empty message',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      if (widget.mode == _EditorMode.defaultReply) {
        await widget.app.set('default_sms_message', text);
        await widget.app.set('default_sms_enabled', '1');
        if (secondary) {
          final exists = widget.app.templates.any((t) => t.body.trim() == text);
          if (!exists) {
            final updated = await Native.saveTemplate(body: text);
            widget.app.adoptTemplates(updated);
          }
        }
      } else {
        final updated = await Native.saveTemplate(
          id: widget.template?.id,
          body: text,
        );
        widget.app.adoptTemplates(updated);
        if (!secondary) {
          await widget.app.set('default_sms_message', text);
          await widget.app.set('default_sms_enabled', '1');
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

  Future<void> _deleteTemplate() async {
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

    return FormSheet(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 14, AppSpace.page, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  widget.title,
                  style: AppText.headline.copyWith(color: colors.label),
                ),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(48, 32),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Cancel',
                  style: AppText.subhead.copyWith(color: colors.secondaryLabel),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          MessageComposerField(
            controller: _controller,
            placeholder: widget.placeholder,
            shape: _shape,
            autofocus: true,
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: widget.primaryLabel,
            busy: _saving,
            onPressed: () => _submit(secondary: false),
          ),
          const SizedBox(height: 6),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(vertical: 10),
            onPressed: _saving ? null : () => _submit(secondary: true),
            child: Text(
              widget.secondaryLabel,
              style: AppText.subhead.copyWith(
                color: colors.secondaryLabel,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (widget.mode == _EditorMode.template && !_isNewTemplate)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(vertical: 8),
              onPressed: _saving ? null : _deleteTemplate,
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

class _TimeScheduleSheet extends StatefulWidget {
  const _TimeScheduleSheet({this.rule, this.defaultChannel = 'sms'});

  final Rule? rule;
  final String defaultChannel;

  @override
  State<_TimeScheduleSheet> createState() => _TimeScheduleSheetState();
}

class _TimeScheduleSheetState extends State<_TimeScheduleSheet> {
  late int _startMinute;
  late int _endMinute;
  late Set<int> _days;
  late String _channel;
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
    final rawChannel = widget.rule?.channel ?? widget.defaultChannel;
    _channel =
        rawChannel == 'whatsapp' || rawChannel == 'both' ? rawChannel : 'sms';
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
        'Enter the message for this schedule.',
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
          channel: _channel,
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
    final wrapsMidnight = _startMinute > _endMinute;
    const dayLabels = {1: 'M', 2: 'T', 3: 'W', 4: 'T', 5: 'F', 6: 'S', 7: 'S'};

    return FormSheet(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 14, AppSpace.page, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  _isNew ? 'Add schedule' : 'Edit schedule',
                  style: AppText.headline.copyWith(color: colors.label),
                ),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(48, 32),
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
                  onTap: () async {
                    final m = await showTimeWheelPicker(
                      context: context,
                      title: 'Start time',
                      currentMinute: _startMinute,
                    );
                    if (m != null && mounted) setState(() => _startMinute = m);
                  },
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
                  onTap: () async {
                    final m = await showTimeWheelPicker(
                      context: context,
                      title: 'End time',
                      currentMinute: _endMinute,
                    );
                    if (m != null && mounted) setState(() => _endMinute = m);
                  },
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
          const SizedBox(height: AppSpace.md),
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
                  borderRadius: BorderRadius.circular(AppRadius.chip),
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
          const SizedBox(height: AppSpace.md),
          BrandSegmentedControl<String>(
            groupValue: _channel,
            onValueChanged: (value) {
              if (value != null) setState(() => _channel = value);
            },
            labels: const {
              'sms': 'SMS',
              'whatsapp': 'WhatsApp',
              'both': 'Both',
            },
          ),
          const SizedBox(height: AppSpace.md),
          MessageComposerField(
            controller: _messageController,
            placeholder: _channel == 'sms'
                ? 'SMS message for this schedule'
                : 'Message for this schedule',
            shape: _shape,
            autofocus: _isNew,
            minLines: 3,
            maxLines: 4,
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: _isNew ? 'Save schedule' : 'Update schedule',
            busy: _saving,
            onPressed: _save,
          ),
          if (!_isNew) ...[
            const SizedBox(height: AppSpace.sm),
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
        borderRadius: BorderRadius.circular(AppRadius.control),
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
            style: AppText.numeric(AppText.title).copyWith(color: colors.label),
          ),
        ],
      ),
    ),
  );
}
