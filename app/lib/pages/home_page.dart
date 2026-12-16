import 'package:flutter/cupertino.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';

/// ReplyX Home: 1-tap master toggle, timed SMS schedules, default SMS, and today's activity.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.onOpenTab});

  final void Function(int index) onOpenTab;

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
      return const CupertinoPageScaffold(child: Center(child: CupertinoActivityIndicator()));
    }

    final now = DateTime.now();
    final rules = app.rules;
    final timeRules = rules.where((r) => r.isTimeRule).toList();
    final activeTimeRule = timeRules.cast<Rule?>().firstWhere(
          (r) => r!.isActiveAt(now),
          orElse: () => null,
        );
    final customUntimedCount = rules.where((r) => !r.isTimeRule && r.enabled).length;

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
                _masterCard(context, status, activeTimeRule),
                if (!status.health.looksHealthy) _healthWarning(context, status),
                _timedSmsSection(context, app, colors, timeRules, now),
                _defaultSmsSection(context, app, status, colors, activeTimeRule, customUntimedCount),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---- master status -----------------------------------------------------------------

  Widget _masterCard(BuildContext context, AppStatus status, Rule? activeTimeRule) {
    final colors = AppColors.of(context);
    final on = status.masterEnabled;

    final subtitle = !on
        ? 'Turn on to auto-reply to missed calls'
        : activeTimeRule != null
            ? 'Active schedule (${When.minuteOfDay(activeTimeRule.timeStart!)}–${When.minuteOfDay(activeTimeRule.timeEnd!)}) · ${When.duration(status.delaySeconds)}'
            : status.delaySeconds <= 0
                ? 'Sending SMS immediately on missed call'
                : 'Sending SMS ${When.duration(status.delaySeconds)} after a missed call';

    return InsetSection(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      children: [
        InsetTile(
          title: on ? 'Auto-reply active' : 'Paused',
          subtitle: subtitle,
          leading: StatusDot(
            color: on ? colors.success : colors.tertiaryLabel,
            pulsing: on,
            size: 10,
          ),
          trailing: _togglingMaster
              ? const CupertinoActivityIndicator(radius: 9)
              : BrandSwitch(
                  value: on,
                  onChanged: (value) => _toggleMaster(context, value),
                ),
        ),
      ],
    );
  }

  Future<void> _toggleMaster(BuildContext context, bool value) async {
    setState(() => _togglingMaster = true);
    try {
      await AppScope.of(context).set('master_enabled', value ? '1' : '0');
    } catch (e) {
      if (context.mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _togglingMaster = false);
    }
  }

  // ---- health warning ----------------------------------------------------------------

  Widget _healthWarning(BuildContext context, AppStatus status) {
    final colors = AppColors.of(context);
    return InsetSection(
      header: 'Attention',
      children: [
        InsetTile(
          title: 'Background service blocked (${status.health.startRefusals}×)',
          subtitle: 'Tap to review battery & autostart settings',
          leading: GlyphBadge(icon: CupertinoIcons.exclamationmark, color: colors.warning),
          showChevron: true,
          onTap: () => widget.onOpenTab(2),
        ),
      ],
    );
  }

  // ---- timed SMS schedules -----------------------------------------------------------

  Widget _timedSmsSection(
    BuildContext context,
    AppController app,
    AppColors colors,
    List<Rule> timeRules,
    DateTime now,
  ) {
    return InsetSection(
      header: 'Timed SMS',
      headerTrailing: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openTimeSheet(context, app, null),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.add, size: 15, color: colors.tint),
              const SizedBox(width: 4),
              Text(
                'Schedule',
                style: AppText.footnote.copyWith(
                  color: colors.tint,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
      footer: timeRules.isEmpty
          ? 'Send a different SMS during specific hours (e.g. work, meetings, or sleep).'
          : 'During a scheduled time window, its SMS overrides the default message.',
      children: [
        if (timeRules.isEmpty)
          InsetTile(
            title: 'Add a time-period SMS',
            subtitle: 'Set start time, end time, and custom message',
            leading: const GlyphBadge(icon: CupertinoIcons.clock),
            showChevron: true,
            onTap: () => _openTimeSheet(context, app, null),
          )
        else
          for (final rule in timeRules) _timeRuleTile(context, app, colors, rule, now),
      ],
    );
  }

  Widget _timeRuleTile(
    BuildContext context,
    AppController app,
    AppColors colors,
    Rule rule,
    DateTime now,
  ) {
    final activeNow = rule.isActiveAt(now);
    final window = '${When.minuteOfDay(rule.timeStart!)} – ${When.minuteOfDay(rule.timeEnd!)}';
    final msg = rule.messages.isEmpty ? 'No message' : rule.messages.first;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openTimeSheet(context, app, rule),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        window,
                        style: AppText.headline.copyWith(
                          color: rule.enabled ? colors.label : colors.secondaryLabel,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (activeNow) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: colors.tint,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            'NOW',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                              color: colors.onTint,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    msg,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.footnote.copyWith(
                      color: rule.enabled ? colors.secondaryLabel : colors.tertiaryLabel,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            BrandSwitch(
              value: rule.enabled,
              onChanged: (v) => _toggleRule(app, rule, v),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleRule(AppController app, Rule rule, bool enabled) async {
    if (rule.id == null) return;
    try {
      final updated = await Native.toggleRule(rule.id!, enabled);
      app.adoptRules(updated);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _openTimeSheet(BuildContext context, AppController app, Rule? existing) async {
    final changed = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (_) => _TimeScheduleSheet(rule: existing),
    );
    if (changed == true) await app.refreshRules();
  }

  // ---- default SMS & 1-click templates ----------------------------------------------

  Widget _defaultSmsSection(
    BuildContext context,
    AppController app,
    AppStatus status,
    AppColors colors,
    Rule? activeTimeRule,
    int customUntimedCount,
  ) {
    final msg = status.defaultSmsMessage.trim();
    final enabled = status.defaultSmsEnabled;
    final templates = app.templates;
    final usingDefaultNow = enabled && activeTimeRule == null && customUntimedCount == 0;

    final footer = !enabled
        ? 'Default SMS is off — only scheduled or custom rules will reply.'
        : customUntimedCount > 0
            ? 'Used when no scheduled or custom rule ($customUntimedCount in Settings) matches.'
            : activeTimeRule != null
                ? 'Paused while ${When.minuteOfDay(activeTimeRule.timeStart!)}–${When.minuteOfDay(activeTimeRule.timeEnd!)} schedule is active.'
                : 'Tap any saved template below to set it in one click, or tap the message to customize.';

    return InsetSection(
      header: 'Default SMS',
      headerTrailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (usingDefaultNow) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: colors.fill,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: colors.border, width: 0.8),
              ),
              child: Text(
                'ACTIVE',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                  color: colors.secondaryLabel,
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openTemplateSheet(context, app, null),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.add, size: 15, color: colors.tint),
                  const SizedBox(width: 4),
                  Text(
                    'Template',
                    style: AppText.footnote.copyWith(
                      color: colors.tint,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      footer: footer,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openDefaultSheet(context, app, msg),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        msg.isEmpty ? 'Tap to write a custom default SMS' : msg,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body.copyWith(
                          fontWeight: FontWeight.w500,
                          color: !enabled
                              ? colors.tertiaryLabel
                              : msg.isEmpty
                                  ? colors.secondaryLabel
                                  : colors.label,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'Tap to customize',
                        style: AppText.caption.copyWith(color: colors.secondaryLabel),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                BrandSwitch(
                  value: enabled,
                  onChanged: (v) => app.set('default_sms_enabled', v ? '1' : '0'),
                ),
              ],
            ),
          ),
        ),
        for (final template in templates)
          _templateRow(context, app, colors, template, enabled && template.body.trim() == msg),
      ],
    );
  }

  Widget _templateRow(
    BuildContext context,
    AppController app,
    AppColors colors,
    MessageTemplate template,
    bool isSelected,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _applyTemplate(app, template),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 10, 11),
        child: Row(
          children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? colors.tint : colors.tertiaryLabel,
                  width: isSelected ? 1.8 : 1.3,
                ),
              ),
              alignment: Alignment.center,
              child: isSelected
                  ? Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: colors.tint,
                        shape: BoxShape.circle,
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                template.body,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.subhead.copyWith(
                  color: isSelected ? colors.label : colors.secondaryLabel,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              onPressed: () => _openTemplateSheet(context, app, template),
              child: Icon(CupertinoIcons.pencil, size: 17, color: colors.tertiaryLabel),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _applyTemplate(AppController app, MessageTemplate template) async {
    try {
      await app.set('default_sms_message', template.body);
      if (!(app.status?.defaultSmsEnabled ?? true)) {
        await app.set('default_sms_enabled', '1');
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _openDefaultSheet(BuildContext context, AppController app, String current) async {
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
      final shape = await Native.describeMessage(text);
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
      await showError(context, 'Enter a message to send via SMS.', title: 'Empty message');
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.app.set('default_sms_message', text);
      await widget.app.set('default_sms_enabled', '1');
      if (alsoSaveTemplate) {
        final alreadyExists = widget.app.templates.any((t) => t.body.trim() == text);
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

    return Container(
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        border: Border(top: BorderSide(color: colors.border, width: 0.8)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Default SMS', style: AppText.headline.copyWith(color: colors.label)),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text('Cancel',
                        style: AppText.subhead.copyWith(color: colors.secondaryLabel)),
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
                      placeholderStyle: AppText.body.copyWith(color: colors.tertiaryLabel),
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
                          color: shape.parts > 1 ? colors.warning : colors.secondaryLabel,
                        ),
                      ),
                    ],
                  ],
                ),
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
        ),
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
      final shape = await Native.describeMessage(text);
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
      await showError(context, 'Enter the template SMS message.', title: 'Empty message');
      return;
    }
    setState(() => _saving = true);
    try {
      final updated = await Native.saveTemplate(id: widget.template?.id, body: text);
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

    return Container(
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        border: Border(top: BorderSide(color: colors.border, width: 0.8)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _isNew ? 'New default template' : 'Edit template',
                    style: AppText.headline.copyWith(color: colors.label),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text('Cancel',
                        style: AppText.subhead.copyWith(color: colors.secondaryLabel)),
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
                      placeholderStyle: AppText.body.copyWith(color: colors.tertiaryLabel),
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
                          color: shape.parts > 1 ? colors.warning : colors.secondaryLabel,
                        ),
                      ),
                    ],
                  ],
                ),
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
        ),
      ),
    );
  }
}

