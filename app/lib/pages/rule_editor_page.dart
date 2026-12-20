import 'package:flutter/cupertino.dart';

import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'voicemail_page.dart';

enum _ConditionMode { any, exactly, onwards, range }

/// Builds one rule: condition, days of week, quiet-hour override, caller filter, channel,
/// delay override, temporary rule pause, and dynamic messages.
class RuleEditorPage extends StatefulWidget {
  const RuleEditorPage({super.key, this.rule});

  final Rule? rule;

  @override
  State<RuleEditorPage> createState() => _RuleEditorPageState();
}

class _RuleEditorPageState extends State<RuleEditorPage> {
  late Rule _rule;
  // Existing rules open expanded so nothing set is hidden.
  late bool _showMore = widget.rule != null;
  late final TextEditingController _nameController;
  late final TextEditingController _numbersController;
  late final TextEditingController _vmTextController;
  final List<TextEditingController> _messageControllers = [];
  final Map<int, MessageShape> _shapes = {};
  bool _saving = false;

  bool get _isNew => widget.rule?.id == null;

  @override
  void initState() {
    super.initState();
    _rule =
        widget.rule ??
        Rule(
          name: 'New rule',
          attemptMin: 1,
          attemptMax: 1,
          messages: const [''],
        );
    _nameController = TextEditingController(text: _rule.name);
    _numbersController = TextEditingController(
      text: _rule.specificNumbers.join(', '),
    );
    _vmTextController = TextEditingController(text: _rule.voicemailText ?? '');

    final messages = _rule.messages.isEmpty ? [''] : _rule.messages;
    for (final message in messages) {
      _addController(message);
    }
  }

  void _addController(String text) {
    final controller = TextEditingController(text: text);
    final index = _messageControllers.length;
    controller.addListener(() => _describe(index, controller.text));
    _messageControllers.add(controller);
    _describe(index, text);
  }

