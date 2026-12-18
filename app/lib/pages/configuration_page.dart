import 'package:flutter/cupertino.dart';

import '../features/tutorial/tutorial_feature_sheet.dart';
import '../features/tutorial/tutorial_models.dart';
import '../features/tutorial/tutorial_target_registry.dart';
import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'rule_editor_page.dart';

/// Rule priority list with conflict warnings and a dry-run Rule Simulator.
class ConfigurationPage extends StatefulWidget {
  const ConfigurationPage({super.key});

  @override
  State<ConfigurationPage> createState() => _ConfigurationPageState();
}

class _ConfigurationPageState extends State<ConfigurationPage> {
  List<Rule>? _rules;
  List<String> _conflicts = const [];
  Object? _error;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      maybeShowContextualFeatureTip(
        context: context,
        featureKey: 'rules',
        title: 'Automation rules',
        summary:
            'Rules run from top to bottom and stop on the first match. Use specific caller or repeat rules above schedules.',
        highlights: const [
          'Combine known/unknown caller filters, call attempt ranges, and weekdays',
          'Test any hypothetical call safely using the built-in Rule Simulator',
        ],
      );
    });
  }

  Future<void> _load() async {
    try {
      final payload = await Native.rulesWithConflicts();
      if (!mounted) return;
      AppScope.of(context).adoptRulesPayload(payload);
      setState(() {
        _rules = payload.rules;
        _conflicts = payload.conflicts;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final rules = _rules;

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      child: GlassPageBackdrop(
        child: CustomScrollView(
          slivers: [
            CupertinoSliverNavigationBar(
              largeTitle: const Text('Rules'),
              backgroundColor: colors.background,
              border: Border(
                bottom: BorderSide(color: colors.glassSeparator, width: 0.6),
              ),
              trailing: rules == null || rules.length < 2
                  ? null
                  : CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => setState(() => _editing = !_editing),
                      child: Text(_editing ? 'Done' : 'Reorder'),
                    ),
            ),
            CupertinoSliverRefreshControl(onRefresh: _load),
            SliverToBoxAdapter(child: _body(context, colors, rules)),
            const SliverToBoxAdapter(child: SizedBox(height: 28)),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, AppColors colors, List<Rule>? rules) {
    if (_error != null) {
      return EmptyState(
        icon: CupertinoIcons.exclamationmark_triangle,
        title: 'Could not load rules',
        message: '$_error',
      );
    }
    if (rules == null) {
      return const Padding(
        padding: EdgeInsets.only(top: 60),
        child: Center(child: CupertinoActivityIndicator()),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_conflicts.isNotEmpty)
          InsetSection(
            header: 'Rule conflicts detected',
            children: [
              for (final warning in _conflicts)
                InsetTile(
                  dense: true,
                  title: warning,
                  maxTitleLines: 3,
                  leading: GlyphBadge(
                    icon: CupertinoIcons.exclamationmark_triangle_fill,
                    color: colors.warning,
                  ),
                ),
            ],
          ),
        if (rules.isEmpty)
          const EmptyState(
            icon: CupertinoIcons.slider_horizontal_3,
            title: 'No rules yet',
            message: 'Add one to decide what gets sent, and when.',
          )
        else
          TutorialTarget(
            id: TutorialTargetId.rulesListSection,
            child: InsetSection(
              footer:
                  'Rules are checked from the top down and the first match wins. '
                  'Put your most specific conditions above the general ones.',
              children: [
                for (var i = 0; i < rules.length; i++)
                  _ruleTile(context, colors, rules, i),
              ],
            ),
          ),
        InsetSection(
          children: [
            TutorialTarget(
              id: TutorialTargetId.rulesAddTile,
              child: InsetTile(
                title: 'Add rule',
                titleColor: colors.tint,
                leading: GlyphBadge(
                  icon: CupertinoIcons.add,
                  color: colors.tint,
                ),
                onTap: () => _openEditor(context, null),
              ),
            ),
            TutorialTarget(
              id: TutorialTargetId.rulesSimulatorTile,
              child: InsetTile(
                title: 'Test rules (Rule Simulator)',
                subtitle: 'Dry-run a missed call without sending any message',
                leading: GlyphBadge(
                  icon: CupertinoIcons.lab_flask,
                  color: colors.tint,
                ),
                showChevron: true,
                onTap: () => _openSimulator(context),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _ruleTile(
    BuildContext context,
    AppColors colors,
    List<Rule> rules,
    int index,
  ) {
    final rule = rules[index];
    final channelIcon = switch (rule.channel) {
      'whatsapp' => CupertinoIcons.chat_bubble_fill,
      'both' => CupertinoIcons.square_stack_3d_up_fill,
      _ => CupertinoIcons.text_bubble_fill,
    };

    final meta = <String>[
      if (rule.isPaused) 'Paused',
      if (rule.daysOfWeek != null && rule.daysOfWeek!.isNotEmpty)
        rule.daysLabel,
      if (rule.allowInQuietHours) 'Quiet override',
      if (rule.messages.isEmpty)
        'No message set'
      else
        '“${rule.messages.first}”${rule.messages.length > 1 ? ' +${rule.messages.length - 1} more' : ''}',
    ].join(' · ');

    if (_editing) {
      return InsetTile(
        title: rule.attemptLabel,
        subtitle: rule.name,
        leading: GlyphBadge(
          icon: channelIcon,
          color: rule.enabled ? colors.tint : colors.secondaryLabel,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: Size.zero,
              onPressed: index == 0
                  ? null
                  : () => _move(rules, index, index - 1),
              child: Icon(
                CupertinoIcons.chevron_up,
                size: 18,
                color: index == 0 ? colors.tertiaryLabel : colors.tint,
              ),
            ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: Size.zero,
              onPressed: index == rules.length - 1
                  ? null
                  : () => _move(rules, index, index + 1),
              child: Icon(
                CupertinoIcons.chevron_down,
                size: 18,
                color: index == rules.length - 1
                    ? colors.tertiaryLabel
                    : colors.tint,
              ),
            ),
          ],
        ),
      );
    }

    return InsetTile(
      title: rule.attemptLabel,
      subtitle: meta,
      leading: GlyphBadge(
        icon: channelIcon,
        color: rule.enabled && !rule.isPaused
            ? colors.tint
            : colors.secondaryLabel,
      ),
      value: rule.enabled ? (rule.isPaused ? 'Paused' : null) : 'Off',
      showChevron: true,
      onTap: () => _openEditor(context, rule),
    );
  }

  Future<void> _move(List<Rule> rules, int from, int to) async {
    final reordered = [...rules];
    final moved = reordered.removeAt(from);
    reordered.insert(to, moved);
    setState(() => _rules = reordered);

    try {
      final saved = await Native.reorderRulesWithConflicts(
        reordered.map((r) => r.id!).toList(),
      );
      if (mounted) {
        AppScope.of(context).adoptRulesPayload(saved);
        setState(() {
          _rules = saved.rules;
          _conflicts = saved.conflicts;
        });
      }
    } catch (e) {
      if (mounted) await showError(context, e);
      await _load();
    }
  }

  Future<void> _openEditor(BuildContext context, Rule? rule) async {
    final changed = await Navigator.of(context).push<bool>(
      CupertinoPageRoute<bool>(builder: (_) => RuleEditorPage(rule: rule)),
    );
    if (changed == true) await _load();
  }

  Future<void> _openSimulator(BuildContext context) async {
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (_) => const _RuleSimulatorSheet(),
    );
  }
}

class _RuleSimulatorSheet extends StatefulWidget {
  const _RuleSimulatorSheet();

  @override
  State<_RuleSimulatorSheet> createState() => _RuleSimulatorSheetState();
}

class _RuleSimulatorSheetState extends State<_RuleSimulatorSheet> {
  final TextEditingController _numberController = TextEditingController(
    text: '+12125550100',
  );
  int _attempt = 1;
  bool _known = false;
  DateTime _when = DateTime.now();
  SimulationResult? _result;
  bool _running = false;

  @override
  void dispose() {
    _numberController.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() => _running = true);
    try {
      final res = await Native.simulateRule(
        number: _numberController.text.trim(),
        attempt: _attempt,
        atMs: _when.millisecondsSinceEpoch,
        known: _known,
      );
      if (mounted) setState(() => _result = res);
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final res = _result;

    return FormSheet(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Rule Simulator',
                style: AppText.headline.copyWith(color: colors.label),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Close',
                  style: AppText.subhead.copyWith(color: colors.secondaryLabel),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(AppRadius.control),
              border: Border.all(color: colors.border, width: 0.8),
            ),
            child: CupertinoTextField.borderless(
              controller: _numberController,
              keyboardType: TextInputType.phone,
              placeholder: 'Caller phone number',
              style: AppText.body.copyWith(color: colors.label),
              padding: const EdgeInsets.symmetric(vertical: 10),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: BrandSegmentedControl<int>(
                  groupValue: _attempt,
                  onValueChanged: (v) {
                    if (v != null) setState(() => _attempt = v);
                  },
                  labels: const {1: '#1', 2: '#2', 3: '#3', 4: '#4'},
                ),
              ),
              const SizedBox(width: 8),
              BrandSegmentedControl<bool>(
                groupValue: _known,
                onValueChanged: (v) {
                  if (v != null) setState(() => _known = v);
                },
                labels: const {false: 'Unknown', true: 'Known'},
              ),
            ],
          ),
          const SizedBox(height: 10),
          InsetTile(
            title: 'Simulated time',
            value: When.stamp(_when.millisecondsSinceEpoch),
            showChevron: true,
            onTap: () async {
              var picked = _when;
              await showCupertinoModalPopup<void>(
                context: context,
                builder: (ctx) => Container(
                  height: 250,
                  color: colors.card,
                  child: SafeArea(
                    top: false,
                    child: Column(
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: CupertinoButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text('Done'),
                          ),
                        ),
                        Expanded(
                          child: CupertinoDatePicker(
                            initialDateTime: _when,
                            use24hFormat: true,
                            onDateTimeChanged: (dt) => picked = dt,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
              if (mounted) setState(() => _when = picked);
            },
          ),
          const SizedBox(height: 12),
          PrimaryButton(
            label: 'Run simulation',
            busy: _running,
            onPressed: _run,
          ),
          if (res != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(AppRadius.card),
                border: Border.all(color: colors.border, width: 0.8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Decision: ${res.decision.toUpperCase()}',
                    style: AppText.headline.copyWith(
                      color: res.decision == 'send'
                          ? colors.success
                          : colors.warning,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    res.reason,
                    style: AppText.subhead.copyWith(color: colors.label),
                  ),
                  for (final msg in res.renderedMessages) ...[
                    const SizedBox(height: 8),
                    Text(
                      '“${msg.body}” (${msg.chars} chars · ${msg.parts} ${msg.parts == 1 ? 'part' : 'parts'})',
                      style: AppText.footnote.copyWith(
                        color: colors.secondaryLabel,
                      ),
                    ),
                  ],
                  if (res.trace.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Evaluation trace:',
                      style: AppText.caption.copyWith(
                        color: colors.tertiaryLabel,
                      ),
                    ),
                    const SizedBox(height: 4),
                    for (final line in res.trace)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          '• $line',
                          style: AppText.caption.copyWith(
                            color: colors.secondaryLabel,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
