import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'configuration_page.dart';
import 'numbers_page.dart';
import 'setup_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  List<SimCard> _sims = const [];

  @override
  void initState() {
    super.initState();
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

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      child: CustomScrollView(
        slivers: [
          const CupertinoSliverNavigationBar(largeTitle: Text('Settings')),
          CupertinoSliverRefreshControl(onRefresh: app.refresh),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _timing(app, status, colors),
                _advancedRules(app, status, colors),
                _templatesAndSafety(app, status, colors),
                _quietHours(app, status, colors),
                _dailySummary(app, status, colors),
                _regionAndSim(app, status, colors),
                _filters(status, colors),
                _phoneSetup(status, colors),
                _privacyAndBackup(app, status, colors),
                _testSection(colors),
                _appearance(app, status),
                _about(status, colors),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _appearance(AppController app, AppStatus status) => InsetSection(
    header: 'Appearance',
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: BrandSegmentedControl<String>(
          groupValue: status.theme,
          onValueChanged: (v) => v == null ? null : app.set('theme', v),
          labels: const {'dark': 'Dark', 'light': 'Light', 'system': 'System'},
        ),
      ),
    ],
  );

  Widget _advancedRules(
    AppController app,
    AppStatus status,
    AppColors colors,
  ) => InsetSection(
    header: 'Rules',
    children: [
      InsetTile(
        title: 'Advanced rules',
        subtitle: 'Order, conditions, schedules & simulator',
        leading: const GlyphBadge(icon: CupertinoIcons.slider_horizontal_3),
        showChevron: true,
        onTap: () => Navigator.of(context).push(
          CupertinoPageRoute<void>(builder: (_) => const ConfigurationPage()),
        ),
      ),
      InsetTile(
        title: 'Rule priority',
        value: status.rulePriorityMode == 'manual_order'
            ? 'Manual order'
            : 'Timed rules first',
        showChevron: true,
        onTap: () => _pickFromList<String>(
          title: 'Rule priority',
          options: const ['timed_first', 'manual_order'],
          labels: const ['Timed rules first', 'Manual order'],
          current: status.rulePriorityMode,
          onPicked: (v) => app.set('rule_priority_mode', v),
        ),
      ),
    ],
  );

  Widget _timing(AppController app, AppStatus status, AppColors colors) =>
      InsetSection(
        header: 'Timing & Calls',
        footer: 'Calling back before the wait ends cancels the reply.',
        children: [
          InsetTile(
            title: 'Wait before replying',
            value: When.duration(status.delaySeconds),
            leading: GlyphBadge(icon: CupertinoIcons.timer, color: colors.tint),
            showChevron: true,
            onTap: () => _pickFromList(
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
          InsetTile(
            title: 'Ignore repeats within',
            value: status.dedupeMinutes == 0
                ? 'Off'
                : '${status.dedupeMinutes} min',
            leading: GlyphBadge(
              icon: CupertinoIcons.arrow_2_squarepath,
              color: colors.tint,
            ),
            showChevron: true,
            onTap: () => _pickFromList(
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
          InsetTile(
            title: 'Count attempts since',
            value: switch (status.counterResetMode) {
              '6h' => '6 hours',
              '12h' => '12 hours',
              '24h' => '24 hours',
              '7d' => '7 days',
              'never' => 'Never',
              _ => 'When we talk',
            },
            showChevron: true,
            onTap: () => _pickFromList<String>(
              title: 'Reset attempt counter',
              options: const ['answered', '6h', '12h', '24h', '7d', 'never'],
              labels: const [
                'When we talk',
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
            title: 'Reply to rejected calls',
            subtitle: 'Off by default so declined calls stay silent',
            trailing: BrandSwitch(
              value: status.replyOnRejected,
              onChanged: (v) => app.set('reply_on_rejected', v ? '1' : '0'),
            ),
          ),
          InsetTile(
            title: 'Expire pending replies after',
            value: status.replyExpiryMinutes == 0
                ? 'Never'
                : '${status.replyExpiryMinutes} min',
            showChevron: true,
            onTap: () => _pickFromList<int>(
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

  Widget _templatesAndSafety(
    AppController app,
    AppStatus status,
    AppColors colors,
  ) => InsetSection(
    header: 'Templates & Safety Limits',
    footer:
        'Daily limits protect against auto-reply loops and unexpected carrier charges.',
    children: [
      InsetTile(
        title: 'Availability reason ({reason})',
        value: status.availabilityReason,
        showChevron: true,
        onTap: () => _editReason(app, status.availabilityReason),
      ),
      InsetTile(
        title: 'Callback ETA ({callback_time})',
        value: '${status.callbackEtaMinutes} min',
        showChevron: true,
        onTap: () => _pickFromList<int>(
          title: 'Callback ETA',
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
      InsetTile(
        title: 'Max replies / caller / day',
        value: status.maxRepliesPerNumberDay == 0
            ? 'Unlimited'
            : '${status.maxRepliesPerNumberDay}',
        showChevron: true,
        onTap: () => _pickFromList<int>(
          title: 'Per-caller daily limit',
          options: const [3, 5, 10, 20, 0],
          labels: const ['3', '5', '10', '20', 'Unlimited'],
          current: status.maxRepliesPerNumberDay,
          onPicked: (v) => app.set('max_replies_per_number_day', '$v'),
        ),
      ),
      InsetTile(
        title: 'Max total SMS / day',
        value: status.maxSmsPerDay == 0
            ? 'Unlimited'
            : '${status.maxSmsPerDay}',
        showChevron: true,
        onTap: () => _pickFromList<int>(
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
        trailing: BrandSwitch(
          value: status.autoRetrySms,
          onChanged: (v) => app.set('auto_retry_sms', v ? '1' : '0'),
        ),
      ),
    ],
  );

  Future<void> _editReason(AppController app, String current) async {
    final controller = TextEditingController(text: current);
    final saved = await showAppDialog<bool>(
      context: context,
      title: 'Availability reason',
      content: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: CupertinoTextField(
          controller: controller,
          placeholder: 'e.g. in a meeting',
          autofocus: true,
          style: const TextStyle(fontFamily: 'Inter'),
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Save'),
        ),
      ],
    );
    if (saved == true && controller.text.trim().isNotEmpty) {
      await app.set('availability_reason', controller.text.trim());
    }
    controller.dispose();
  }

  Widget _quietHours(
    AppController app,
    AppStatus status,
    AppColors colors,
  ) => InsetSection(
    header: 'Quiet hours',
    footer: status.quietEnabled
        ? 'Regular replies stay silent between ${When.minuteOfDay(status.quietStart)} and '
              '${When.minuteOfDay(status.quietEnd)}.'
        : null,
    children: [
      InsetTile(
        title: 'Stay silent overnight',
        leading: GlyphBadge(icon: CupertinoIcons.moon_fill, color: colors.tint),
        trailing: BrandSwitch(
          value: status.quietEnabled,
          onChanged: (v) => app.set('quiet_enabled', v ? '1' : '0'),
        ),
      ),
      if (status.quietEnabled) ...[
        InsetTile(
          title: 'From',
          value: When.minuteOfDay(status.quietStart),
          showChevron: true,
          onTap: () => _pickTime(
            current: status.quietStart,
            onPicked: (v) => app.set('quiet_start', '$v'),
          ),
        ),
        InsetTile(
          title: 'To',
          value: When.minuteOfDay(status.quietEnd),
          showChevron: true,
          onTap: () => _pickTime(
            current: status.quietEnd,
            onPicked: (v) => app.set('quiet_end', '$v'),
          ),
        ),
      ],
    ],
  );

  Widget _dailySummary(AppController app, AppStatus status, AppColors colors) =>
      InsetSection(
        header: 'Daily summary',
        footer: status.dailySummaryEnabled
            ? 'Only sent on days with activity.'
            : null,
        children: [
          InsetTile(
            title: 'Send a daily summary',
            leading: GlyphBadge(
              icon: CupertinoIcons.bell_fill,
              color: colors.tint,
            ),
            trailing: BrandSwitch(
              value: status.dailySummaryEnabled,
              onChanged: (v) => app.set('daily_summary_enabled', v ? '1' : '0'),
            ),
          ),
          if (status.dailySummaryEnabled)
            InsetTile(
              title: 'Time',
              value: When.minuteOfDay(status.dailySummaryMinute),
              showChevron: true,
              onTap: () => _pickTime(
                current: status.dailySummaryMinute,
                onPicked: (v) => app.set('daily_summary_minute', '$v'),
              ),
            ),
        ],
      );

  Widget _regionAndSim(AppController app, AppStatus status, AppColors colors) {
    final currentSimLabel = switch (status.simSubscriptionId) {
      -2 => 'Match incoming SIM',
      -1 => 'Default',
      _ =>
        _sims
            .firstWhere(
              (s) => s.id == status.simSubscriptionId,
              orElse: () => const SimCard(id: -1, label: 'Default'),
            )
            .label,
    };

    final countryValue = status.countryCodeSetting == 'auto'
        ? 'Auto (+${status.resolvedCountryCode})'
        : '+${status.countryCodeSetting}';

    return InsetSection(
      header: 'Region & SIM',
      children: [
        InsetTile(
          title: 'Default country code',
          value: countryValue,
          leading: GlyphBadge(icon: CupertinoIcons.globe, color: colors.tint),
          showChevron: true,
          onTap: () => _pickCountry(app, status.countryCodeSetting),
        ),
        if (_sims.length > 1)
          InsetTile(
            title: 'Send texts from',
            value: currentSimLabel,
            leading: GlyphBadge(
              icon: CupertinoIcons.antenna_radiowaves_left_right,
              color: colors.tint,
            ),
            showChevron: true,
            onTap: () => _pickFromList<int>(
              title: 'Send texts from',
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
      ],
    );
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
      await _pickFromList<String>(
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

  Widget _filters(AppStatus status, AppColors colors) {
    final label = switch (status.listMode) {
      'blocklist' => 'Block list',
      'allowlist' => 'Allow list only',
      _ => 'Off',
    };

    return InsetSection(
      header: 'Who gets replies',
      children: [
        InsetTile(
          title: 'Number list',
          value: label,
          leading: GlyphBadge(
            icon: CupertinoIcons.person_crop_circle_badge_xmark,
            color: colors.tint,
          ),
          showChevron: true,
          onTap: () => Navigator.of(
            context,
          ).push(CupertinoPageRoute<void>(builder: (_) => const NumbersPage())),
        ),
      ],
    );
  }

  Widget _phoneSetup(AppStatus status, AppColors colors) => InsetSection(
    header: 'Phone',
    children: [
      InsetTile(
        title: 'Permissions & background access',
        subtitle: status.health.looksHealthy
            ? null
            : 'Action needed for background reliability',
        leading: GlyphBadge(
          icon: CupertinoIcons.checkmark_shield_fill,
          color: status.health.looksHealthy ? null : colors.warning,
        ),
        showChevron: true,
        onTap: () => Navigator.of(context).push(
          CupertinoPageRoute<void>(
            builder: (_) =>
                SetupPage(reviewMode: true, onFinished: () async {}),
          ),
        ),
      ),
    ],
  );

  Widget _privacyAndBackup(
    AppController app,
    AppStatus status,
    AppColors colors,
  ) => InsetSection(
    header: 'Privacy & Backup',
    footer:
        'Backups exclude WhatsApp session credentials. Diagnostics redact phone numbers.',
    children: [
      InsetTile(
        title: 'Hide details on lock screen',
        trailing: BrandSwitch(
          value: status.notificationPrivacy == 'hide_details',
          onChanged: (v) =>
              app.set('notification_privacy', v ? 'hide_details' : 'full'),
        ),
      ),
      InsetTile(
        title: 'Keep call history',
        value: status.historyRetentionDays == 0
            ? 'Forever'
            : '${status.historyRetentionDays} days',
        showChevron: true,
        onTap: () => _pickFromList<int>(
          title: 'History retention',
          options: const [0, 7, 30, 90, 365],
          labels: const ['Forever', '7 days', '30 days', '90 days', '1 year'],
          current: status.historyRetentionDays,
          onPicked: (v) => app.set('history_retention_days', '$v'),
        ),
      ),
      InsetTile(
        title: 'Export configuration backup',
        leading: GlyphBadge(
          icon: CupertinoIcons.doc_on_clipboard,
          color: colors.tint,
        ),
        onTap: _exportConfig,
      ),
      InsetTile(
        title: 'Restore configuration backup',
        leading: GlyphBadge(
          icon: CupertinoIcons.arrow_down_doc,
          color: colors.tint,
        ),
        onTap: () => _importConfig(app),
      ),
      InsetTile(
        title: 'Copy redacted diagnostics',
        leading: GlyphBadge(icon: CupertinoIcons.wrench, color: colors.tint),
        onTap: _exportDiagnostics,
      ),
    ],
  );

  Future<void> _exportConfig() async {
    final pass1 = TextEditingController();
    final pass2 = TextEditingController();
    final errorNotifier = ValueNotifier<String?>(null);
    final passphrase = await showAppDialog<String>(
      context: context,
      title: 'Encrypt backup',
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
              controller: pass1,
              placeholder: 'Passphrase (min 6 chars)',
              obscureText: true,
              onChanged: (_) => errorNotifier.value = null,
              style: const TextStyle(fontFamily: 'Inter'),
            ),
            const SizedBox(height: 8),
            CupertinoTextField(
              controller: pass2,
              placeholder: 'Confirm passphrase',
              obscureText: true,
              onChanged: (_) => errorNotifier.value = null,
              style: const TextStyle(fontFamily: 'Inter'),
            ),
            ValueListenableBuilder<String?>(
              valueListenable: errorNotifier,
              builder: (ctx, err, _) {
                if (err == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    err,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      color: AppColors.of(ctx).danger,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () {
            final a = pass1.text;
            final b = pass2.text;
            if (a.trim().length < 6) {
              errorNotifier.value = 'Passphrase must be at least 6 characters.';
              return;
            }
            if (a != b) {
              errorNotifier.value = 'Passphrases do not match.';
              return;
            }
            Navigator.of(context).pop(a);
          },
          child: const Text('Encrypt & copy'),
        ),
      ],
    );
    errorNotifier.dispose();
    pass1.dispose();
    pass2.dispose();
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
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(context).pop(),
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
    final payloadController = TextEditingController();
    final raw = await showAppDialog<String>(
      context: context,
      title: 'Restore backup',
      content: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: CupertinoTextField(
          controller: payloadController,
          placeholder: 'Paste ReplyX JSON backup',
          maxLines: 4,
          style: const TextStyle(fontFamily: 'Inter'),
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.of(context).pop(payloadController.text),
          child: const Text('Continue'),
        ),
      ],
    );
    payloadController.dispose();
    if (!mounted || raw == null || raw.trim().isEmpty) return;

    final trimmed = raw.trim();
    Map<String, dynamic> envelope;
    try {
      envelope = jsonDecode(trimmed) as Map<String, dynamic>;
    } catch (e) {
      if (mounted) await showError(context, 'Invalid JSON backup payload.');
      return;
    }

    final isEncrypted = envelope['format'] == 'replyx-backup';
    String? passphrase;
    var allowPlaintext = false;

    if (isEncrypted) {
      if (!mounted) return;
      final passController = TextEditingController();
      passphrase = await showAppDialog<String>(
        context: context,
        title: 'Enter backup passphrase',
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(
            controller: passController,
            placeholder: 'Passphrase',
            obscureText: true,
            autofocus: true,
            style: const TextStyle(fontFamily: 'Inter'),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(context).pop(passController.text),
            child: const Text('Decrypt & restore'),
          ),
        ],
      );
      passController.dispose();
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
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(context).pop(true),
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
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        );
      }
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Widget _testSection(AppColors colors) => InsetSection(
    header: 'Test delivery',
    footer: 'Uses your SIM to send an SMS immediately.',
    children: [
      InsetTile(
        title: 'Send a test message',
        leading: GlyphBadge(
          icon: CupertinoIcons.paperplane_fill,
          color: colors.tint,
        ),
        showChevron: true,
        onTap: _showTestSheet,
      ),
    ],
  );

  Future<void> _showTestSheet() async {
    final numberController = TextEditingController();
    final textController = TextEditingController(
      text: 'Test from ReplyX. Everything is working.',
    );
    var sending = false;

    await showCupertinoModalPopup<void>(
      context: context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final colors = AppColors.of(sheetContext);
          return FormSheet(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 14),
                Text(
                  'Send a test SMS',
                  style: AppText.headline.copyWith(color: colors.label),
                ),
                InsetSection(
                  margin: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 0),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: CupertinoTextField.borderless(
                        controller: numberController,
                        placeholder: 'Phone number',
                        placeholderStyle: AppText.body.copyWith(
                          color: colors.tertiaryLabel,
                        ),
                        style: AppText.body.copyWith(color: colors.label),
                        keyboardType: TextInputType.phone,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: CupertinoTextField.borderless(
                        controller: textController,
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
                  child: PrimaryButton(
                    label: 'Send now',
                    busy: sending,
                    onPressed: () async {
                      setSheetState(() => sending = true);
                      try {
                        await Native.testSend(
                          channel: 'sms',
                          to: numberController.text,
                          text: textController.text,
                        );
                        if (sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                        if (mounted) {
                          await showAppDialog<void>(
                            context: context,
                            title: 'Sent',
                            content: const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text('Check the other phone.'),
                            ),
                            actions: [
                              CupertinoDialogAction(
                                isDefaultAction: true,
                                onPressed: () => Navigator.of(context).pop(),
                                child: const Text('OK'),
                              ),
                            ],
                          );
                        }
                      } catch (e) {
                        setSheetState(() => sending = false);
                        if (sheetContext.mounted) {
                          await showError(
                            sheetContext,
                            e,
                            title: 'Could not send',
                          );
                        }
                      }
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    numberController.dispose();
    textController.dispose();
  }

  Widget _about(AppStatus status, AppColors colors) => Column(
    children: [
      InsetSection(
        header: 'About',
        children: [
          InsetTile(
            title: 'ReplyX',
            value: 'Version ${status.appVersion}',
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Image.asset(
                'assets/brand/icon_256.png',
                width: 29,
                height: 29,
              ),
            ),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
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

  Future<void> _pickFromList<T>({
    required String title,
    required List<T> options,
    required List<String> labels,
    required T current,
    required Future<void> Function(T) onPicked,
  }) async {
    var index = options.indexOf(current);
    if (index < 0) index = 0;
    var selected = index;

    final colors = AppColors.of(context);
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (context) => Container(
        height: 280,
        color: colors.card,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      title,
                      style: AppText.headline.copyWith(color: colors.label),
                    ),
                    CupertinoButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Done'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: CupertinoPicker(
                  scrollController: FixedExtentScrollController(
                    initialItem: index,
                  ),
                  itemExtent: 36,
                  onSelectedItemChanged: (i) => selected = i,
                  children: labels.map((l) => Center(child: Text(l))).toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await onPicked(options[selected]);
  }

  Future<void> _pickTime({
    required int current,
    required Future<void> Function(int) onPicked,
  }) async {
    final values = List.generate(96, (i) => i * 15);
    await _pickFromList<int>(
      title: 'Time',
      options: values,
      labels: values.map(When.minuteOfDay).toList(),
      current: values.reduce(
        (a, b) => (a - current).abs() <= (b - current).abs() ? a : b,
      ),
      onPicked: onPicked,
    );
  }
}
