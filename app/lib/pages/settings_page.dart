import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../features/tutorial/help_tutorials_page.dart';
import '../features/tutorial/tutorial_models.dart';
import '../features/tutorial/tutorial_overlay.dart';
import '../features/tutorial/tutorial_target_registry.dart';
import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'configuration_page.dart';
import 'favorites_page.dart';
import 'guide_page.dart';
import 'legal_page.dart';
import 'modes_page.dart';
import 'numbers_page.dart';
import 'setup_page.dart';
import 'templates_page.dart';
import 'whatsapp_link_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  List<SimCard> _sims = const [];
  AppController? _boundApp;
  bool _showAdvanced = false;

  @override
  void initState() {
    super.initState();
    _loadSims();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = AppScope.of(context);
    if (_boundApp != app) {
      final changed = _boundApp != null;
      _boundApp = app;
      if (changed) _loadSims();
    }
  }

  void _loadSims() {
    Native.sims().then((sims) {
      if (mounted) setState(() => _sims = sims);
    }, onError: (_) {});
  }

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

    final tutorial = TutorialScope.maybeOf(context);
    final showAdvanced =
        _showAdvanced ||
        (tutorial != null &&
            (tutorial.isSandboxMounted || tutorial.currentStep != null));

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      child: GlassPageBackdrop(
        child: CustomScrollView(
          slivers: [
            CupertinoSliverNavigationBar(
              largeTitle: const Text('Settings'),
              backgroundColor: colors.background,
              border: Border(
                bottom: BorderSide(color: colors.glassSeparator, width: 0.6),
              ),
            ),
            CupertinoSliverRefreshControl(onRefresh: app.refresh),
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: AppSpace.sm),
                  _communicationSection(app, status, colors),
                  _messagesAndChannels(app, status),
                  _quietHoursAndSummary(app, status),
                  InsetSection(
                    children: [
                      InsetTile(
                        title: showAdvanced
                            ? 'Hide advanced settings'
                            : 'Advanced settings',
                        subtitle: 'Rules, filtering, limits, privacy, backup',
                        leading: const GlyphBadge(
                          icon: CupertinoIcons.slider_horizontal_3,
                        ),
                        showChevron: true,
                        onTap: () =>
                            setState(() => _showAdvanced = !_showAdvanced),
                      ),
                    ],
                  ),
                  if (showAdvanced) ...[
                    _automationAndRules(app, status, colors),
                    _callsAndFiltering(app, status, colors),
                    _safeguardsAndPrivacy(app, status),
                    _backupAndDiagnostics(colors),
                  ],
                  _systemAndAppearance(app, status, colors),
                  SizedBox(height: MediaQuery.paddingOf(context).bottom + 24),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _automationAndRules(
    AppController app,
    AppStatus status,
    AppColors colors,
  ) => InsetSection(
    header: 'Automation & Rules',
    margin: const EdgeInsetsDirectional.fromSTEB(
      AppSpace.page,
      AppSpace.sm,
      AppSpace.page,
      0,
    ),
    footer: 'Calling the person back before a delayed reply sends cancels it.',
    children: [
      TutorialTarget(
        id: TutorialTargetId.settingsRulesEntry,
        child: InsetTile(
          title: 'Advanced rules',
          subtitle: 'Conditions, custom schedules, and rule simulator',
          leading: const GlyphBadge(icon: CupertinoIcons.slider_horizontal_3),
          showChevron: true,
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute<void>(builder: (_) => const ConfigurationPage()),
          ),
        ),
      ),
      TutorialTarget(
        id: TutorialTargetId.settingsDelaySelector,
        child: InsetTile(
          title: 'Wait before replying',
          leading: const GlyphBadge(icon: CupertinoIcons.clock),
          value: When.duration(status.delaySeconds),
          showChevron: true,
          onTap: () => _pickAndSave<int>(
            title: 'Wait before replying',
            options: const [0, 30, 60, 120, 300, 600],
            labels: const [
              'Immediate',
              '30 seconds',
              '1 minute',
              '2 minutes',
              '5 minutes',
              '10 minutes',
            ],
            current: status.delaySeconds,
            onPicked: (v) => app.set('default_delay_seconds', '$v'),
          ),
        ),
      ),
      TutorialTarget(
        id: TutorialTargetId.settingsDedupeSelector,
        child: InsetTile(
          title: 'Ignore repeats within',
          leading: const GlyphBadge(icon: CupertinoIcons.repeat),
          value: status.dedupeMinutes == 0
              ? 'Off'
              : '${status.dedupeMinutes} min',
          showChevron: true,
          onTap: () => _pickAndSave<int>(
            title: 'Ignore repeats within',
            options: const [0, 5, 10, 30, 60],
            labels: const [
              'Off',
              '5 minutes',
              '10 minutes',
              '30 minutes',
              '1 hour',
            ],
            current: status.dedupeMinutes,
            onPicked: (v) => app.set('dedupe_minutes', '$v'),
          ),
        ),
      ),
      InsetTile(
        title: 'Count attempts since',
        leading: const GlyphBadge(icon: CupertinoIcons.arrow_counterclockwise),
        value: switch (status.counterResetMode) {
          '6h' => '6 hours',
          '12h' => '12 hours',
          '24h' => '24 hours',
          '7d' => '7 days',
          'never' => 'Never',
          _ => 'Last answered call',
        },
        showChevron: true,
        onTap: () => _pickAndSave<String>(
          title: 'Reset attempt counter',
          options: const ['answered', '6h', '12h', '24h', '7d', 'never'],
          labels: const [
            'Last answered call',
            '6 hours',
            '12 hours',
            '24 hours',
            '7 days',
            'Never',
          ],
          current: status.counterResetMode,
          onPicked: (v) => app.set('counter_reset_mode', v),
        ),
      ),
      InsetTile(
        title: 'Rule priority',
        leading: const GlyphBadge(icon: CupertinoIcons.list_number),
        value: status.rulePriorityMode == 'manual_order'
            ? 'Manual order'
            : 'Timed rules first',
        showChevron: true,
        onTap: () => _pickAndSave<String>(
          title: 'Rule priority',
          options: const ['timed_first', 'manual_order'],
          labels: const ['Timed rules first', 'Manual order'],
          current: status.rulePriorityMode,
          onPicked: (v) => app.set('rule_priority_mode', v),
        ),
      ),
      InsetTile(
        title: 'Auto-cut scheduled calls',
        subtitle:
            'Ends ringing calls after 6s during a schedule and sends reply',
        leading: const GlyphBadge(icon: CupertinoIcons.phone_down),
        trailing: BrandSwitch(
          value: status.autoCutOnSchedule,
          onChanged: (v) => app.set('auto_cut_on_schedule', v ? '1' : '0'),
        ),
      ),
      InsetTile(
        title: 'Reply to rejected calls',
        subtitle: 'Declined calls stay silent when off',
        leading: const GlyphBadge(icon: CupertinoIcons.phone_badge_plus),
        trailing: BrandSwitch(
          value: status.replyOnRejected,
          onChanged: (v) => app.set('reply_on_rejected', v ? '1' : '0'),
        ),
      ),
      InsetTile(
        title: 'Expire pending replies after',
        leading: const GlyphBadge(icon: CupertinoIcons.hourglass),
        value: status.replyExpiryMinutes == 0
            ? 'Never'
            : '${status.replyExpiryMinutes} min',
        showChevron: true,
        onTap: () => _pickAndSave<int>(
          title: 'Reply expiration',
          options: const [15, 30, 60, 120, 0],
          labels: const [
            '15 minutes',
            '30 minutes',
            '1 hour',
            '2 hours',
            'Never',
          ],
          current: status.replyExpiryMinutes,
          onPicked: (v) => app.set('reply_expiry_minutes', '$v'),
        ),
      ),
    ],
  );

  Widget _communicationSection(
    AppController app,
    AppStatus status,
    AppColors colors,
  ) {
    final smsStatus = !status.health.smsReady
        ? 'Permission needed'
        : (status.defaultSmsEnabled ? 'Ready' : 'Default off');
    final waStatus = !status.whatsappEnabled
        ? 'Disabled'
        : switch (status.whatsappMode) {
            'bridge' =>
              status.bridgeLinked ? 'Bridge · Linked' : 'Bridge · Pair',
            'local' =>
              status.localWaLinked ? 'Linked Devices' : 'Linked Devices · Pair',
            _ =>
              status.accessibilityEnabled
                  ? 'On-screen · Ready'
                  : 'On-screen · Off',
          };
    final currentSimLabel = switch (status.simSubscriptionId) {
      -2 => 'Match incoming',
      -1 => 'Default',
      final id =>
        _sims
            .firstWhere(
              (s) => s.id == id,
              orElse: () => const SimCard(id: -1, label: 'Default'),
            )
            .label,
    };

    return TutorialTarget(
      id: TutorialTargetId.settingsCommunicationSection,
      child: InsetSection(
        header: 'Communication',
        footer:
            'SMS and WhatsApp Server Bridge work with Google Pay without Android Accessibility. '
            'Pausing replies internally does not hide an enabled Accessibility Service from banking apps.',
        children: [
          TutorialTarget(
            id: TutorialTargetId.settingsDefaultSms,
            child: InsetTile(
              title: 'Default SMS replies',
              subtitle: status.health.smsReady
                  ? 'Native SmsManager · no Accessibility required'
                  : 'Grant Send SMS permission to send text replies',
              leading: const GlyphBadge(icon: CupertinoIcons.chat_bubble_text),
              value: smsStatus,
              trailing: BrandSwitch(
                value: status.defaultSmsEnabled,
                onChanged: (v) => app.set('default_sms_enabled', v ? '1' : '0'),
              ),
            ),
          ),
          if (_sims.length > 1)
            TutorialTarget(
              id: TutorialTargetId.settingsSimSelector,
              child: InsetTile(
                title: 'Send SMS from SIM',
                leading: const GlyphBadge(
                  icon: CupertinoIcons.antenna_radiowaves_left_right,
                ),
                value: currentSimLabel,
                showChevron: true,
                onTap: () => _pickAndSave<int>(
                  title: 'Send SMS from',
                  options: [-2, -1, ..._sims.map((s) => s.id)],
                  labels: [
                    'Match incoming SIM',
                    'Default',
                    ..._sims.map((s) => s.label),
                  ],
                  current: status.simSubscriptionId,
                  onPicked: (v) => app.set('sim_subscription_id', '$v'),
                ),
              ),
            ),
          InsetTile(
            title: 'WhatsApp replies',
            subtitle: 'Allow WhatsApp rules and WhatsApp channels to dispatch',
            leading: const GlyphBadge(icon: CupertinoIcons.chat_bubble_2),
            trailing: BrandSwitch(
              value: status.whatsappEnabled,
              onChanged: (v) => app.set('whatsapp_enabled', v ? '1' : '0'),
            ),
          ),
          TutorialTarget(
            id: TutorialTargetId.settingsWhatsAppDelivery,
            child: InsetTile(
              title: 'WhatsApp delivery',
              subtitle: switch (status.whatsappMode) {
                'bridge' =>
                  'Server bridge (Recommended) — works locked without Accessibility',
                'local' =>
                  'On-device Linked Devices — background delivery without Accessibility',
                _ => 'Optional on-screen Accessibility tap',
              },
              leading: const GlyphBadge(icon: CupertinoIcons.link),
              value: waStatus,
              showChevron: true,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const WhatsAppLinkPage(),
                ),
              ),
            ),
          ),
          TutorialTarget(
            id: TutorialTargetId.settingsSmsFallback,
            child: InsetTile(
              title: 'SMS fallback on WhatsApp failure',
              subtitle:
                  'Carrier SMS charges may apply; skipped if delivery outcome is uncertain',
              leading: const GlyphBadge(icon: CupertinoIcons.arrow_branch),
              trailing: BrandSwitch(
                value: status.whatsappFallbackToSms,
                onChanged: (v) =>
                    app.set('whatsapp_fallback_to_sms', v ? '1' : '0'),
              ),
            ),
          ),
          TutorialTarget(
            id: TutorialTargetId.settingsAccessibilityStatus,
            child: InsetTile(
              title: 'Accessibility service',
              subtitle: status.accessibilityEnabled
                  ? 'Enabled — may cause Google Pay / banking apps to block transactions'
                  : 'Off — Google Pay & banking apps unaffected',
              leading: GlyphBadge(
                icon: CupertinoIcons.hand_draw,
                color: status.accessibilityEnabled ? colors.warning : null,
              ),
              value: status.accessibilityEnabled ? 'On' : 'Off',
              showChevron: true,
              onTap: () => Native.openSystemPage('accessibility'),
            ),
          ),
          if (status.accessibilityEnabled)
            InsetTile(
              title: 'Turn off Accessibility',
              subtitle: 'Immediately disables ReplyX Accessibility via Android',
              titleColor: colors.danger,
              onTap: () async {
                final res = await Native.disableAccessibility();
                if (!mounted) return;
                if (res.status != null) {
                  app.adopt(res.status!);
                } else {
                  await app.refresh();
                }
                if (!res.disabled && mounted) {
                  await Native.openSystemPage('accessibility');
                }
              },
            ),
        ],
      ),
    );
  }

  Widget _messagesAndChannels(AppController app, AppStatus status) =>
      InsetSection(
        header: 'Modes & Templates',
        children: [
          InsetTile(
            title: 'Reply modes',
            subtitle: 'Create modes and switch active reply profile',
            leading: const GlyphBadge(icon: CupertinoIcons.sparkles),
            value: status.activeModeName ?? 'Off',
            showChevron: true,
            onTap: () => Navigator.of(
              context,
            ).push(CupertinoPageRoute<void>(builder: (_) => const ModesPage())),
          ),
          InsetTile(
            title: 'Templates',
            subtitle: 'Manage reusable templates and mode mappings',
            leading: const GlyphBadge(icon: CupertinoIcons.doc_text_fill),
            value: '${status.templatesCount}',
            showChevron: true,
            onTap: () => Navigator.of(context).push(
              CupertinoPageRoute<void>(builder: (_) => const TemplatesPage()),
            ),
          ),
          InsetTile(
            title: 'Favorite contacts',
            subtitle: 'Per-person custom messages and mode replies',
            leading: const GlyphBadge(icon: CupertinoIcons.heart_fill),
            value: '${status.favoritesCount}',
            showChevron: true,
            onTap: () => Navigator.of(context).push(
              CupertinoPageRoute<void>(builder: (_) => const FavoritesPage()),
            ),
          ),
          InsetTile(
            title: 'Availability reason',
            subtitle: 'Substituted for {reason} placeholder',
            leading: const GlyphBadge(icon: CupertinoIcons.text_quote),
            value: status.availabilityReason,
            showChevron: true,
            onTap: () => _editReason(app, status.availabilityReason),
          ),
          InsetTile(
            title: 'Default {name} value',
            subtitle: 'Used for {name} when caller is not in Contacts',
            leading: const GlyphBadge(icon: CupertinoIcons.person_fill),
            value: status.fallbackName,
            showChevron: true,
            onTap: () => _editFallbackName(app, status.fallbackName),
          ),
          InsetTile(
            title: 'Callback estimate',
            subtitle: 'Substituted for {callback_time} placeholder',
            leading: const GlyphBadge(icon: CupertinoIcons.timer),
            value: '${status.callbackEtaMinutes} min',
            showChevron: true,
            onTap: () => _pickAndSave<int>(
              title: 'Callback estimate',
              options: const [5, 10, 15, 30, 60],
              labels: const [
                '5 minutes',
                '10 minutes',
                '15 minutes',
                '30 minutes',
                '1 hour',
              ],
              current: status.callbackEtaMinutes,
              onPicked: (v) => app.set('callback_eta_minutes', '$v'),
            ),
          ),
        ],
      );

  Widget _quietHoursAndSummary(
    AppController app,
    AppStatus status,
  ) => TutorialTarget(
    id: TutorialTargetId.settingsQuietHours,
    child: InsetSection(
      header: 'Quiet Hours & Summary',
      footer: status.quietEnabled
          ? 'Regular replies stay silent between ${When.minuteOfDay(status.quietStart)} and ${When.minuteOfDay(status.quietEnd)}.'
          : null,
      children: [
        InsetTile(
          title: 'Stay silent overnight',
          leading: const GlyphBadge(icon: CupertinoIcons.moon),
          trailing: BrandSwitch(
            value: status.quietEnabled,
            onChanged: (v) => app.set('quiet_enabled', v ? '1' : '0'),
          ),
        ),
        if (status.quietEnabled) ...[
          InsetTile(
            title: 'Quiet hours start',
            value: When.minuteOfDay(status.quietStart),
            showChevron: true,
            onTap: () async {
              final m = await showTimeWheelPicker(
                context: context,
                title: 'Quiet hours start',
                currentMinute: status.quietStart,
              );
              if (m != null) await app.set('quiet_start', '$m');
            },
          ),
          InsetTile(
            title: 'Quiet hours end',
            value: When.minuteOfDay(status.quietEnd),
            showChevron: true,
            onTap: () async {
              final m = await showTimeWheelPicker(
                context: context,
                title: 'Quiet hours end',
                currentMinute: status.quietEnd,
              );
              if (m != null) await app.set('quiet_end', '$m');
            },
          ),
        ],
        InsetTile(
          title: 'Daily activity summary',
          subtitle: status.dailySummaryEnabled
              ? 'Sent only on days with missed calls'
              : null,
          leading: const GlyphBadge(icon: CupertinoIcons.chart_bar),
          trailing: BrandSwitch(
            value: status.dailySummaryEnabled,
            onChanged: (v) => app.set('daily_summary_enabled', v ? '1' : '0'),
          ),
        ),
        if (status.dailySummaryEnabled)
          InsetTile(
            title: 'Summary time',
            value: When.minuteOfDay(status.dailySummaryMinute),
            showChevron: true,
            onTap: () async {
              final m = await showTimeWheelPicker(
                context: context,
                title: 'Summary time',
                currentMinute: status.dailySummaryMinute,
              );
              if (m != null) await app.set('daily_summary_minute', '$m');
            },
          ),
      ],
    ),
  );

  Widget _callsAndFiltering(
    AppController app,
    AppStatus status,
    AppColors colors,
  ) {
    final countryValue = status.countryCodeSetting == 'auto'
        ? 'Auto (+${status.resolvedCountryCode})'
        : '+${status.countryCodeSetting}';

    final listLabel = switch (status.listMode) {
      'blocklist' => 'Blocklist',
      'allowlist' => 'Allowlist only',
      _ => 'Off',
    };

    return InsetSection(
      header: 'Calls & Filtering',
      children: [
        InsetTile(
          title: 'Default country code',
          leading: const GlyphBadge(icon: CupertinoIcons.globe),
          value: countryValue,
          showChevron: true,
          onTap: () => _pickCountry(app, status.countryCodeSetting),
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
      ],
    );
  }

  Widget _safeguardsAndPrivacy(
    AppController app,
    AppStatus status,
  ) => TutorialTarget(
    id: TutorialTargetId.settingsSafeguards,
    child: InsetSection(
      header: 'Safeguards & Privacy',
      footer:
          'Daily limits prevent reply loops and unexpected carrier charges.',
      children: [
        InsetTile(
          title: 'Max replies / caller / day',
          leading: const GlyphBadge(
            icon: CupertinoIcons.person_crop_circle_badge_checkmark,
          ),
          value: status.maxRepliesPerNumberDay == 0
              ? 'Unlimited'
              : '${status.maxRepliesPerNumberDay}',
          showChevron: true,
          onTap: () => _pickAndSave<int>(
            title: 'Per-caller daily limit',
            options: const [3, 5, 10, 20, 0],
            labels: const ['3', '5', '10', '20', 'Unlimited'],
            current: status.maxRepliesPerNumberDay,
            onPicked: (v) => app.set('max_replies_per_number_day', '$v'),
          ),
        ),
        InsetTile(
          title: 'Max total SMS / day',
          leading: const GlyphBadge(icon: CupertinoIcons.shield_lefthalf_fill),
          value: status.maxSmsPerDay == 0
              ? 'Unlimited'
              : '${status.maxSmsPerDay}',
          showChevron: true,
          onTap: () => _pickAndSave<int>(
            title: 'Daily SMS cap',
            options: const [25, 50, 100, 200, 0],
            labels: const ['25', '50', '100', '200', 'Unlimited'],
            current: status.maxSmsPerDay,
            onPicked: (v) => app.set('max_sms_per_day', '$v'),
          ),
        ),
        InsetTile(
          title: 'Auto-retry no-service SMS',
          subtitle: 'Retries up to 2 times when cellular signal returns',
          leading: const GlyphBadge(icon: CupertinoIcons.arrow_clockwise),
          trailing: BrandSwitch(
            value: status.autoRetrySms,
            onChanged: (v) => app.set('auto_retry_sms', v ? '1' : '0'),
          ),
        ),
        InsetTile(
          title: 'Hide details on lock screen',
          leading: const GlyphBadge(icon: CupertinoIcons.lock_shield),
          trailing: BrandSwitch(
            value: status.notificationPrivacy == 'hide_details',
            onChanged: (v) =>
                app.set('notification_privacy', v ? 'hide_details' : 'full'),
          ),
        ),
        InsetTile(
          title: 'Keep call history',
          leading: const GlyphBadge(icon: CupertinoIcons.tray_full),
          value: status.historyRetentionDays == 0
              ? 'Forever'
              : '${status.historyRetentionDays} days',
          showChevron: true,
          onTap: () => _pickAndSave<int>(
            title: 'History retention',
            options: const [7, 30, 90, 365, 0],
            labels: const ['7 days', '30 days', '90 days', '1 year', 'Forever'],
            current: status.historyRetentionDays,
            onPicked: (v) => app.set('history_retention_days', '$v'),
          ),
        ),
      ],
    ),
  );

  Widget _backupAndDiagnostics(AppColors colors) => TutorialTarget(
    id: TutorialTargetId.settingsBackupDiagnostics,
    child: InsetSection(
      header: 'Backup & Diagnostics',
      footer:
          'Backups are encrypted with AES-256-GCM and exclude bridge session credentials. Diagnostics redact phone numbers.',
      children: [
        InsetTile(
          title: 'Export configuration backup',
          leading: const GlyphBadge(icon: CupertinoIcons.square_arrow_up),
          showChevron: true,
          onTap: _exportConfig,
        ),
        InsetTile(
          title: 'Restore configuration backup',
          leading: const GlyphBadge(icon: CupertinoIcons.square_arrow_down),
          showChevron: true,
          onTap: () => _importConfig(AppScope.of(context)),
        ),
        InsetTile(
          title: 'Copy redacted diagnostics',
          leading: const GlyphBadge(icon: CupertinoIcons.doc_text_search),
          onTap: _exportDiagnostics,
        ),
        InsetTile(
          title: 'Send a test message',
          leading: const GlyphBadge(icon: CupertinoIcons.paperplane),
          showChevron: true,
          onTap: _showTestSheet,
        ),
      ],
    ),
  );

  Widget _systemAndAppearance(
    AppController app,
    AppStatus status,
    AppColors colors,
  ) => Column(
    children: [
      InsetSection(
        header: 'Appearance & System',
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.page,
              12,
              AppSpace.page,
              12,
            ),
            child: BrandSegmentedControl<String>(
              groupValue: status.theme,
              onValueChanged: (v) => v == null ? null : app.set('theme', v),
              labels: const {
                'dark': 'Dark',
                'light': 'Light',
                'system': 'System',
              },
            ),
          ),
          TutorialTarget(
            id: TutorialTargetId.settingsPermissionsEntry,
            child: InsetTile(
              title: 'Permissions & background access',
              subtitle: status.health.looksHealthy
                  ? 'All required access granted'
                  : 'Action needed for reliable background operation',
              leading: GlyphBadge(
                icon: CupertinoIcons.checkmark_shield_fill,
                color: status.health.looksHealthy
                    ? colors.secondaryLabel
                    : colors.warning,
              ),
              showChevron: true,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) =>
                      SetupPage(reviewMode: true, onFinished: () async {}),
                ),
              ),
            ),
          ),
          TutorialTarget(
            id: TutorialTargetId.settingsHelpTutorials,
            child: InsetTile(
              title: 'Help & tutorials',
              subtitle:
                  'Interactive walkthrough, feature guides, and practice mode',
              leading: const GlyphBadge(icon: CupertinoIcons.question_circle),
              showChevron: true,
              onTap: () => Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => const HelpTutorialsPage(),
                ),
              ),
            ),
          ),
          InsetTile(
            title: 'Guide & Help',
            subtitle: 'How to use modes, widgets & tiles',
            leading: const GlyphBadge(icon: CupertinoIcons.book_fill),
            showChevron: true,
            onTap: () => Navigator.of(
              context,
            ).push(CupertinoPageRoute<void>(builder: (_) => const GuidePage())),
          ),
          InsetTile(
            title: 'Privacy policy',
            subtitle: 'Local storage, permissions & data deletion',
            leading: const GlyphBadge(icon: CupertinoIcons.hand_raised_fill),
            showChevron: true,
            onTap: () => Navigator.of(context).push(
              CupertinoPageRoute<void>(
                builder: (_) => const PrivacyPolicyPage(),
              ),
            ),
          ),
          InsetTile(
            title: 'Open-source licenses',
            subtitle: 'Third-party notices and attributions',
            leading: const GlyphBadge(icon: CupertinoIcons.doc_plaintext),
            showChevron: true,
            onTap: () => Navigator.of(context).push(
              CupertinoPageRoute<void>(
                builder: (_) => const OpenSourceLicensesPage(),
              ),
            ),
          ),
          InsetTile(
            title: 'ReplyX',
            value: 'Version ${status.appVersion}',
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.asset(
                'assets/brand/icon_256.png',
                width: 24,
                height: 24,
              ),
            ),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.page, 22, AppSpace.page, 0),
        child: Text(
          'Built by Arunaw Rishe M and Srishanth PM.',
          textAlign: TextAlign.center,
          style: AppText.footnote.copyWith(
            color: colors.secondaryLabel,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    ],
  );

  Future<void> _pickAndSave<T>({
    required String title,
    required List<T> options,
    required List<String> labels,
    required T current,
    required Future<void> Function(T) onPicked,
  }) async {
    final picked = await showOptionPicker<T>(
      context: context,
      title: title,
      options: options,
      labels: labels,
      current: current,
    );
    if (picked == null) return;
    try {
      await onPicked(picked);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _pickCountry(AppController app, String currentSetting) async {
    try {
      final payload = await Native.countries();
      if (!mounted) return;
      final options = ['auto', ...payload.countries.map((c) => c.code)];
      final labels = [
        'Auto (detected +${payload.detected})',
        ...payload.countries.map((c) => '${c.name} (+${c.code})'),
      ];
      await _pickAndSave<String>(
        title: 'Default country',
        options: options,
        labels: labels,
        current: options.contains(currentSetting) ? currentSetting : 'auto',
        onPicked: (v) => app.set('default_country_code', v),
      );
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _editReason(AppController app, String current) async {
    final saved = await showCupertinoDialog<String>(
      context: context,
      builder: (_) => _SingleInputDialog(
        title: 'Availability reason',
        initialText: current,
        placeholder: 'e.g. in a meeting',
        confirmLabel: 'Save',
      ),
    );
    if (saved != null && saved.trim().isNotEmpty) {
      await app.set('availability_reason', saved.trim());
    }
  }

  Future<void> _editFallbackName(AppController app, String current) async {
    final saved = await showCupertinoDialog<String>(
      context: context,
      builder: (_) => _SingleInputDialog(
        title: 'Default {name} value',
        initialText: current,
        placeholder: 'e.g. there, friend, Sir/Madam',
        confirmLabel: 'Save',
      ),
    );
    if (saved != null && saved.trim().isNotEmpty) {
      await app.set('fallback_name', saved.trim());
    }
  }

  Future<void> _exportConfig() async {
    final passphrase = await showCupertinoDialog<String>(
      context: context,
      builder: (_) => const _EncryptBackupDialog(),
    );
    if (passphrase == null) return;

    try {
      final data = await Native.exportConfig(passphrase: passphrase);
      await Clipboard.setData(ClipboardData(text: jsonEncode(data)));
      if (mounted) {
        await showAppDialog<void>(
          context: context,
          title: 'Encrypted backup copied',
          content: const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Your AES-256-GCM encrypted backup envelope was copied to clipboard.',
            ),
          ),
          actionsBuilder: (dialogContext) => [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('OK'),
            ),
          ],
        );
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _importConfig(AppController app) async {
    final raw = await showCupertinoDialog<String>(
      context: context,
      builder: (_) => const _SingleInputDialog(
        title: 'Restore backup',
        initialText: '',
        placeholder: 'Paste ReplyX JSON backup',
        confirmLabel: 'Continue',
        maxLines: 4,
        destructive: true,
      ),
    );
    if (!mounted || raw == null || raw.trim().isEmpty) return;

    final trimmed = raw.trim();
    Map<String, dynamic> envelope;
    try {
      envelope = jsonDecode(trimmed) as Map<String, dynamic>;
    } catch (_) {
      if (mounted) await showError(context, 'Invalid JSON backup payload.');
      return;
    }

    final isEncrypted = envelope['format'] == 'replyx-backup';
    String? passphrase;
    var allowPlaintext = false;

    if (isEncrypted) {
      if (!mounted) return;
      passphrase = await showCupertinoDialog<String>(
        context: context,
        builder: (_) => const _SingleInputDialog(
          title: 'Enter backup passphrase',
          initialText: '',
          placeholder: 'Passphrase',
          confirmLabel: 'Decrypt & restore',
          obscureText: true,
        ),
      );
      if (passphrase == null || passphrase.isEmpty) return;
    } else {
      if (!mounted) return;
      final confirmed = await showAppDialog<bool>(
        context: context,
        title: 'Unencrypted legacy backup',
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'This backup is not encrypted (legacy v1 format). Restore it anyway?',
          ),
        ),
        actionsBuilder: (dialogContext) => [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Restore unencrypted'),
          ),
        ],
      );
      if (confirmed != true) return;
      allowPlaintext = true;
    }

    try {
      await Native.importConfig(
        trimmed,
        passphrase: passphrase,
        allowPlaintext: allowPlaintext,
      );
      await app.refresh();
    } catch (e) {
      if (mounted) await showError(context, e, title: 'Restore failed');
    }
  }

  Future<void> _exportDiagnostics() async {
    try {
      final data = await Native.exportDiagnostics();
      await Clipboard.setData(
        ClipboardData(text: const JsonEncoder.withIndent('  ').convert(data)),
      );
      if (mounted) {
        await showAppDialog<void>(
          context: context,
          title: 'Diagnostics copied',
          content: const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Redacted diagnostics snapshot copied to clipboard.'),
          ),
          actionsBuilder: (dialogContext) => [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('OK'),
            ),
          ],
        );
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _showTestSheet() async {
    final sentChannel = await showCupertinoModalPopup<String>(
      context: context,
      builder: (_) => const _TestMessageSheet(),
    );
    if (sentChannel != null && mounted) {
      final isBridge = AppScope.of(context).status?.whatsappMode == 'bridge';
      await showAppDialog<void>(
        context: context,
        title: sentChannel == 'whatsapp'
            ? (isBridge ? 'Test WhatsApp sent' : 'WhatsApp test launched')
            : 'Test SMS submitted',
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            sentChannel == 'whatsapp'
                ? (isBridge
                      ? 'Sent silently via your linked WhatsApp session.'
                      : 'Opened WhatsApp on this phone to send the message.')
                : 'SMS handed to your carrier. Delivery confirmation depends on your mobile network.',
          ),
        ),
        actionsBuilder: (dialogContext) => [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('OK'),
          ),
        ],
      );
    }
  }
}