// =============================================================================
// Fast Timed-SMS Schedule Sheet (From -> To + SMS Message)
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
  late final TextEditingController _messageController;
  MessageShape? _shape;
  bool _saving = false;

  bool get _isNew => widget.rule?.id == null;

  @override
  void initState() {
    super.initState();
    _startMinute = widget.rule?.timeStart ?? 9 * 60;
    _endMinute = widget.rule?.timeEnd ?? 17 * 60;
    _messageController = TextEditingController(
      text: widget.rule?.messages.isNotEmpty == true ? widget.rule!.messages.first : '',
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
      final shape = await Native.describeMessage(text);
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
    final initial = DateTime(2026, 1, 1, currentMinute ~/ 60, currentMinute % 60);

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
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(title, style: AppText.headline.copyWith(color: colors.label)),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: Text('Done',
                          style: AppText.body.copyWith(
                            color: colors.tint,
                            fontWeight: FontWeight.w600,
                          )),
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
      await showError(context, 'Enter the SMS message to send during this time.', title: 'Empty message');
      return;
    }

    setState(() => _saving = true);
    try {
      final base = widget.rule ??
          Rule(
            name: '',
            enabled: true,
            contactFilter: 'any',
            channel: 'sms',
          );
      final label = '${When.minuteOfDay(_startMinute)}–${When.minuteOfDay(_endMinute)}';
      await Native.saveRule(
        base.copyWith(
          name: label,
          enabled: true,
          attemptMin: null,
          attemptMax: null,
          timeStart: _startMinute,
          timeEnd: _endMinute,
          channel: base.channel == 'whatsapp' || base.channel == 'both' ? base.channel : 'sms',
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

    return Container(
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        border: Border(top: BorderSide(color: colors.border, width: 0.8)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _isNew ? 'Schedule SMS' : 'Edit schedule',
                    style: AppText.headline.copyWith(color: colors.label),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text('Cancel',
                        style: AppText.subhead.copyWith(color: colors.secondaryLabel)),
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
                    child: Icon(CupertinoIcons.arrow_right, size: 16, color: colors.secondaryLabel),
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
                      placeholderStyle: AppText.body.copyWith(color: colors.tertiaryLabel),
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
                          color: shape.parts > 1 ? colors.warning : colors.secondaryLabel,
                        ),
                      ),
                    ],
                  ],
                ),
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
        ),
      ),
    );
  }

  Widget _timePill({
    required AppColors colors,
    required String label,
    required String value,
    required VoidCallback onTap,
  }) =>
      GestureDetector(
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
              Text(label, style: AppText.sectionHeader.copyWith(color: colors.secondaryLabel)),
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
