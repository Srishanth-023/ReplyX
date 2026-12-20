import 'package:flutter/cupertino.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'configuration_page.dart';
import 'favorites_page.dart';
import 'guide_page.dart';
import 'modes_page.dart';
import 'numbers_page.dart';
import 'schedules_page.dart';
import 'templates_page.dart';
import 'voicemail_page.dart';
import 'whatsapp_link_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.onOpenTab, required this.onOpenLog});

  final void Function(int index) onOpenTab;
  final VoidCallback onOpenLog;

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
      child: GlassPageBackdrop(
        child: CustomScrollView(
          slivers: [
            CupertinoSliverNavigationBar(
              largeTitle: const Text('ReplyX'),
              backgroundColor: colors.background.withValues(alpha: 0.78),
              border: Border(
                bottom: BorderSide(color: colors.glassSeparator, width: 0.6),
              ),
              trailing: CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(32, 32),
                onPressed: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(builder: (_) => const GuidePage()),
                ),
                child: Icon(
                  CupertinoIcons.question_circle,
                  color: colors.tint,
                ),
              ),
            ),
            CupertinoSliverRefreshControl(onRefresh: app.refresh),
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ?notice,
                  _overview(
                    context,
                    app,
                    status,
                    activeTimeRule,
                    now,
                    hasNoticeAbove: notice != null,
                  ),
                  if (status.health.pendingCallbacks > 0)
                    _pendingCallbacksBanner(
                      context,
                      status.health.pendingCallbacks,
                    ),
                  _defaultReply(context, app, status),
                  _schedulesSummary(context, app, timeRules, activeTimeRule),
                  _templatesAndPeople(context, app, status),
                  _quickAccess(context, status, rules),
                  SizedBox(height: MediaQuery.paddingOf(context).bottom + 24),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _overview(
    BuildContext context,
    AppController app,
    AppStatus status,
    Rule? activeRule,
    DateTime now, {
    required bool hasNoticeAbove,
  }) {
    final colors = AppColors.of(context);
    final effectiveOn = !status.isEffectivelyPaused;
    final String subtitle;

    if (!status.masterEnabled) {
      subtitle = 'Off';
    } else if (status.isTimedPaused) {
      subtitle = 'Paused until ${When.time(status.pauseUntil)}';
    } else if (!status.health.permissionsGranted || !status.health.smsReady) {
      subtitle = 'Permissions needed';
    } else if (status.activeModeName != null) {
      final ch = status.defaultChannel == 'sms'
          ? ''
          : ' · ${_channelLabel(status.defaultChannel)}';
      subtitle = 'Mode · ${status.activeModeName}$ch';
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

    final today = status.today;
    final activitySummary = today.missed == 0 && today.sent == 0
        ? 'No missed calls recorded today'
        : '${today.missed} missed · ${today.sent} sent'
              '${today.failed > 0 ? ' · ${today.failed} failed' : ''}';

    return InsetSection(
      header: 'Overview',
      margin: EdgeInsetsDirectional.fromSTEB(
        AppSpace.page,
        hasNoticeAbove ? AppSpace.section : AppSpace.sm,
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
        InsetTile(
          title: "Today's activity",
          subtitle: activitySummary,
          leading: const GlyphBadge(icon: CupertinoIcons.chart_bar),
          showChevron: true,
          onTap: widget.onOpenLog,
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
    const margin = EdgeInsetsDirectional.fromSTEB(
      AppSpace.page,
      AppSpace.sm,
      AppSpace.page,
      0,
    );

    if (!health.permissionsGranted || !health.smsReady) {
      return InsetSection(
        header: 'Attention required',
        margin: margin,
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
      if (status.whatsappMode == 'local' && !status.localWaLinked) {
        return InsetSection(
          header: 'Attention required',
          margin: margin,
          children: [
            InsetTile(
              title: 'Link WhatsApp for background replies',
              subtitle:
                  'Pair once via Linked devices — sends silently on this phone even when locked',
              leading: GlyphBadge(
                icon: CupertinoIcons.link,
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
      if (status.whatsappMode == 'bridge' && !status.bridgeLinked) {
        return InsetSection(
          header: 'Attention required',
          margin: margin,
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
                CupertinoPageRoute<void>(
                  builder: (_) => const WhatsAppLinkPage(),
                ),
              ),
            ),
          ],
        );
      }
      if (status.whatsappMode == 'device') {
        if (!status.whatsappInstalled) {
          return InsetSection(
            header: 'Attention required',
            margin: margin,
            children: [
              InsetTile(
                title: 'WhatsApp not installed',
                subtitle:
                    'Install WhatsApp on this phone or switch channel to SMS',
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
            header: 'Attention required',
            margin: margin,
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
        header: 'Attention required',
        margin: margin,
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
        header: 'Attention required',
        margin: margin,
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
      header: 'Follow-up',
      children: [
        InsetTile(
          title: count == 1
              ? '1 missed caller to call back'
              : '$count missed callers to call back',
          subtitle: 'Open recent calls in Log',
          leading: GlyphBadge(
            icon: CupertinoIcons.phone_arrow_up_right,
            color: colors.tint,
          ),
          showChevron: true,
          onTap: widget.onOpenLog,
        ),
      ],
    );
  }

  Widget _schedulesSummary(
    BuildContext context,
    AppController app,
    List<Rule> timeRules,
    Rule? activeRule,
  ) {
    final colors = AppColors.of(context);
    final String subtitle;
    if (activeRule != null) {
      subtitle =
          'Active · ${When.minuteOfDay(activeRule.timeStart!)}–${When.minuteOfDay(activeRule.timeEnd!)}';
    } else if (timeRules.isNotEmpty) {
      final first = timeRules.first;
      final range =
          '${When.minuteOfDay(first.timeStart!)}–${When.minuteOfDay(first.timeEnd!)}';
      subtitle = timeRules.length > 1
          ? '$range (+${timeRules.length - 1} more)'
          : range;
    } else {
      subtitle = 'Set time-based auto-replies';
    }

    return InsetSection(
      header: 'Schedules',
      footer: (app.status?.autoCutOnSchedule ?? true)
          ? 'Incoming calls ring for 6 seconds during an active schedule, then cut and send your reply.'
          : null,
      children: [
        InsetTile(
          title: 'Schedules',
          subtitle: subtitle,
          leading: GlyphBadge(
            icon: CupertinoIcons.clock_fill,
            color: activeRule != null ? colors.tint : null,
          ),
          value: timeRules.isEmpty ? 'Off' : '${timeRules.length}',
          showChevron: true,
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute<void>(builder: (_) => const SchedulesPage()),
          ),
        ),
      ],
    );
  }

  Future<void> _setReplyChannel(AppController app, String channel) async {
    try {
      await app.set('default_channel', channel);
      await app.refreshRules();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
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
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.page,
            12,
            AppSpace.page,
            12,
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
          showChevron: true,
          onTap: () => _openDefaultSheet(context, app, message),
        ),
      ],
    );
  }

  Widget _templatesAndPeople(
    BuildContext context,
    AppController app,
    AppStatus status,
  ) {
    final colors = AppColors.of(context);
    final tplCount = app.templates.isNotEmpty
        ? app.templates.length
        : status.templatesCount;
    final activeModeLabel = status.activeModeName ?? 'Off';
    final modeSubtitle = status.activeModeName != null
        ? (status.activeModeTemplate?.isNotEmpty == true
              ? status.activeModeTemplate!
              : 'No template mapped to this mode yet')
        : 'Switch all replies with one tap';

    return InsetSection(
      header: 'Modes, templates & favorites',
      children: [
        InsetTile(
          title: 'Current mode',
          subtitle: modeSubtitle,
          maxSubtitleLines: 1,
          leading: GlyphBadge(
            icon: CupertinoIcons.sparkles,
            color: status.activeModeId > 0 ? colors.tint : null,
          ),
          value: activeModeLabel,
          showChevron: true,
          onTap: () => Navigator.of(
            context,
          ).push(CupertinoPageRoute<void>(builder: (_) => const ModesPage())),
        ),
        InsetTile(
          title: 'Templates',
          subtitle: 'Reusable messages and mode mappings',
          leading: const GlyphBadge(icon: CupertinoIcons.doc_text_fill),
          value: '$tplCount',
          showChevron: true,
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute<void>(builder: (_) => const TemplatesPage()),
          ),
        ),
        InsetTile(
          title: 'Favorites',
          subtitle: 'Custom replies per contact (ignores schedules)',
          leading: GlyphBadge(
            icon: CupertinoIcons.heart_fill,
            color: status.favoritesCount > 0 ? colors.tint : null,
          ),
          value: '${status.favoritesCount}',
          showChevron: true,
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute<void>(builder: (_) => const FavoritesPage()),
          ),
        ),
        InsetTile(
          title: 'Voicemail',
          subtitle: status.voicemailSettingEnabled
              ? 'Answers after ${status.voicemailAnswerDelaySeconds}s · Speaks & records reply'
              : 'Auto-answer, speak greeting & save replies',
          leading: GlyphBadge(
            icon: CupertinoIcons.recordingtape,
            color: status.unreadVoicemailsCount > 0 ||
                    status.voicemailSettingEnabled
                ? colors.tint
                : null,
          ),
          value: status.unreadVoicemailsCount > 0
              ? '${status.unreadVoicemailsCount} new'
              : (status.voicemailSettingEnabled ? 'On' : 'Off'),
          showChevron: true,
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute<void>(builder: (_) => const VoicemailPage()),
          ),
        ),
      ],
    );
  }

  Widget _quickAccess(
    BuildContext context,
    AppStatus status,
    List<Rule> rules,
  ) {
    final listLabel = switch (status.listMode) {
      'blocklist' => 'Blocklist',
      'allowlist' => 'Allowlist',
      _ => 'Off',
    };
    final waValue = switch (status.whatsappMode) {
      'local' => status.localWaLinked ? 'Linked' : 'Pair',
      'bridge' => status.bridgeLinked ? 'Linked' : 'Pair',
      _ => status.accessibilityEnabled ? 'Ready' : 'Setup',
    };

    return InsetSection(
      header: 'Quick access',
      children: [
        InsetTile(
          title: 'Advanced rules',
          leading: const GlyphBadge(icon: CupertinoIcons.slider_horizontal_3),
          value: rules.isEmpty ? 'None' : '${rules.length}',
          showChevron: true,
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute<void>(builder: (_) => const ConfigurationPage()),
          ),
        ),
        InsetTile(
          title: 'Number filter list',
          leading: const GlyphBadge(icon: CupertinoIcons.person_2),
          value: listLabel,
          showChevron: true,
          onTap: () => Navigator.of(
            context,
          ).push(CupertinoPageRoute<void>(builder: (_) => const NumbersPage())),
        ),
        InsetTile(
          title: 'WhatsApp delivery',
          leading: const GlyphBadge(icon: CupertinoIcons.chat_bubble_2),
          value: waValue,
          showChevron: true,
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute<void>(builder: (_) => const WhatsAppLinkPage()),
          ),
        ),
        InsetTile(
          title: 'Guide & Help',
          subtitle: 'Widgets, Quick Settings, voicemail & setup tips',
          leading: const GlyphBadge(icon: CupertinoIcons.book_fill),
          showChevron: true,
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute<void>(builder: (_) => const GuidePage()),
          ),
        ),
      ],
    );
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
      ),
    );
  }
}

class _MessageEditorSheet extends StatefulWidget {
  const _MessageEditorSheet({
    required this.app,
    required this.initialText,
    required this.title,
    required this.placeholder,
    required this.primaryLabel,
    required this.secondaryLabel,
  });

  final AppController app;
  final String initialText;
  final String title;
  final String placeholder;
  final String primaryLabel;
  final String secondaryLabel;

  @override
  State<_MessageEditorSheet> createState() => _MessageEditorSheetState();
}

class _MessageEditorSheetState extends State<_MessageEditorSheet> {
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
      await widget.app.set('default_sms_message', text);
      await widget.app.set('default_sms_enabled', '1');
      if (secondary) {
        final exists = widget.app.templates.any((t) => t.body.trim() == text);
        if (!exists) {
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
        ],
      ),
    );
  }
}