class _SingleInputDialog extends StatefulWidget {
  const _SingleInputDialog({
    required this.title,
    required this.initialText,
    required this.placeholder,
    required this.confirmLabel,
    this.maxLines = 1,
    this.obscureText = false,
    this.destructive = false,
  });

  final String title;
  final String initialText;
  final String placeholder;
  final String confirmLabel;
  final int maxLines;
  final bool obscureText;
  final bool destructive;

  @override
  State<_SingleInputDialog> createState() => _SingleInputDialogState();
}

class _SingleInputDialogState extends State<_SingleInputDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoAlertDialog(
      title: Text(widget.title, style: const TextStyle(fontFamily: 'Inter')),
      content: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: CupertinoTextField(
          controller: _controller,
          placeholder: widget.placeholder,
          maxLines: widget.obscureText ? 1 : widget.maxLines,
          obscureText: widget.obscureText,
          autofocus: true,
          style: const TextStyle(fontFamily: 'Inter'),
        ),
      ),
      actions: [
        CupertinoDialogAction(
          textStyle: const TextStyle(fontFamily: 'Inter'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDefaultAction: !widget.destructive,
          isDestructiveAction: widget.destructive,
          textStyle: const TextStyle(fontFamily: 'Inter'),
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _EncryptBackupDialog extends StatefulWidget {
  const _EncryptBackupDialog();

  @override
  State<_EncryptBackupDialog> createState() => _EncryptBackupDialogState();
}

class _EncryptBackupDialogState extends State<_EncryptBackupDialog> {
  final TextEditingController _pass1 = TextEditingController();
  final TextEditingController _pass2 = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pass1.dispose();
    _pass2.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return CupertinoAlertDialog(
      title: const Text(
        'Encrypt backup',
        style: TextStyle(fontFamily: 'Inter'),
      ),
      content: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Choose a passphrase (at least 6 characters). AES-256-GCM protects exported rules, numbers, and settings.',
              style: TextStyle(fontFamily: 'Inter', fontSize: 13),
            ),
            const SizedBox(height: 10),
            CupertinoTextField(
              controller: _pass1,
              placeholder: 'Passphrase (min 6 chars)',
              obscureText: true,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              style: const TextStyle(fontFamily: 'Inter'),
            ),
            const SizedBox(height: 8),
            CupertinoTextField(
              controller: _pass2,
              placeholder: 'Confirm passphrase',
              obscureText: true,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              style: const TextStyle(fontFamily: 'Inter'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 12,
                    color: colors.danger,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        CupertinoDialogAction(
          textStyle: const TextStyle(fontFamily: 'Inter'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          textStyle: const TextStyle(fontFamily: 'Inter'),
          onPressed: () {
            final a = _pass1.text;
            final b = _pass2.text;
            if (a.trim().length < 6) {
              setState(
                () => _error = 'Passphrase must be at least 6 characters.',
              );
              return;
            }
            if (a != b) {
              setState(() => _error = 'Passphrases do not match.');
              return;
            }
            Navigator.of(context).pop(a);
          },
          child: const Text('Encrypt & copy'),
        ),
      ],
    );
  }
}

class _TestMessageSheet extends StatefulWidget {
  const _TestMessageSheet();

  @override
  State<_TestMessageSheet> createState() => _TestMessageSheetState();
}

class _TestMessageSheetState extends State<_TestMessageSheet> {
  final TextEditingController _numberController = TextEditingController();
  final TextEditingController _textController = TextEditingController(
    text: 'ReplyX test message.',
  );
  String _channel = 'sms';
  bool _sending = false;

  @override
  void dispose() {
    _numberController.dispose();
    _textController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    try {
      await Native.testSend(
        channel: _channel,
        to: _numberController.text,
        text: _textController.text,
      );
      if (mounted) Navigator.of(context).pop(_channel);
    } catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        await showError(context, e, title: 'Could not send');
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
              Text(
                'Send a test message',
                style: AppText.headline.copyWith(color: colors.label),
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
          const SizedBox(height: 12),
          BrandSegmentedControl<String>(
            groupValue: _channel,
            onValueChanged: (value) {
              if (value != null) setState(() => _channel = value);
            },
            labels: const {'sms': 'SMS', 'whatsapp': 'WhatsApp'},
          ),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(AppRadius.card),
              border: Border.all(color: colors.border, width: 0.8),
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: CupertinoTextField.borderless(
                    controller: _numberController,
                    placeholder: 'Recipient phone number',
                    placeholderStyle: AppText.body.copyWith(
                      color: colors.tertiaryLabel,
                    ),
                    style: AppText.body.copyWith(color: colors.label),
                    keyboardType: TextInputType.phone,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
                Container(height: 0.8, color: colors.separator),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: CupertinoTextField.borderless(
                    controller: _textController,
                    placeholder: 'Message',
                    placeholderStyle: AppText.body.copyWith(
                      color: colors.tertiaryLabel,
                    ),
                    style: AppText.body.copyWith(color: colors.label),
                    maxLines: 3,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: _channel == 'whatsapp'
                ? 'Send test WhatsApp'
                : 'Send test SMS',
            busy: _sending,
            onPressed: _send,
          ),
        ],
      ),
    );
  }
}