  Future<void> _describe(int index, String text) async {
    if (text.isEmpty) {
      if (mounted) setState(() => _shapes.remove(index));
      return;
    }
    try {
      final shape = await Native.describeMessage(
        text,
        substitute: text.contains('{'),
      );
      if (mounted) setState(() => _shapes[index] = shape);
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameController.dispose();
    _numbersController.dispose();
    _vmTextController.dispose();
    for (final controller in _messageControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      navigationBar: CupertinoNavigationBar(
        middle: Text(_isNew ? 'New rule' : 'Edit rule'),
        backgroundColor: colors.background.withValues(alpha: 0.78),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _saving ? null : _save,
          child: _saving
              ? const CupertinoActivityIndicator(radius: 9)
              : const Text(
                  'Save',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
        ),
      ),
      child: GlassPageBackdrop(
        child: SafeArea(
          child: ListView(
            children: [
              _nameSection(colors),
              _conditionSection(colors),
              _timeSection(colors),
              _channelSection(colors),
              _messagesSection(colors),
              InsetSection(
                children: [
                  InsetTile(
                    title: _showMore ? 'Hide more options' : 'More options',
                    subtitle: 'Caller, delay, quiet hours, voicemail',
                    leading: const GlyphBadge(
                      icon: CupertinoIcons.slider_horizontal_3,
                    ),
                    showChevron: true,
                    onTap: () => setState(() => _showMore = !_showMore),
                  ),
                ],
              ),
              if (_showMore) ...[
                _callerSection(colors),
                _delayAndQuietSection(colors),
                _voicemailSection(colors),
              ],
              if (!_isNew) _deleteSection(colors),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  Widget _nameSection(AppColors colors) => InsetSection(
    margin: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 0),
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: CupertinoTextField.borderless(
          controller: _nameController,
          placeholder: 'Rule name',
          padding: const EdgeInsets.symmetric(vertical: 12),
          style: AppText.body.copyWith(color: colors.label),
        ),
      ),
      InsetTile(
        title: 'Enabled',
        trailing: BrandSwitch(
          value: _rule.enabled,
          onChanged: (v) => setState(() => _rule = _rule.copyWith(enabled: v)),
        ),
      ),
      if (!_isNew)
        InsetTile(
          title: _rule.isPaused
              ? 'Temporarily paused until ${When.stamp(_rule.pausedUntil!)}'
              : 'Pause rule for 24 hours',
          trailing: BrandSwitch(
            value: _rule.isPaused,
            onChanged: (pause) => setState(() {
              _rule = _rule.copyWith(
                pausedUntil: pause
                    ? DateTime.now()
                          .add(const Duration(hours: 24))
                          .millisecondsSinceEpoch
                    : null,
              );
            }),
          ),
        ),
    ],
  );

  Widget _conditionSection(AppColors colors) {
    final mode = _conditionMode;
    return InsetSection(
      header: 'Applies to',
      footer: switch (mode) {
        _ConditionMode.any =>
          'Every missed call, regardless of how many times they tried.',
        _ConditionMode.exactly =>
          'Only the ${Rule(name: '', attemptMin: _rule.attemptMin).attemptLabel.toLowerCase()} '
              'from the same person.',
        _ConditionMode.onwards =>
          'The ${_ordinal(_rule.attemptMin ?? 1)} call and every one after it.',
        _ConditionMode.range =>
          'Calls ${_rule.attemptMin ?? 1} through ${_rule.attemptMax ?? 1}.',
      },
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: BrandSegmentedControl<_ConditionMode>(
            groupValue: mode,
            onValueChanged: _setConditionMode,
            labels: const {
              _ConditionMode.any: 'Any',
              _ConditionMode.exactly: 'Nth call',
              _ConditionMode.onwards: 'Nth+',
              _ConditionMode.range: 'Range',
            },
          ),
        ),
        if (mode != _ConditionMode.any)
          InsetTile(
            title: mode == _ConditionMode.range ? 'From call' : 'Call number',
            value: '#${_rule.attemptMin ?? 1}',
            showChevron: true,
            onTap: () => _pickNumber(
              title: mode == _ConditionMode.range ? 'From call' : 'Call number',
              current: _rule.attemptMin ?? 1,
              onPicked: (value) => setState(() {
                _rule = _rule.copyWith(
                  attemptMin: value,
                  attemptMax: mode == _ConditionMode.exactly
                      ? value
                      : mode == _ConditionMode.range
                      ? (_rule.attemptMax ?? value).clamp(value, 99)
                      : null,
                );
              }),
            ),
          ),
        if (mode == _ConditionMode.range)
          InsetTile(
            title: 'To call',
            value: '#${_rule.attemptMax ?? _rule.attemptMin ?? 1}',
            showChevron: true,
            onTap: () => _pickNumber(
              title: 'To call',
              current: _rule.attemptMax ?? _rule.attemptMin ?? 1,
              min: _rule.attemptMin ?? 1,
              onPicked: (value) =>
                  setState(() => _rule = _rule.copyWith(attemptMax: value)),
            ),
          ),
      ],
    );
  }

  _ConditionMode get _conditionMode {
    final min = _rule.attemptMin;
    final max = _rule.attemptMax;
    if (min == null && max == null) return _ConditionMode.any;
    if (min != null && max == null) return _ConditionMode.onwards;
    if (min != null && min == max) return _ConditionMode.exactly;
    return _ConditionMode.range;
  }

  void _setConditionMode(_ConditionMode? mode) {
    if (mode == null) return;
    final current = _rule.attemptMin ?? 1;
    setState(() {
      _rule = switch (mode) {
        _ConditionMode.any => _rule.copyWith(
          attemptMin: null,
          attemptMax: null,
        ),
        _ConditionMode.exactly => _rule.copyWith(
          attemptMin: current,
          attemptMax: current,
        ),
        _ConditionMode.onwards => _rule.copyWith(
          attemptMin: current,
          attemptMax: null,
        ),
        _ConditionMode.range => _rule.copyWith(
          attemptMin: current,
          attemptMax: current + 1,
        ),
      };
    });
  }

  Widget _timeSection(AppColors colors) {
    final active = _rule.timeStart != null && _rule.timeEnd != null;
    final selectedDays = {...(_rule.daysOfWeek ?? const <int>[])};
    const days = {
      1: 'Mon',
      2: 'Tue',
      3: 'Wed',
      4: 'Thu',
      5: 'Fri',
      6: 'Sat',
      7: 'Sun',
    };

    return InsetSection(
      header: 'Schedule',
      footer: active
          ? '${_rule.daysLabel} · ${When.minuteOfDay(_rule.timeStart!)}–${When.minuteOfDay(_rule.timeEnd!)}.'
          : 'Days selected: ${_rule.daysLabel}.',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in days.entries)
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: const Size(38, 32),
                  color: selectedDays.contains(entry.key)
                      ? colors.tint
                      : colors.fill,
                  borderRadius: BorderRadius.circular(8),
                  onPressed: () {
                    setState(() {
                      if (selectedDays.contains(entry.key)) {
                        selectedDays.remove(entry.key);
                      } else {
                        selectedDays.add(entry.key);
                      }
                      _rule = _rule.copyWith(
                        daysOfWeek: selectedDays.isEmpty
                            ? null
                            : (selectedDays.toList()..sort()),
                      );
                    });
                  },
                  child: Text(
                    entry.value,
                    style: AppText.caption.copyWith(
                      color: selectedDays.contains(entry.key)
                          ? colors.onTint
                          : colors.secondaryLabel,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ),
        InsetTile(
          title: 'Limit to certain hours',
          trailing: BrandSwitch(
            value: active,
            onChanged: (v) => setState(() {
              _rule = v
                  ? _rule.copyWith(timeStart: 540, timeEnd: 1080)
                  : _rule.copyWith(timeStart: null, timeEnd: null);
            }),
          ),
        ),
        if (active) ...[
          InsetTile(
            title: 'From',
            value: When.minuteOfDay(_rule.timeStart!),
            showChevron: true,
            onTap: () async {
              final m = await showTimeWheelPicker(
                context: context,
                title: 'Start time',
                currentMinute: _rule.timeStart!,
              );
              if (m != null && mounted) {
                setState(() => _rule = _rule.copyWith(timeStart: m));
              }
            },
          ),
          InsetTile(
            title: 'To',
            value: When.minuteOfDay(_rule.timeEnd!),
            showChevron: true,
            onTap: () async {
              final m = await showTimeWheelPicker(
                context: context,
                title: 'End time',
                currentMinute: _rule.timeEnd!,
              );
              if (m != null && mounted) {
                setState(() => _rule = _rule.copyWith(timeEnd: m));
              }
            },
          ),
        ],
      ],
    );
  }

  Widget _callerSection(AppColors colors) => InsetSection(
    header: 'Caller',
    footer:
        'Leave specific numbers blank to match all callers in the selected group.',
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: BrandSegmentedControl<String>(
          groupValue: _rule.contactFilter,
          onValueChanged: (v) =>
              setState(() => _rule = _rule.copyWith(contactFilter: v ?? 'any')),
          labels: const {
            'any': 'Anyone',
            'known': 'In contacts',
            'unknown': 'Unknown',
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: CupertinoTextField.borderless(
          controller: _numbersController,
          placeholder: 'Specific numbers (optional, comma-separated)',
          keyboardType: TextInputType.phone,
          padding: const EdgeInsets.symmetric(vertical: 12),
          style: AppText.subhead.copyWith(color: colors.label),
          placeholderStyle: AppText.subhead.copyWith(
            color: colors.tertiaryLabel,
          ),
        ),
      ),
    ],
  );

  Widget _delayAndQuietSection(AppColors colors) {
    final delay = _rule.delaySeconds;
    final delayLabel = delay == null
        ? 'Use global setting'
        : When.duration(delay);
    return InsetSection(
      header: 'Behavior',
      children: [
        InsetTile(
          title: 'Wait before replying',
          value: delayLabel,
          showChevron: true,
          onTap: () async {
            const options = [-1, 0, 30, 60, 120, 300];
            const labels = [
              'Use global setting',
              'Immediate',
              '30 seconds',
              '1 minute',
              '2 minutes',
              '5 minutes',
            ];
            final picked = await showOptionPicker<int>(
              context: context,
              title: 'Rule delay',
              options: options,
              labels: labels,
              current: delay ?? -1,
            );
            if (picked != null && mounted) {
              setState(
                () => _rule = _rule.copyWith(
                  delaySeconds: picked < 0 ? null : picked,
                ),
              );
            }
          },
        ),
        InsetTile(
          title: 'Allow during quiet hours',
          subtitle: 'Override silent overnight window for urgent rules',
          trailing: BrandSwitch(
            value: _rule.allowInQuietHours,
            onChanged: (v) =>
                setState(() => _rule = _rule.copyWith(allowInQuietHours: v)),
          ),
        ),
      ],
    );
  }

  Widget _channelSection(AppColors colors) => InsetSection(
    header: 'Send via',
    footer: switch (_rule.channel) {
      'whatsapp' =>
        'WhatsApp only. If it cannot be delivered you get a notification.',
      'both' =>
        'Sends the same message twice — once as a text, once on WhatsApp.',
      _ =>
        'A normal text message. Works with the phone locked and no internet.',
    },
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: BrandSegmentedControl<String>(
          groupValue: _rule.channel,
          onValueChanged: (v) =>
              setState(() => _rule = _rule.copyWith(channel: v ?? 'sms')),
          labels: const {'sms': 'SMS', 'whatsapp': 'WhatsApp', 'both': 'Both'},
        ),
      ),
    ],
  );

  Widget _messagesSection(AppColors colors) => InsetSection(
    header: _messageControllers.length > 1
        ? 'Messages (sent in order)'
        : 'Message',
    footer: _messageControllers.length > 1
        ? 'Messages are sent three seconds apart.'
        : null,
    children: [
      for (var i = 0; i < _messageControllers.length; i++)
        _messageRow(colors, i),
      InsetTile(
        title: 'Add another message',
        titleColor: colors.tint,
        leading: GlyphBadge(
          icon: CupertinoIcons.add,
          color: colors.tint,
          size: 24,
        ),
        onTap: () => setState(() => _addController('')),
      ),
    ],
  );

  Widget _messageRow(AppColors colors, int index) {
    final controller = _messageControllers[index];
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 12, AppSpace.page, 12),
      child: MessageComposerField(
        controller: controller,
        placeholder: 'SMS message for this rule',
        shape: _shapes[index],
        minLines: 2,
        maxLines: null,
        trailing: _messageControllers.length > 1
            ? CupertinoButton(
                padding: const EdgeInsetsDirectional.only(start: 8),
                minimumSize: Size.zero,
                onPressed: () => setState(() {
                  _messageControllers.removeAt(index).dispose();
                  _shapes.clear();
                  for (var i = 0; i < _messageControllers.length; i++) {
                    _describe(i, _messageControllers[i].text);
                  }
                }),
                child: Icon(
                  CupertinoIcons.minus_circle_fill,
                  size: 19,
                  color: colors.danger,
                  semanticLabel: 'Remove message',
                ),
              )
            : null,
      ),
    );
  }

  Widget _voicemailSection(AppColors colors) => InsetSection(
    header: 'Voicemail (optional)',
    footer:
        'Overrides your default voicemail greeting when this rule or schedule matches (Favorites and active Modes still take priority).',
    children: [
      InsetTile(
        title: 'Allow voicemail for this rule',
        trailing: BrandSwitch(
          value: _rule.voicemailEnabled,
          onChanged: (v) =>
              setState(() => _rule = _rule.copyWith(voicemailEnabled: v)),
        ),
      ),
      if (_rule.voicemailEnabled) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: BrandSegmentedControl<String>(
            groupValue: _rule.voicemailGreetingMode,
            onValueChanged: (v) {
              if (v != null) {
                setState(() => _rule = _rule.copyWith(voicemailGreetingMode: v));
              }
            },
            labels: const {
              'inherit': 'Auto',
              'tts': 'Text voice',
              'recording': 'Recording',
            },
          ),
        ),
        if (_rule.voicemailGreetingMode != 'recording')
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: CupertinoTextField(
              controller: _vmTextController,
              placeholder: 'Spoken voicemail greeting (blank uses default)',
              maxLines: 2,
              minLines: 1,
              style: AppText.subhead.copyWith(color: colors.label),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(AppRadius.control),
                border: Border.all(color: colors.border, width: 0.8),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
          child: VoiceGreetingRecorderControl(
            prefix: 'rule_${_rule.id ?? 'new'}',
            filePath: _rule.voicemailFilePath,
            ttsPreviewText: () {
              final custom = _vmTextController.text.trim();
              if (custom.isNotEmpty) return custom;
              return _messageControllers.isNotEmpty
                  ? _messageControllers.first.text.trim()
                  : '';
            },
            onFileChanged: (newPath) => setState(() {
              _rule = _rule.copyWith(
                voicemailFilePath: newPath,
                voicemailGreetingMode: (newPath != null && newPath.isNotEmpty)
                    ? 'recording'
                    : (_rule.voicemailGreetingMode == 'recording'
                          ? 'inherit'
                          : _rule.voicemailGreetingMode),
              );
            }),
          ),
        ),
      ],
    ],
  );

  Widget _deleteSection(AppColors colors) => InsetSection(
    children: [
      InsetTile(
        title: 'Delete rule',
        titleColor: colors.danger,
        onTap: _confirmDelete,
      ),
    ],
  );

  Future<void> _pickNumber({
    required String title,
    required int current,
    int min = 1,
    required void Function(int) onPicked,
  }) async {
    final values = List.generate(20, (i) => min + i);
    final picked = await showOptionPicker<int>(
      context: context,
      title: title,
      options: values,
      labels: values.map((v) => 'Call #$v').toList(),
      current: current.clamp(min, min + 19),
    );
    if (picked != null && mounted) onPicked(picked);
  }

  Future<void> _save() async {
    if (_rule.timeStart != null &&
        _rule.timeEnd != null &&
        _rule.timeStart == _rule.timeEnd) {
      await showError(
        context,
        'Start time and end time must be different.',
        title: 'Invalid time range',
      );
      return;
    }

    final messages = _messageControllers
        .map((c) => c.text.trim())
        .where((t) => t.isNotEmpty)
        .toList();

    if (messages.isEmpty) {
      await showError(
        context,
        'A rule needs at least one message to send.',
        title: 'Nothing to send',
      );
      return;
    }

    final specificNumbers = _numbersController.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    setState(() => _saving = true);
    try {
      await Native.saveRule(
        _rule.copyWith(
          name: _nameController.text.trim().isEmpty
              ? _rule.attemptLabel
              : _nameController.text.trim(),
          specificNumbers: specificNumbers,
          messages: messages,
          voicemailText: _vmTextController.text.trim().isEmpty
              ? null
              : _vmTextController.text.trim(),
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) await showError(context, e, title: 'Could not save');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: 'Delete this rule?',
      actionsBuilder: (dialogContext) => [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Delete'),
        ),
      ],
    );
    if (confirmed != true) return;

    try {
      await Native.deleteRule(_rule.id!);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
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
