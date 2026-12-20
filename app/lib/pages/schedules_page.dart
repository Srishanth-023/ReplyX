import 'package:flutter/cupertino.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'voicemail_page.dart';

/// Dedicated Schedules page: view, toggle, add, edit, and delete time-based reply schedules.
class SchedulesPage extends StatefulWidget {
  const SchedulesPage({super.key});

  @override
  State<SchedulesPage> createState() => _SchedulesPageState();
}

class _SchedulesPageState extends State<SchedulesPage> {
  String _channelLabel(String channel) => switch (channel) {
    'whatsapp' => 'WhatsApp',
    'both' => 'SMS + WhatsApp',
    _ => 'SMS',
  };

  Future<void> _toggleRule(AppController app, Rule rule, bool enabled) async {
    if (rule.id == null) return;
    try {
      final payload = await Native.toggleRuleWithConflicts(rule.id!, enabled);
      app.adoptRulesPayload(payload);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _openTimeSheet(AppController app, Rule? existing) async {
    final changed = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (_) => TimeScheduleSheet(
        rule: existing,
        defaultChannel: app.status?.defaultChannel ?? 'sms',
      ),
    );
    if (changed == true) await app.refreshRules();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final colors = AppColors.of(context);
    final now = DateTime.now();
    final timeRules = app.rules.where((r) => r.isTimeRule).toList();

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: const Text('Schedules'),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
          onPressed: () => _openTimeSheet(app, null),
          child: const Icon(CupertinoIcons.add),
        ),
      ),
      child: SafeArea(
        child: ListView(
          children: [
            InsetSection(
              margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              header: 'Time schedules',
              footer: (app.status?.autoCutOnSchedule ?? true)
                  ? 'Incoming calls ring for 6 seconds during an active schedule, then cut and send your reply.'
                  : 'Replies are sent for missed calls during enabled schedule windows.',
              children: [
                for (final rule in timeRules)
                  InsetTile(
                    title:
                        '${When.minuteOfDay(rule.timeStart!)}–${When.minuteOfDay(rule.timeEnd!)}',
                    subtitle: [
                      if (rule.isActiveAt(now)) 'Active',
                      if (rule.channel != 'sms') _channelLabel(rule.channel),
                      if (rule.daysOfWeek != null &&
                          rule.daysOfWeek!.isNotEmpty)
                        rule.daysLabel,
                      if (rule.messages.isNotEmpty) rule.messages.first,
                      if (!rule.voicemailEnabled)
                        'VM: Off'
                      else if (rule.voicemailFilePath?.isNotEmpty ?? false)
                        'VM: Voice recording'
                      else if (rule.voicemailText?.trim().isNotEmpty ?? false)
                        'VM: Custom text voice',
                    ].join(' · '),
                    trailing: Semantics(
                      label: rule.name,
                      child: BrandSwitch(
                        value: rule.enabled,
                        onChanged: (enabled) => _toggleRule(app, rule, enabled),
                      ),
                    ),
                    onTap: () => _openTimeSheet(app, rule),
                  ),
                InsetTile(
                  title: 'Add schedule',
                  leading: const GlyphBadge(icon: CupertinoIcons.add),
                  onTap: () => _openTimeSheet(app, null),
                ),
              ],
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

class TimeScheduleSheet extends StatefulWidget {
  const TimeScheduleSheet({super.key, this.rule, this.defaultChannel = 'sms'});

  final Rule? rule;
  final String defaultChannel;

  @override
  State<TimeScheduleSheet> createState() => _TimeScheduleSheetState();
}

class _TimeScheduleSheetState extends State<TimeScheduleSheet> {
  late int _startMinute;
  late int _endMinute;
  late Set<int> _days;
  late String _channel;
  late final TextEditingController _messageController;
  late final TextEditingController _vmTextController;
  late bool _vmEnabled;
  late String _vmMode;
  String? _vmFilePath;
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
    _channel = rawChannel == 'whatsapp' || rawChannel == 'both'
        ? rawChannel
        : 'sms';
    _messageController = TextEditingController(
      text: widget.rule?.messages.isNotEmpty == true
          ? widget.rule!.messages.first
          : '',
    );
    _vmEnabled = widget.rule?.voicemailEnabled ?? true;
    _vmMode = widget.rule?.voicemailGreetingMode ?? 'inherit';
    _vmFilePath = widget.rule?.voicemailFilePath;
    _vmTextController = TextEditingController(
      text: widget.rule?.voicemailText ?? '',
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
    _vmTextController.dispose();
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
          voicemailEnabled: _vmEnabled,
          voicemailGreetingMode: _vmMode,
          voicemailText: _vmTextController.text.trim().isEmpty
              ? null
              : _vmTextController.text.trim(),
          voicemailFilePath: _vmFilePath,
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
          const SizedBox(height: AppSpace.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Voicemail during this schedule',
                  style: AppText.subhead.copyWith(color: colors.label),
                ),
              ),
              BrandSwitch(
                value: _vmEnabled,
                onChanged: (v) => setState(() => _vmEnabled = v),
              ),
            ],
          ),
          if (_vmEnabled) ...[
            const SizedBox(height: 8),
            BrandSegmentedControl<String>(
              groupValue: _vmMode,
              onValueChanged: (v) {
                if (v != null) setState(() => _vmMode = v);
              },
              labels: const {
                'inherit': 'Auto',
                'tts': 'Text voice',
                'recording': 'Recording',
              },
            ),
            if (_vmMode != 'recording') ...[
              const SizedBox(height: 8),
              CupertinoTextField(
                controller: _vmTextController,
                placeholder: 'Spoken voicemail greeting (blank uses default)',
                maxLines: 2,
                minLines: 1,
                style: AppText.subhead.copyWith(color: colors.label),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  border: Border.all(color: colors.border, width: 0.8),
                ),
              ),
            ],
            const SizedBox(height: 8),
            VoiceGreetingRecorderControl(
              prefix: 'sched_${widget.rule?.id ?? 'new'}',
              filePath: _vmFilePath,
              ttsPreviewText: () {
                final custom = _vmTextController.text.trim();
                return custom.isNotEmpty
                    ? custom
                    : _messageController.text.trim();
              },
              onFileChanged: (newPath) => setState(() {
                _vmFilePath = newPath;
                if (newPath != null && newPath.isNotEmpty) {
                  _vmMode = 'recording';
                } else if (_vmMode == 'recording') {
                  _vmMode = 'inherit';
                }
              }),
            ),
          ],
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
